//! « Supprimer toutes mes données » côté serveur (spec 032 S-10) : `DELETE /v1/installs/me`, vrai Postgres.

mod common;

use axum::http::{Method, StatusCode};
use chrono::Utc;
use sea_orm::{ConnectionTrait, DatabaseConnection, DbBackend, Statement, Value};
use serde_json::json;
use uuid::Uuid;

async fn count(db: &DatabaseConnection, sql: &str, value: impl Into<Value>) -> i64 {
    db.query_one(Statement::from_sql_and_values(
        DbBackend::Postgres,
        sql,
        [value.into()],
    ))
    .await
    .unwrap()
    .unwrap()
    .try_get_by_index(0)
    .unwrap()
}

async fn consume(app: &axum::Router, token: &str) {
    let (status, _) = common::call(
        app,
        Method::POST,
        "/v1/quota/consume",
        Some(token),
        Some(json!({ "kind": "meal" })),
    )
    .await;
    assert_eq!(status, StatusCode::OK);
}

async fn erase(app: &axum::Router, token: Option<&str>) -> StatusCode {
    common::call(app, Method::DELETE, "/v1/installs/me", token, None)
        .await
        .0
}

#[tokio::test]
async fn erases_the_install_and_keeps_the_subscription_unlinked() {
    let (app, db) = common::setup().await;
    let (install, token) = common::register(&app).await;
    let (other, other_token) = common::register(&app).await;
    for token in [&token, &other_token] {
        common::subscribe(&app, token).await;
        consume(&app, token).await;
    }
    let row = db
        .query_one(Statement::from_sql_and_values(
            DbBackend::Postgres,
            "SELECT original_transaction_id FROM install_subscriptions WHERE install_id = $1",
            [install.into()],
        ))
        .await
        .unwrap()
        .unwrap();
    let subscription: String = row.try_get("", "original_transaction_id").unwrap();
    common::exec(
        &db,
        "INSERT INTO install_grants (install_id, expires_at, reason) VALUES ($1, now() + interval '3 days', 'test')",
        install,
    )
    .await;

    common::exec(
        &db,
        "INSERT INTO ai_spend (scope, key, day, calls) VALUES ('install', $1::uuid::text, current_date, 1)",
        install,
    )
    .await;

    assert_eq!(erase(&app, Some(&token)).await, StatusCode::NO_CONTENT);
    // Tokens consommés par l'installation effacés avec elle.
    assert_eq!(
        count(
            &db,
            "SELECT count(*) FROM ai_spend WHERE scope = 'install' AND key = $1",
            install.to_string()
        )
        .await,
        0
    );

    for table in [
        "installs WHERE id",
        "ai_usage WHERE install_id",
        "ai_tickets WHERE install_id",
        "install_subscriptions WHERE install_id",
        "install_grants WHERE install_id",
    ] {
        let sql = format!("SELECT count(*) FROM {table} = $1");
        assert_eq!(count(&db, &sql, install).await, 0, "{table}");
    }
    // Comptabilité : l'abonnement reste 25 mois après sa fin, détaché de l'installation.
    assert_eq!(
        count(
            &db,
            "SELECT count(*) FROM subscriptions WHERE original_transaction_id = $1",
            subscription.clone(),
        )
        .await,
        1
    );
    // L'autre installation n'est pas touchée.
    for table in [
        "installs WHERE id",
        "ai_usage WHERE install_id",
        "install_subscriptions WHERE install_id",
    ] {
        let sql = format!("SELECT count(*) FROM {table} = $1");
        assert_eq!(count(&db, &sql, other).await, 1, "{table}");
    }
    let (status, _) = common::call(&app, Method::GET, "/v1/quota", Some(&other_token), None).await;
    assert_eq!(status, StatusCode::OK);

    // Ancien jeton : plus rien ; suppression rejouable.
    let (status, _) = common::call(&app, Method::GET, "/v1/quota", Some(&token), None).await;
    assert_eq!(status, StatusCode::UNAUTHORIZED);
    assert_eq!(erase(&app, Some(&token)).await, StatusCode::NO_CONTENT);
    assert_eq!(erase(&app, None).await, StatusCode::UNAUTHORIZED);
}

#[tokio::test]
async fn an_activated_invite_ends_and_stays_without_the_install() {
    let (app, db) = common::setup().await;
    let (install, token) = common::register(&app).await;
    let code = shreddish_api::invites::create(&db, "Testeur", 30, None, Utc::now())
        .await
        .unwrap()
        .code;
    let (status, _) = common::call(
        &app,
        Method::POST,
        "/v1/invites/redeem",
        Some(&token),
        Some(json!({ "code": code })),
    )
    .await;
    assert_eq!(status, StatusCode::OK);
    let row = db
        .query_one(Statement::from_sql_and_values(
            DbBackend::Postgres,
            "SELECT id FROM invites WHERE install_id = $1",
            [install.into()],
        ))
        .await
        .unwrap()
        .unwrap();
    let invite: Uuid = row.try_get("", "id").unwrap();

    assert_eq!(erase(&app, Some(&token)).await, StatusCode::NO_CONTENT);

    // Gardé (journal de l'éditeur, effacé 25 mois après sa fin), sans installation, accès terminé.
    assert_eq!(
        count(
            &db,
            "SELECT count(*) FROM invites WHERE id = $1 AND install_id IS NULL AND revoked_at IS NULL
               AND access_until <= now()",
            invite,
        )
        .await,
        1
    );
    // Plus réactivable par une nouvelle installation.
    let (_, fresh) = common::register(&app).await;
    let (status, _) = common::call(
        &app,
        Method::POST,
        "/v1/invites/redeem",
        Some(&fresh),
        Some(json!({ "code": code })),
    )
    .await;
    assert_ne!(status, StatusCode::OK);
}

#[tokio::test]
async fn a_revoked_install_can_still_be_erased() {
    let (app, db) = common::setup().await;
    let (install, token) = common::register(&app).await;
    common::exec(
        &db,
        "UPDATE installs SET revoked_at = now() WHERE id = $1",
        install,
    )
    .await;
    assert_eq!(erase(&app, Some(&token)).await, StatusCode::NO_CONTENT);
    assert_eq!(
        count(&db, "SELECT count(*) FROM installs WHERE id = $1", install).await,
        0
    );
}
