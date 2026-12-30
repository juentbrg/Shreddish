//! Spec 030 : client de l'API Google Play contre un serveur simulé (jeton OAuth du compte de service, lecture
//! `subscriptionsv2`, accusé de réception). Clé RSA de test seulement (`tests/fixtures/google_play_test_key.pem`).

use std::sync::{Arc, Mutex};

use axum::Router;
use axum::extract::{Path, State};
use axum::http::{HeaderMap, StatusCode};
use axum::routing::{get, post};
use axum::{Form, Json};
use chrono::{TimeZone, Utc};
use serde_json::{Value, json};
use shreddish_api::google_play::{GooglePlayVerifier, PlayVerifier, ServiceAccount};

#[derive(Default)]
struct Calls {
    tokens: usize,
    reads: Vec<String>,
    acknowledged: Vec<String>,
}

type Shared = Arc<Mutex<Calls>>;

async fn token(
    State(calls): State<Shared>,
    Form(form): Form<Vec<(String, String)>>,
) -> Json<Value> {
    assert!(
        form.iter()
            .any(|(k, v)| k == "grant_type" && v == "urn:ietf:params:oauth:grant-type:jwt-bearer")
    );
    assert!(
        form.iter()
            .any(|(k, v)| k == "assertion" && v.split('.').count() == 3)
    );
    calls.lock().unwrap().tokens += 1;
    Json(json!({ "access_token": "access-1", "expires_in": 3600, "token_type": "Bearer" }))
}

async fn read(
    State(calls): State<Shared>,
    Path((package, token)): Path<(String, String)>,
    headers: HeaderMap,
) -> Result<Json<Value>, StatusCode> {
    assert_eq!(package, "app.shreddish");
    assert_eq!(headers["authorization"], "Bearer access-1");
    calls.lock().unwrap().reads.push(token.clone());
    if token == "unknown" {
        return Err(StatusCode::NOT_FOUND);
    }
    Ok(Json(json!({
        "kind": "androidpublisher#subscriptionPurchaseV2",
        "subscriptionState": if token == "grace" { "SUBSCRIPTION_STATE_IN_GRACE_PERIOD" } else { "SUBSCRIPTION_STATE_ACTIVE" },
        "startTime": "2026-11-20T10:00:00Z",
        "latestOrderId": "GPA.3300-1111-2222-33333",
        "acknowledgementState": "ACKNOWLEDGEMENT_STATE_PENDING",
        "regionCode": "FR",
        "testPurchase": {},
        "externalAccountIdentifiers": { "obfuscatedExternalAccountId": "8a3d7c2e-1f4b-4e6a-9c1d-2b3e4f5a6b7c" },
        "lineItems": [{
            "productId": "shreddish_monthly",
            "expiryTime": "2026-12-20T10:00:00Z",
            "autoRenewingPlan": { "autoRenewEnabled": true,
                "recurringPrice": { "currencyCode": "EUR", "units": "7", "nanos": 990000000 } },
            "offerDetails": { "basePlanId": "monthly", "offerId": "essai-7-jours" },
            "offerPhase": { "freeTrial": {} }
        }]
    })))
}

async fn acknowledge(
    State(calls): State<Shared>,
    Path((product, token)): Path<(String, String)>,
) -> StatusCode {
    // Chemin réel : `…/tokens/<jeton>:acknowledge`.
    let Some(token) = token.strip_suffix(":acknowledge") else {
        return StatusCode::NOT_FOUND;
    };
    calls
        .lock()
        .unwrap()
        .acknowledged
        .push(format!("{product}/{token}"));
    StatusCode::OK
}

async fn mock() -> (String, Shared) {
    let calls = Shared::default();
    let app = Router::new()
        .route("/token", post(token))
        .route("/androidpublisher/v3/applications/{package}/purchases/subscriptionsv2/tokens/{token}", get(read))
        .route(
            "/androidpublisher/v3/applications/app.shreddish/purchases/subscriptions/{product}/tokens/{token}",
            post(acknowledge),
        )
        .with_state(calls.clone());
    let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
    let base = format!("http://{}", listener.local_addr().unwrap());
    tokio::spawn(async move { axum::serve(listener, app).await.unwrap() });
    (base, calls)
}

fn verifier(base: &str) -> GooglePlayVerifier {
    let account = ServiceAccount {
        client_email: "play@shreddish-test.iam.gserviceaccount.com".into(),
        private_key: include_str!("fixtures/google_play_test_key.pem").into(),
        token_uri: format!("{base}/token"),
    };
    GooglePlayVerifier::new("app.shreddish".into(), account, Some(base.into())).unwrap()
}

#[tokio::test]
async fn reads_maps_and_acknowledges_a_subscription() {
    let (base, calls) = mock().await;
    let play = verifier(&base);
    let now = Utc.with_ymd_and_hms(2026, 11, 30, 12, 0, 0).unwrap();
    let sub = play.subscription("token-1", now).await.unwrap();
    let tx = &sub.transaction;
    assert_eq!(tx.original_transaction_id, "gp:token-1");
    assert_eq!(tx.store, "google_play");
    assert_eq!(tx.environment, "sandbox");
    assert_eq!(tx.product_id, "shreddish_monthly");
    assert_eq!(tx.transaction_id, "GPA.3300-1111-2222-33333");
    assert_eq!(
        tx.expires_at,
        Some(Utc.with_ymd_and_hms(2026, 12, 20, 10, 0, 0).unwrap())
    );
    assert_eq!(tx.offer_type, Some(1));
    assert_eq!(tx.offer_identifier.as_deref(), Some("essai-7-jours"));
    assert_eq!(tx.price_milli, Some(7990));
    assert_eq!(tx.currency.as_deref(), Some("EUR"));
    assert!(tx.app_account_token.is_some());
    assert!(sub.renewal.auto_renew && !sub.renewal.billing_retry);
    assert!(sub.needs_acknowledgement);

    // « # » transmis tel quel : Google reçoit le jeton entier, inconnu, et non « token-1 ».
    play.subscription("token-1#autre", now).await.unwrap();
    assert_eq!(calls.lock().unwrap().reads.pop().as_deref(), Some("token-1#autre"));

    // Jeton d'accès réutilisé ; délai de grâce : accès gardé, nouvel essai de paiement.
    let grace = play.subscription("grace", now).await.unwrap();
    assert!(grace.renewal.billing_retry);
    assert_eq!(grace.renewal.grace_expires_at, grace.transaction.expires_at);
    play.acknowledge("shreddish_monthly", "token-1")
        .await
        .unwrap();
    let calls = calls.lock().unwrap();
    assert_eq!(calls.tokens, 1);
    assert_eq!(calls.reads, ["token-1", "grace"]);
    assert_eq!(calls.acknowledged, ["shreddish_monthly/token-1"]);
}

#[tokio::test]
async fn unknown_token_is_an_invalid_request() {
    let (base, _) = mock().await;
    let error = verifier(&base)
        .subscription("unknown", Utc::now())
        .await
        .unwrap_err();
    assert_eq!(error.code(), "invalid_request");
}
