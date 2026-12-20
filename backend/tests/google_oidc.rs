//! Spec 032 S-21 : notifications Google Play authentifiées par jeton OIDC (signé ici par une clé RSA de test,
//! `fixtures/google_play_test_key.pem`, clés publiques `fixtures/google_oidc_test_jwks.json`), secret d'adresse en
//! repli seulement s'il est configuré. Vrai Postgres.

mod common;

use std::sync::Arc;
use std::sync::atomic::{AtomicUsize, Ordering};
use std::time::Duration;

use async_trait::async_trait;
use axum::Router;
use axum::body::Body;
use axum::http::{Request, StatusCode};
use base64::Engine;
use chrono::Utc;
use serde_json::json;
use shreddish_api::google_oidc::{KeySource, PushOidc, PushOidcConfig};
use tower::ServiceExt;
use uuid::Uuid;

const AUDIENCE: &str = "https://shreddish.test/v1/googleplay/notifications";
const EMAIL: &str = "rtdn-push@shreddish.iam.gserviceaccount.com";
const JWKS: &str = include_str!("fixtures/google_oidc_test_jwks.json");

/// Clés de test, lectures comptées.
struct CountingKeys(AtomicUsize);

#[async_trait]
impl KeySource for CountingKeys {
    async fn fetch(&self) -> Result<(String, Option<Duration>), String> {
        self.0.fetch_add(1, Ordering::SeqCst);
        Ok((JWKS.into(), Some(Duration::from_secs(3600))))
    }
}

/// Google injoignable.
struct DownKeys;

#[async_trait]
impl KeySource for DownKeys {
    async fn fetch(&self) -> Result<(String, Option<Duration>), String> {
        Err("injoignable".into())
    }
}

fn oidc(source: Arc<dyn KeySource>) -> Arc<PushOidc> {
    Arc::new(PushOidc::new(
        PushOidcConfig {
            audience: AUDIENCE.into(),
            service_account_email: EMAIL.into(),
        },
        source,
    ))
}

fn sign(claims: serde_json::Value, kid: &str) -> String {
    let key = jsonwebtoken::EncodingKey::from_rsa_pem(include_bytes!(
        "fixtures/google_play_test_key.pem"
    ))
    .unwrap();
    let mut header = jsonwebtoken::Header::new(jsonwebtoken::Algorithm::RS256);
    header.kid = Some(kid.into());
    jsonwebtoken::encode(&header, &claims, &key).unwrap()
}

fn claims() -> serde_json::Value {
    let now = Utc::now().timestamp();
    json!({
        "iss": "https://accounts.google.com", "aud": AUDIENCE, "email": EMAIL, "email_verified": true,
        "sub": "1234567890", "iat": now, "exp": now + 3600
    })
}

fn good_token() -> String {
    sign(claims(), "test-kid")
}

/// Notification de test de la console (sans abonnement) : 204 dès que l'authentification passe.
async fn push(app: &Router, bearer: Option<&str>, query_token: Option<&str>) -> StatusCode {
    let data = json!({ "version": "1.0", "packageName": "app.shreddish", "eventTimeMillis": "1795990000000",
        "testNotification": { "version": "1.0" } });
    let body = json!({
        "message": { "data": base64::engine::general_purpose::STANDARD.encode(data.to_string()),
            "messageId": Uuid::new_v4().to_string(), "publishTime": "2026-12-20T10:00:00Z" },
        "subscription": "projects/shreddish/subscriptions/rtdn"
    });
    let uri = match query_token {
        Some(token) => format!("/v1/googleplay/notifications?token={token}"),
        None => "/v1/googleplay/notifications".into(),
    };
    let mut request = Request::post(uri).header("content-type", "application/json");
    if let Some(bearer) = bearer {
        request = request.header("authorization", format!("Bearer {bearer}"));
    }
    app.clone()
        .oneshot(request.body(Body::from(body.to_string())).unwrap())
        .await
        .unwrap()
        .status()
}

#[tokio::test]
async fn signed_token_is_accepted_and_keys_are_cached() {
    let keys = Arc::new(CountingKeys(AtomicUsize::new(0)));
    let (app, _) = common::setup_play_push(Some(oidc(keys.clone())), None).await;
    assert_eq!(
        push(&app, Some(&good_token()), None).await,
        StatusCode::NO_CONTENT
    );
    assert_eq!(
        push(&app, Some(&good_token()), None).await,
        StatusCode::NO_CONTENT
    );
    assert_eq!(keys.0.load(Ordering::SeqCst), 1, "clés gardées (max-age)");
    // Émetteur sans schéma aussi admis.
    let mut short_issuer = claims();
    short_issuer["iss"] = json!("accounts.google.com");
    assert_eq!(
        push(&app, Some(&sign(short_issuer, "test-kid")), None).await,
        StatusCode::NO_CONTENT
    );
}

#[tokio::test]
async fn bad_tokens_are_rejected() {
    let keys = Arc::new(CountingKeys(AtomicUsize::new(0)));
    let (app, _) = common::setup_play_push(Some(oidc(keys.clone())), None).await;
    assert_eq!(push(&app, None, None).await, StatusCode::UNAUTHORIZED);
    assert_eq!(
        push(&app, Some("pas-un-jwt"), None).await,
        StatusCode::UNAUTHORIZED
    );
    let cases: [(&str, serde_json::Value); 6] = [
        ("audience", json!({ "aud": "https://autre.test/" })),
        ("émetteur", json!({ "iss": "https://evil.example.com" })),
        (
            "adresse",
            json!({ "email": "autre@shreddish.iam.gserviceaccount.com" }),
        ),
        ("adresse non vérifiée", json!({ "email_verified": false })),
        ("sans adresse", json!({ "email": null })),
        (
            "périmé",
            json!({ "exp": Utc::now().timestamp() - 3600, "iat": Utc::now().timestamp() - 7200 }),
        ),
    ];
    for (name, patch) in cases {
        let mut claims = claims();
        for (key, value) in patch.as_object().unwrap() {
            if value.is_null() {
                claims.as_object_mut().unwrap().remove(key);
            } else {
                claims[key] = value.clone();
            }
        }
        assert_eq!(
            push(&app, Some(&sign(claims, "test-kid")), None).await,
            StatusCode::UNAUTHORIZED,
            "{name}"
        );
    }
    // Signature altérée.
    let token = good_token();
    let (head, signature) = token.rsplit_once('.').unwrap();
    let engine = base64::engine::general_purpose::URL_SAFE_NO_PAD;
    let mut bytes = engine.decode(signature).unwrap();
    bytes[0] ^= 1;
    let tampered = format!("{head}.{}", engine.encode(bytes));
    assert_eq!(
        push(&app, Some(&tampered), None).await,
        StatusCode::UNAUTHORIZED
    );
    // Clé inconnue : une seule nouvelle lecture (rotation), pas une par requête.
    let before = keys.0.load(Ordering::SeqCst);
    assert_eq!(
        push(&app, Some(&sign(claims(), "autre-kid")), None).await,
        StatusCode::UNAUTHORIZED
    );
    assert_eq!(
        push(&app, Some(&sign(claims(), "autre-kid")), None).await,
        StatusCode::UNAUTHORIZED
    );
    assert!(keys.0.load(Ordering::SeqCst) <= before + 1);
}

#[tokio::test]
async fn url_token_is_a_fallback_only_when_configured() {
    // OIDC seul : le secret d'adresse ne vaut rien.
    let (app, _) = common::setup_play_push(
        Some(oidc(Arc::new(CountingKeys(AtomicUsize::new(0))))),
        None,
    )
    .await;
    assert_eq!(
        push(&app, None, Some(common::PLAY_PUSH_TOKEN)).await,
        StatusCode::UNAUTHORIZED
    );
    // OIDC et secret : l'un ou l'autre.
    let (app, _) = common::setup_play_push(
        Some(oidc(Arc::new(CountingKeys(AtomicUsize::new(0))))),
        Some(common::PLAY_PUSH_TOKEN),
    )
    .await;
    assert_eq!(
        push(&app, None, Some(common::PLAY_PUSH_TOKEN)).await,
        StatusCode::NO_CONTENT
    );
    assert_eq!(
        push(&app, Some(&good_token()), None).await,
        StatusCode::NO_CONTENT
    );
    assert_eq!(
        push(
            &app,
            Some("pas-un-jwt"),
            Some("faux-secret-0123456789abcdef")
        )
        .await,
        StatusCode::UNAUTHORIZED
    );
    // Rien de configuré : route absente.
    let (app, _) = common::setup_play_push(None, None).await;
    assert_eq!(
        push(&app, Some(&good_token()), None).await,
        StatusCode::NOT_FOUND
    );
}

#[tokio::test]
async fn unreachable_google_keys_ask_for_a_retry() {
    let (app, _) = common::setup_play_push(Some(oidc(Arc::new(DownKeys))), None).await;
    assert_eq!(
        push(&app, Some(&good_token()), None).await,
        StatusCode::SERVICE_UNAVAILABLE
    );
}
