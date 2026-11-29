//! Spec 028 : transactions et notifications App Store signées par une chaîne de test (OID Apple), vrai Postgres.

mod common;

use std::sync::Arc;

use axum::Router;
use axum::http::{Method, StatusCode};
use base64::Engine;
use base64::engine::general_purpose::{STANDARD, URL_SAFE_NO_PAD};
use chrono::{DateTime, Duration, Utc};
use common::{call, register};
use rcgen::{
    BasicConstraints, CertificateParams, CertifiedIssuer, CustomExtension, DnType, IsCa, KeyPair,
    KeyUsagePurpose, PKCS_ECDSA_P256_SHA256,
};
use ring::rand::SystemRandom;
use ring::signature::{ECDSA_P256_SHA256_FIXED_SIGNING, EcdsaKeyPair};
use sea_orm::{ConnectionTrait, DatabaseConnection, DbBackend, Statement};
use serde_json::{Value, json};
use shreddish_api::entitlement::AppStoreVerifier;
use uuid::Uuid;

const BUNDLE: &str = "app.shreddish";
const WWDR_OID: &[u64] = &[1, 2, 840, 113635, 100, 6, 2, 1];
const RECEIPT_OID: &[u64] = &[1, 2, 840, 113635, 100, 6, 11, 1];

/// Chaîne racine, intermédiaire, feuille aux OID Apple ; signe des JWS ES256.
struct TestApple {
    root: Vec<u8>,
    x5c: Vec<String>,
    key: EcdsaKeyPair,
}

impl TestApple {
    fn new() -> Self {
        let mut root_params = CertificateParams::new(vec![]).unwrap();
        root_params.is_ca = IsCa::Ca(BasicConstraints::Unconstrained);
        root_params
            .distinguished_name
            .push(DnType::CommonName, "Test Root CA");
        root_params.key_usages = vec![KeyUsagePurpose::KeyCertSign, KeyUsagePurpose::CrlSign];
        let root = CertifiedIssuer::self_signed(
            root_params,
            KeyPair::generate_for(&PKCS_ECDSA_P256_SHA256).unwrap(),
        )
        .unwrap();

        let mut intermediate_params = CertificateParams::new(vec![]).unwrap();
        intermediate_params.is_ca = IsCa::Ca(BasicConstraints::Constrained(0));
        intermediate_params
            .distinguished_name
            .push(DnType::CommonName, "Test WWDR");
        intermediate_params.key_usages =
            vec![KeyUsagePurpose::KeyCertSign, KeyUsagePurpose::CrlSign];
        intermediate_params
            .custom_extensions
            .push(CustomExtension::from_oid_content(
                WWDR_OID,
                vec![0x05, 0x00],
            ));
        let intermediate = CertifiedIssuer::signed_by(
            intermediate_params,
            KeyPair::generate_for(&PKCS_ECDSA_P256_SHA256).unwrap(),
            &root,
        )
        .unwrap();

        let leaf_key = KeyPair::generate_for(&PKCS_ECDSA_P256_SHA256).unwrap();
        let mut leaf_params = CertificateParams::new(vec![]).unwrap();
        leaf_params
            .distinguished_name
            .push(DnType::CommonName, "Test StoreKit");
        leaf_params.key_usages = vec![KeyUsagePurpose::DigitalSignature];
        leaf_params
            .custom_extensions
            .push(CustomExtension::from_oid_content(
                RECEIPT_OID,
                vec![0x05, 0x00],
            ));
        let leaf = leaf_params.signed_by(&leaf_key, &intermediate).unwrap();

        let key = EcdsaKeyPair::from_pkcs8(
            &ECDSA_P256_SHA256_FIXED_SIGNING,
            &leaf_key.serialize_der(),
            &SystemRandom::new(),
        )
        .unwrap();
        Self {
            root: root.der().to_vec(),
            x5c: [
                leaf.der().to_vec(),
                intermediate.der().to_vec(),
                root.der().to_vec(),
            ]
            .iter()
            .map(|der| STANDARD.encode(der))
            .collect(),
            key,
        }
    }

    fn sign(&self, payload: &Value) -> String {
        let header = URL_SAFE_NO_PAD.encode(json!({ "alg": "ES256", "x5c": self.x5c }).to_string());
        let body = URL_SAFE_NO_PAD.encode(payload.to_string());
        let input = format!("{header}.{body}");
        let signature = self
            .key
            .sign(&SystemRandom::new(), input.as_bytes())
            .unwrap();
        format!("{input}.{}", URL_SAFE_NO_PAD.encode(signature.as_ref()))
    }

    fn verifier(&self) -> AppStoreVerifier {
        AppStoreVerifier::new(vec![self.root.clone()], false, BUNDLE.into(), None).unwrap()
    }
}

fn ms(date: DateTime<Utc>) -> i64 {
    date.timestamp_millis()
}

/// Transaction d'abonnement, champs modifiables ensuite.
fn transaction(original: &str, expires: DateTime<Utc>, signed: DateTime<Utc>) -> Value {
    json!({
        "originalTransactionId": original,
        "transactionId": format!("{original}-{}", ms(signed)),
        "productId": "app.shreddish.monthly",
        "bundleId": BUNDLE,
        "environment": "Sandbox",
        "type": "Auto-Renewable Subscription",
        "purchaseDate": ms(signed),
        "originalPurchaseDate": ms(signed),
        "expiresDate": ms(expires),
        "signedDate": ms(signed),
        "price": 4990,
        "currency": "EUR",
    })
}

fn notification(
    apple: &TestApple,
    kind: &str,
    tx: &Value,
    signed: DateTime<Utc>,
    renewal: Option<Value>,
) -> Value {
    let mut data = json!({
        "bundleId": BUNDLE,
        "environment": "Sandbox",
        "signedTransactionInfo": apple.sign(tx),
    });
    if let Some(renewal) = renewal {
        data["signedRenewalInfo"] = json!(apple.sign(&renewal));
    }
    json!({ "signedPayload": apple.sign(&json!({
        "notificationType": kind,
        "notificationUUID": Uuid::new_v4().to_string(),
        "data": data,
        "version": "2.0",
        "signedDate": ms(signed),
    })) })
}

async fn setup(apple: &TestApple) -> (Router, DatabaseConnection) {
    common::setup_with_verifier(Arc::new(apple.verifier())).await
}

async fn verify(app: &Router, token: &str, proof: String) -> (StatusCode, Value) {
    call(
        app,
        Method::POST,
        "/v1/entitlements/verify",
        Some(token),
        Some(json!({ "proof": proof })),
    )
    .await
}

async fn entitlement(db: &DatabaseConnection, install: Uuid) -> (String, Option<DateTime<Utc>>) {
    let row = db
        .query_one(Statement::from_sql_and_values(
            DbBackend::Postgres,
            "SELECT entitlement, subscription_expires_at FROM installs WHERE id = $1",
            [install.into()],
        ))
        .await
        .unwrap()
        .unwrap();
    (
        row.try_get("", "entitlement").unwrap(),
        row.try_get("", "subscription_expires_at").unwrap(),
    )
}

fn original() -> String {
    format!("2000{}", Uuid::new_v4().simple())
}

#[tokio::test]
async fn signed_transaction_subscribes_the_install() {
    let apple = TestApple::new();
    let (app, db) = setup(&apple).await;
    let (install, token) = register(&app).await;
    let now = Utc::now();
    let mut tx = transaction(&original(), now + Duration::days(30), now);
    tx["appAccountToken"] = json!(install);
    let (status, body) = verify(&app, &token, apple.sign(&tx)).await;
    assert_eq!(status, StatusCode::OK, "{body}");
    assert_eq!(body["entitlement"], "subscribed");
    assert_eq!(entitlement(&db, install).await.0, "subscribed");
}

#[tokio::test]
async fn forged_or_foreign_transactions_are_refused() {
    let apple = TestApple::new();
    let (app, db) = setup(&apple).await;
    let (install, token) = register(&app).await;
    let now = Utc::now();
    let tx = transaction(&original(), now + Duration::days(30), now);

    // Signée par une autre chaîne (racine inconnue).
    let (status, _) = verify(&app, &token, TestApple::new().sign(&tx)).await;
    assert_eq!(status, StatusCode::BAD_REQUEST);
    // Signature altérée.
    let signed = apple.sign(&tx);
    let tampered = format!("{}x", &signed[..signed.len() - 1]);
    assert_eq!(
        verify(&app, &token, tampered).await.0,
        StatusCode::BAD_REQUEST
    );
    // Autre app.
    let mut other = tx.clone();
    other["bundleId"] = json!("com.other.app");
    assert_eq!(
        verify(&app, &token, apple.sign(&other)).await.0,
        StatusCode::BAD_REQUEST
    );
    // Autre environnement.
    let mut production = tx.clone();
    production["environment"] = json!("Production");
    assert_eq!(
        verify(&app, &token, apple.sign(&production)).await.0,
        StatusCode::BAD_REQUEST
    );

    assert_eq!(entitlement(&db, install).await.0, "none");
}

#[tokio::test]
async fn renewal_and_refund_reach_every_linked_install() {
    let apple = TestApple::new();
    let (app, db) = setup(&apple).await;
    let id = original();
    let now = Utc::now();
    let tx = transaction(&id, now + Duration::days(7), now);
    let (phone, phone_token) = register(&app).await;
    let (ipad, ipad_token) = register(&app).await;
    assert_eq!(
        verify(&app, &phone_token, apple.sign(&tx)).await.0,
        StatusCode::OK
    );
    assert_eq!(
        verify(&app, &ipad_token, apple.sign(&tx)).await.0,
        StatusCode::OK
    );

    let renewed_at = now + Duration::seconds(5);
    let renewed = transaction(&id, now + Duration::days(37), renewed_at);
    let body = notification(&apple, "DID_RENEW", &renewed, renewed_at, None);
    assert_eq!(
        call(
            &app,
            Method::POST,
            "/v1/appstore/notifications",
            None,
            Some(body)
        )
        .await
        .0,
        StatusCode::OK
    );
    for install in [phone, ipad] {
        let (state, until) = entitlement(&db, install).await;
        assert_eq!(state, "subscribed");
        assert!(until.unwrap() > now + Duration::days(36));
    }

    let refunded_at = now + Duration::seconds(10);
    let mut refunded = renewed.clone();
    refunded["revocationDate"] = json!(ms(refunded_at));
    refunded["signedDate"] = json!(ms(refunded_at));
    let body = notification(&apple, "REFUND", &refunded, refunded_at, None);
    assert_eq!(
        call(
            &app,
            Method::POST,
            "/v1/appstore/notifications",
            None,
            Some(body)
        )
        .await
        .0,
        StatusCode::OK
    );
    for install in [phone, ipad] {
        assert_eq!(entitlement(&db, install).await.0, "none");
    }
}

#[tokio::test]
async fn duplicate_notifications_apply_once_even_concurrently() {
    let apple = TestApple::new();
    let (app, db) = setup(&apple).await;
    let id = original();
    let now = Utc::now();
    let (_, token) = register(&app).await;
    assert_eq!(
        verify(
            &app,
            &token,
            apple.sign(&transaction(&id, now + Duration::days(7), now))
        )
        .await
        .0,
        StatusCode::OK
    );

    let at = now + Duration::seconds(3);
    let body = notification(
        &apple,
        "DID_RENEW",
        &transaction(&id, now + Duration::days(37), at),
        at,
        None,
    );
    let sends = (0..8).map(|_| {
        let app = app.clone();
        let body = body.clone();
        async move {
            call(
                &app,
                Method::POST,
                "/v1/appstore/notifications",
                None,
                Some(body),
            )
            .await
            .0
        }
    });
    for status in futures::future::join_all(sends).await {
        assert_eq!(status, StatusCode::OK);
    }
    let row = db
        .query_one(Statement::from_sql_and_values(
            DbBackend::Postgres,
            "SELECT count(*) AS n FROM subscription_events WHERE original_transaction_id = $1",
            [id.clone().into()],
        ))
        .await
        .unwrap()
        .unwrap();
    assert_eq!(row.try_get::<i64>("", "n").unwrap(), 1);
}

#[tokio::test]
async fn older_notification_never_overwrites_a_newer_state() {
    let apple = TestApple::new();
    let (app, db) = setup(&apple).await;
    let id = original();
    let now = Utc::now();
    let (install, token) = register(&app).await;
    assert_eq!(
        verify(
            &app,
            &token,
            apple.sign(&transaction(&id, now + Duration::days(7), now))
        )
        .await
        .0,
        StatusCode::OK
    );

    // Résiliation remboursée (plus récente) reçue avant le renouvellement (plus ancien).
    let newer = now + Duration::seconds(20);
    let mut refunded = transaction(&id, now + Duration::days(37), newer);
    refunded["revocationDate"] = json!(ms(newer));
    let older = now + Duration::seconds(10);
    let renewed = transaction(&id, now + Duration::days(37), older);
    for body in [
        notification(&apple, "REFUND", &refunded, newer, None),
        notification(&apple, "DID_RENEW", &renewed, older, None),
    ] {
        assert_eq!(
            call(
                &app,
                Method::POST,
                "/v1/appstore/notifications",
                None,
                Some(body)
            )
            .await
            .0,
            StatusCode::OK
        );
    }
    assert_eq!(entitlement(&db, install).await.0, "none");
}

#[tokio::test]
async fn grace_period_keeps_access_and_auto_renew_is_recorded() {
    let apple = TestApple::new();
    let (app, db) = setup(&apple).await;
    let id = original();
    let now = Utc::now();
    let (install, token) = register(&app).await;
    assert_eq!(
        verify(
            &app,
            &token,
            apple.sign(&transaction(&id, now + Duration::days(7), now))
        )
        .await
        .0,
        StatusCode::OK
    );

    // Paiement échoué : expiration passée, délai de grâce de 6 jours.
    let at = now + Duration::seconds(5);
    let expired = transaction(&id, now - Duration::hours(1), at);
    let renewal = json!({
        "originalTransactionId": id,
        "autoRenewStatus": 0,
        "isInBillingRetryPeriod": true,
        "gracePeriodExpiresDate": ms(now + Duration::days(6)),
        "environment": "Sandbox",
        "signedDate": ms(at),
    });
    let body = notification(&apple, "DID_FAIL_TO_RENEW", &expired, at, Some(renewal));
    assert_eq!(
        call(
            &app,
            Method::POST,
            "/v1/appstore/notifications",
            None,
            Some(body)
        )
        .await
        .0,
        StatusCode::OK
    );
    let (state, until) = entitlement(&db, install).await;
    assert_eq!(state, "subscribed");
    assert!(until.unwrap() > now + Duration::days(5));
    let row = db
        .query_one(Statement::from_sql_and_values(
            DbBackend::Postgres,
            "SELECT auto_renew, billing_retry FROM subscriptions WHERE original_transaction_id = $1",
            [id.into()],
        ))
        .await
        .unwrap()
        .unwrap();
    assert!(!row.try_get::<bool>("", "auto_renew").unwrap());
    assert!(row.try_get::<bool>("", "billing_retry").unwrap());
}

#[tokio::test]
async fn at_most_five_installs_per_subscription() {
    let apple = TestApple::new();
    let (app, db) = setup(&apple).await;
    let now = Utc::now();
    let proof = apple.sign(&transaction(&original(), now + Duration::days(30), now));
    let mut installs = vec![];
    for _ in 0..6 {
        let (install, token) = register(&app).await;
        assert_eq!(verify(&app, &token, proof.clone()).await.0, StatusCode::OK);
        installs.push(install);
    }
    // La plus ancienne liaison est retirée.
    assert_eq!(entitlement(&db, installs[0]).await.0, "none");
    for install in &installs[1..] {
        assert_eq!(entitlement(&db, *install).await.0, "subscribed");
    }
}

#[tokio::test]
async fn invalid_notification_signature_records_nothing() {
    let apple = TestApple::new();
    let (app, _db) = setup(&apple).await;
    let now = Utc::now();
    let body = notification(
        &TestApple::new(),
        "DID_RENEW",
        &transaction(&original(), now, now),
        now,
        None,
    );
    assert_eq!(
        call(
            &app,
            Method::POST,
            "/v1/appstore/notifications",
            None,
            Some(body)
        )
        .await
        .0,
        StatusCode::BAD_REQUEST
    );
}

/// Restauration sur un autre appareil : la transaction garde l'installation de l'achat, accès accordé quand même.
#[tokio::test]
async fn restored_purchase_on_another_install_is_accepted() {
    let apple = TestApple::new();
    let (app, db) = setup(&apple).await;
    let (buyer, _) = register(&app).await;
    let (other, token) = register(&app).await;
    let now = Utc::now();
    let mut tx = transaction(&original(), now + Duration::days(30), now);
    tx["appAccountToken"] = json!(buyer);
    assert_eq!(
        verify(&app, &token, apple.sign(&tx)).await.0,
        StatusCode::OK
    );
    assert_eq!(entitlement(&db, other).await.0, "subscribed");
}

/// Remboursement d'une période passée signé après le renouvellement : l'état courant n'est pas écrasé.
#[tokio::test]
async fn refund_of_a_past_period_keeps_the_current_one() {
    let apple = TestApple::new();
    let (app, db) = setup(&apple).await;
    let id = original();
    let now = Utc::now();
    let (install, token) = register(&app).await;
    let first = transaction(&id, now + Duration::days(7), now);
    assert_eq!(
        verify(&app, &token, apple.sign(&first)).await.0,
        StatusCode::OK
    );
    let renewed_at = now + Duration::seconds(5);
    let renewed = transaction(&id, now + Duration::days(37), renewed_at);
    let body = notification(&apple, "DID_RENEW", &renewed, renewed_at, None);
    assert_eq!(
        call(
            &app,
            Method::POST,
            "/v1/appstore/notifications",
            None,
            Some(body)
        )
        .await
        .0,
        StatusCode::OK
    );

    let refunded_at = now + Duration::seconds(10);
    let mut old = first.clone();
    old["revocationDate"] = json!(ms(refunded_at));
    old["signedDate"] = json!(ms(refunded_at));
    let body = notification(&apple, "REFUND", &old, refunded_at, None);
    assert_eq!(
        call(
            &app,
            Method::POST,
            "/v1/appstore/notifications",
            None,
            Some(body)
        )
        .await
        .0,
        StatusCode::OK
    );
    let (state, until) = entitlement(&db, install).await;
    assert_eq!(state, "subscribed");
    assert!(until.unwrap() > now + Duration::days(36));
}

/// Serveur de production : achats de la revue App Store (bac à sable) acceptés, enregistrés comme tels.
#[tokio::test]
async fn production_verifier_accepts_sandbox_purchases() {
    let apple = TestApple::new();
    let verifier = AppStoreVerifier::new(
        vec![apple.root.clone()],
        true,
        BUNDLE.into(),
        Some(1234567890),
    )
    .unwrap();
    let (app, db) = common::setup_with_verifier(Arc::new(verifier)).await;
    let (_, token) = register(&app).await;
    let id = original();
    let now = Utc::now();
    assert_eq!(
        verify(
            &app,
            &token,
            apple.sign(&transaction(&id, now + Duration::days(7), now))
        )
        .await
        .0,
        StatusCode::OK
    );
    let row = db
        .query_one(Statement::from_sql_and_values(
            DbBackend::Postgres,
            "SELECT environment FROM subscriptions WHERE original_transaction_id = $1",
            [id.into()],
        ))
        .await
        .unwrap()
        .unwrap();
    assert_eq!(row.try_get::<String>("", "environment").unwrap(), "sandbox");
}
