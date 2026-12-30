//! App Attest (spec 038) : clé attestée par une chaîne de test, actions IA signées, refus. Vrai Postgres.

mod common;

use axum::Router;
use axum::body::Body;
use axum::http::{Method, Request, StatusCode};
use base64::Engine;
use base64::engine::general_purpose::STANDARD;
use ciborium::Value as Cbor;
use common::{call, register, subscribe};
use http_body_util::BodyExt;
use rcgen::{
    BasicConstraints, CertificateParams, CertifiedIssuer, CustomExtension, DnType, IsCa, KeyPair,
    KeyUsagePurpose, PKCS_ECDSA_P256_SHA256,
};
use ring::digest::{SHA256, digest};
use ring::rand::SystemRandom;
use ring::signature::{ECDSA_P256_SHA256_ASN1_SIGNING, EcdsaKeyPair, KeyPair as _};
use serde_json::{Value, json};
use shreddish_api::attest::{AppAttest, client_data};
use shreddish_api::auth::token_hash;
use tower::ServiceExt;

const APP_ID: &str = "ABCDE12345.app.shreddish";
const NONCE_OID: &[u64] = &[1, 2, 840, 113635, 100, 8, 2];

fn sha(parts: &[&[u8]]) -> Vec<u8> {
    digest(&SHA256, &parts.concat()).as_ref().to_vec()
}

fn cbor(entries: Vec<(&str, Cbor)>) -> Vec<u8> {
    let map = Cbor::Map(entries.into_iter().map(|(k, v)| (Cbor::Text(k.into()), v)).collect());
    let mut out = Vec::new();
    ciborium::into_writer(&map, &mut out).unwrap();
    out
}

/// Apple de test : racine et intermédiaire.
struct TestApple {
    root: Vec<u8>,
    intermediate: CertifiedIssuer<'static, KeyPair>,
}

impl TestApple {
    fn new() -> Self {
        let authority = |name: &str| {
            let mut params = CertificateParams::new(vec![]).unwrap();
            params.is_ca = IsCa::Ca(BasicConstraints::Unconstrained);
            params.distinguished_name.push(DnType::CommonName, name);
            params.key_usages = vec![KeyUsagePurpose::KeyCertSign];
            (params, KeyPair::generate_for(&PKCS_ECDSA_P256_SHA256).unwrap())
        };
        let (params, key) = authority("Test Attestation Root");
        let root = CertifiedIssuer::self_signed(params, key).unwrap();
        let (params, key) = authority("Test Attestation CA 1");
        let intermediate = CertifiedIssuer::signed_by(params, key, &root).unwrap();
        Self { root: root.der().to_vec(), intermediate }
    }

    fn verifier(&self) -> AppAttest {
        AppAttest::with_root(APP_ID, false, self.root.clone())
    }
}

/// Téléphone de test : une clé, son compteur.
struct Phone {
    pkcs8: Vec<u8>,
    key: EcdsaKeyPair,
    counter: u32,
}

impl Phone {
    fn new() -> Self {
        let pkcs8 = KeyPair::generate_for(&PKCS_ECDSA_P256_SHA256).unwrap().serialize_der();
        let key = EcdsaKeyPair::from_pkcs8(&ECDSA_P256_SHA256_ASN1_SIGNING, &pkcs8, &SystemRandom::new()).unwrap();
        Self { pkcs8, key, counter: 0 }
    }

    fn key_id(&self) -> Vec<u8> {
        sha(&[self.key.public_key().as_ref()])
    }

    fn attestation(&self, apple: &TestApple, app_id: &str, challenge: &[u8]) -> Vec<u8> {
        let mut auth = sha(&[app_id.as_bytes()]);
        auth.extend([0x40, 0, 0, 0, 0]);
        auth.extend(b"appattest\0\0\0\0\0\0\0");
        auth.extend([0, 32]);
        auth.extend(self.key_id());
        auth.extend(cbor(vec![])); // clé COSE : lue puis ignorée
        auth.extend(cbor(vec![("apple_validation_category_01", Cbor::Bytes(vec![4, 0, 0, 0]))]));
        let mut nonce = vec![0x30, 36, 0xa1, 34, 0x04, 32];
        nonce.extend(sha(&[&auth, &sha(&[challenge])]));
        let mut params = CertificateParams::new(vec![]).unwrap();
        params.distinguished_name.push(DnType::CommonName, "clé");
        params.custom_extensions.push(CustomExtension::from_oid_content(NONCE_OID, nonce));
        let key = KeyPair::try_from(self.pkcs8.as_slice()).unwrap();
        let leaf = params.signed_by(&key, &apple.intermediate).unwrap();
        let chain = [leaf.der().to_vec(), apple.intermediate.der().to_vec()];
        cbor(vec![
            ("fmt", Cbor::Text("apple-appattest".into())),
            ("attStmt", Cbor::Map(vec![
                (Cbor::Text("x5c".into()), Cbor::Array(chain.into_iter().map(Cbor::Bytes).collect())),
                (Cbor::Text("receipt".into()), Cbor::Bytes(vec![1])),
            ])),
            ("authData", Cbor::Bytes(auth)),
        ])
    }

    /// Signature de l'action, compteur suivant ; extensions après les 37 octets, comme sur les iOS récents.
    fn assertion(&mut self, kind: &str, token: &str) -> String {
        self.counter += 1;
        let mut auth = sha(&[APP_ID.as_bytes()]);
        auth.push(0x40);
        auth.extend(self.counter.to_be_bytes());
        auth.extend(cbor(vec![("apple_bundle_version_01", Cbor::Text("1".into()))]));
        let nonce = sha(&[&auth, &sha(&[&client_data(kind, &token_hash(token))])]);
        let signature = self.key.sign(&SystemRandom::new(), &nonce).unwrap();
        STANDARD.encode(cbor(vec![
            ("signature", Cbor::Bytes(signature.as_ref().to_vec())),
            ("authenticatorData", Cbor::Bytes(auth)),
        ]))
    }
}

async fn challenge(app: &Router, token: &str) -> Vec<u8> {
    let (status, body) = call(app, Method::POST, "/v1/attest/challenge", Some(token), None).await;
    assert_eq!(status, StatusCode::OK);
    STANDARD.decode(body["challenge"].as_str().unwrap()).unwrap()
}

async fn send(app: &Router, token: &str, phone: &Phone, object: &[u8]) -> (StatusCode, Value) {
    let body = json!({"key_id": STANDARD.encode(phone.key_id()), "attestation": STANDARD.encode(object)});
    call(app, Method::POST, "/v1/attest", Some(token), Some(body)).await
}

async fn consume(app: &Router, token: &str, kind: &str, assertion: Option<&str>) -> (StatusCode, String) {
    let mut request = Request::post("/v1/quota/consume")
        .header("authorization", format!("Bearer {token}"))
        .header("content-type", "application/json");
    if let Some(assertion) = assertion {
        request = request.header("x-shreddish-assertion", assertion);
    }
    let body = Body::from(json!({"kind": kind}).to_string());
    let response = app.clone().oneshot(request.body(body).unwrap()).await.unwrap();
    let status = response.status();
    let bytes = response.into_body().collect().await.unwrap().to_bytes();
    let body: Value = serde_json::from_slice(&bytes).unwrap();
    (status, body["error"]["code"].as_str().unwrap_or("").to_owned())
}

const REFUSED: (StatusCode, &str) = (StatusCode::FORBIDDEN, "attestation_required");

fn is(result: &(StatusCode, String), expected: (StatusCode, &str)) -> bool {
    (result.0, result.1.as_str()) == expected
}

#[tokio::test]
async fn attested_app_signs_each_action() {
    let apple = TestApple::new();
    let (app, _) = common::setup_attest(apple.verifier()).await;
    let (_, token) = register(&app).await;
    subscribe(&app, &token).await;
    let mut phone = Phone::new();
    assert!(is(&consume(&app, &token, "meal", None).await, REFUSED));
    let early = phone.assertion("meal", &token);
    assert!(is(&consume(&app, &token, "meal", Some(&early)).await, REFUSED));

    let object = phone.attestation(&apple, APP_ID, &challenge(&app, &token).await);
    assert_eq!(send(&app, &token, &phone, &object).await.0, StatusCode::NO_CONTENT);
    // Défi à usage unique.
    assert_eq!(send(&app, &token, &phone, &object).await.0, StatusCode::FORBIDDEN);

    let first = phone.assertion("meal", &token);
    assert!(is(&consume(&app, &token, "meal", Some(&first)).await, (StatusCode::OK, "")));
    // Rejeu, autre action, autre jeton, en-tête illisible : refusés.
    assert!(is(&consume(&app, &token, "meal", Some(&first)).await, REFUSED));
    let meal = phone.assertion("meal", &token);
    assert!(is(&consume(&app, &token, "week", Some(&meal)).await, REFUSED));
    let foreign = phone.assertion("meal", "autre-jeton");
    assert!(is(&consume(&app, &token, "meal", Some(&foreign)).await, REFUSED));
    assert!(is(&consume(&app, &token, "meal", Some("???")).await, REFUSED));
    let next = phone.assertion("week", &token);
    assert!(is(&consume(&app, &token, "week", Some(&next)).await, (StatusCode::OK, "")));

    // Même signature envoyée deux fois en même temps : une seule passe.
    let twice = phone.assertion("meal", &token);
    let (a, b) = tokio::join!(
        consume(&app, &token, "meal", Some(&twice)),
        consume(&app, &token, "meal", Some(&twice))
    );
    assert_eq!([a.0, b.0].iter().filter(|status| **status == StatusCode::OK).count(), 1);
}

#[tokio::test]
async fn forged_attestations_are_refused() {
    let apple = TestApple::new();
    let (app, db) = common::setup_attest(apple.verifier()).await;
    let (id, token) = register(&app).await;
    let phone = Phone::new();
    let object = phone.attestation(&TestApple::new(), APP_ID, &challenge(&app, &token).await);
    assert_eq!(send(&app, &token, &phone, &object).await.0, StatusCode::FORBIDDEN, "autre racine");
    let object = phone.attestation(&apple, "ABCDE12345.app.other", &challenge(&app, &token).await);
    assert_eq!(send(&app, &token, &phone, &object).await.0, StatusCode::FORBIDDEN, "autre app");
    challenge(&app, &token).await;
    let object = phone.attestation(&apple, APP_ID, &[7; 32]);
    assert_eq!(send(&app, &token, &phone, &object).await.0, StatusCode::FORBIDDEN, "autre défi");

    // Défi périmé.
    let late = phone.attestation(&apple, APP_ID, &challenge(&app, &token).await);
    use sea_orm::{ConnectionTrait, DbBackend, Statement};
    db.execute(Statement::from_sql_and_values(
        DbBackend::Postgres,
        "UPDATE installs SET attest_challenge_expires_at = now() - interval '1 second' WHERE id = $1",
        [id.into()],
    ))
    .await
    .unwrap();
    assert_eq!(send(&app, &token, &phone, &late).await.0, StatusCode::FORBIDDEN, "défi périmé");

    // Clé déjà liée à une autre installation.
    let object = phone.attestation(&apple, APP_ID, &challenge(&app, &token).await);
    assert_eq!(send(&app, &token, &phone, &object).await.0, StatusCode::NO_CONTENT);
    let (_, other) = register(&app).await;
    let object = phone.attestation(&apple, APP_ID, &challenge(&app, &other).await);
    assert_eq!(send(&app, &other, &phone, &object).await.0, StatusCode::FORBIDDEN, "clé réutilisée");
}

/// Android n'a pas App Attest ; se dire Android avec un abonnement App Store ne contourne rien.
#[tokio::test]
async fn android_is_exempt_unless_paid_on_the_app_store() {
    let (app, db) = common::setup_attest(TestApple::new().verifier()).await;
    let body = json!({"platform": "android"});
    let (_, body) = call(&app, Method::POST, "/v1/installs", None, Some(body)).await;
    let (id, token) = (body["install_id"].as_str().unwrap(), body["token"].as_str().unwrap());
    let proof = json!({"store": "google_play", "purchase_token": format!("dev-play:30:{id}")});
    let (status, _) = call(&app, Method::POST, "/v1/entitlements/verify", Some(token), Some(proof)).await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(consume(&app, token, "meal", None).await.0, StatusCode::OK);
    use sea_orm::ConnectionTrait;
    db.execute_unprepared(&format!(
        "INSERT INTO subscriptions (original_transaction_id, environment, product_id, last_transaction_id, store,
                                    last_signed_at)
             VALUES ('attest-{id}', 'sandbox', 'p', 't', 'app_store', now());
         INSERT INTO install_subscriptions (install_id, original_transaction_id) VALUES ('{id}', 'attest-{id}')
             ON CONFLICT (install_id) DO UPDATE SET original_transaction_id = excluded.original_transaction_id"
    ))
    .await
    .unwrap();
    assert!(is(&consume(&app, token, "meal", None).await, REFUSED));
}

/// Contrôle coupé : routes absentes, actions acceptées comme avant.
#[tokio::test]
async fn switched_off_changes_nothing() {
    let (app, _) = common::setup().await;
    let (_, token) = register(&app).await;
    subscribe(&app, &token).await;
    let (status, _) = call(&app, Method::POST, "/v1/attest/challenge", Some(&token), None).await;
    assert_eq!(status, StatusCode::NOT_FOUND);
    assert_eq!(consume(&app, &token, "meal", None).await.0, StatusCode::OK);
}
