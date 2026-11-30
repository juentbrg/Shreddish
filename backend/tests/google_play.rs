//! Spec 030 : plateforme des installations, abonnements Google Play (preuve, notifications), vrai Postgres.

mod common;

use axum::Router;
use axum::body::Body;
use axum::http::{Method, Request, StatusCode};
use base64::Engine;
use sea_orm::{ConnectionTrait, DatabaseConnection, DbBackend, Statement};
use serde_json::json;
use tower::ServiceExt;
use uuid::Uuid;

async fn platform(db: &DatabaseConnection, id: Uuid) -> String {
    db.query_one(Statement::from_sql_and_values(
        DbBackend::Postgres,
        "SELECT platform FROM installs WHERE id = $1",
        vec![id.into()],
    ))
    .await
    .unwrap()
    .unwrap()
    .try_get("", "platform")
    .unwrap()
}

async fn register_android(app: &Router) -> (Uuid, String) {
    let (status, body) = common::call(
        app,
        Method::POST,
        "/v1/installs",
        None,
        Some(json!({ "platform": "android" })),
    )
    .await;
    assert_eq!(status, StatusCode::CREATED);
    (
        body["install_id"].as_str().unwrap().parse().unwrap(),
        body["token"].as_str().unwrap().into(),
    )
}

async fn push(
    app: &Router,
    token: &str,
    message_id: &str,
    kind: i64,
    purchase_token: &str,
) -> StatusCode {
    let data = json!({
        "version": "1.0", "packageName": "app.shreddish", "eventTimeMillis": "1795990000000",
        "subscriptionNotification": { "version": "1.0", "notificationType": kind, "purchaseToken": purchase_token,
            "subscriptionId": "shreddish_monthly" }
    });
    let body = json!({
        "message": { "data": base64::engine::general_purpose::STANDARD.encode(data.to_string()), "messageId": message_id,
            "publishTime": "2026-11-30T10:00:00Z" },
        "subscription": "projects/shreddish/subscriptions/rtdn"
    });
    let request = Request::post(format!("/v1/googleplay/notifications?token={token}"))
        .header("content-type", "application/json")
        .body(Body::from(body.to_string()))
        .unwrap();
    app.clone().oneshot(request).await.unwrap().status()
}

#[tokio::test]
async fn installs_declare_their_platform() {
    let (app, db) = common::setup().await;
    let (ios, _) = common::register(&app).await;
    assert_eq!(platform(&db, ios).await, "ios");
    let (android, _) = register_android(&app).await;
    assert_eq!(platform(&db, android).await, "android");
    let (status, body) = common::call(
        &app,
        Method::POST,
        "/v1/installs",
        None,
        Some(json!({ "platform": "windows" })),
    )
    .await;
    assert_eq!(status, StatusCode::BAD_REQUEST, "{body}");
}

#[tokio::test]
async fn play_purchase_subscribes_and_revocation_removes_access() {
    let (app, db) = common::setup().await;
    let (install, token) = register_android(&app).await;
    let purchase = format!("dev-play:30:{}", Uuid::new_v4());
    let (status, body) = common::call(
        &app,
        Method::POST,
        "/v1/entitlements/verify",
        Some(&token),
        Some(json!({ "store": "google_play", "purchase_token": purchase })),
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{body}");
    assert_eq!(body["entitlement"], "subscribed");
    let store: String = db
        .query_one(Statement::from_sql_and_values(
            DbBackend::Postgres,
            "SELECT store FROM subscriptions WHERE original_transaction_id = $1",
            vec![format!("gp:{purchase}").into()],
        ))
        .await
        .unwrap()
        .unwrap()
        .try_get("", "store")
        .unwrap();
    assert_eq!(store, "google_play");

    // Secret faux : refusé, rien d'enregistré.
    assert_eq!(
        push(&app, "wrong-token-0123456789abcdef", "m-0", 12, &purchase).await,
        StatusCode::UNAUTHORIZED
    );
    let message = Uuid::new_v4().to_string();
    assert_eq!(
        push(&app, common::PLAY_PUSH_TOKEN, &message, 12, &purchase).await,
        StatusCode::NO_CONTENT
    );
    // Doublon : accepté, sans effet.
    assert_eq!(
        push(&app, common::PLAY_PUSH_TOKEN, &message, 12, &purchase).await,
        StatusCode::NO_CONTENT
    );
    let entitlement: String = db
        .query_one(Statement::from_sql_and_values(
            DbBackend::Postgres,
            "SELECT entitlement FROM installs WHERE id = $1",
            vec![install.into()],
        ))
        .await
        .unwrap()
        .unwrap()
        .try_get("", "entitlement")
        .unwrap();
    assert_eq!(entitlement, "none");
    let events: i64 = db
        .query_one(Statement::from_sql_and_values(
            DbBackend::Postgres,
            "SELECT count(*) AS n FROM subscription_events WHERE notification_uuid = $1",
            vec![format!("gp:{message}").into()],
        ))
        .await
        .unwrap()
        .unwrap()
        .try_get("", "n")
        .unwrap();
    assert_eq!(events, 1);
}

#[tokio::test]
async fn play_proof_without_token_is_rejected() {
    let (app, _) = common::setup().await;
    let (_, token) = register_android(&app).await;
    let (status, _) = common::call(
        &app,
        Method::POST,
        "/v1/entitlements/verify",
        Some(&token),
        Some(json!({ "store": "google_play" })),
    )
    .await;
    assert_eq!(status, StatusCode::BAD_REQUEST);
}
