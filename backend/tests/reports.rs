//! Repas de l'IA signalé depuis l'app (spec 032).

mod common;

use axum::http::{Method, StatusCode};
use common::*;
use sea_orm::{ConnectionTrait, DbBackend, Statement};
use serde_json::{Value, json};
use shreddish_api::security::Rate;

async fn report(app: &axum::Router, token: Option<&str>, body: Value) -> StatusCode {
    call(app, Method::POST, "/v1/ai/reports", token, Some(body))
        .await
        .0
}

#[tokio::test]
async fn stores_a_report_and_erases_it_with_the_install() {
    let (app, db) = setup().await;
    let (id, token) = register(&app).await;
    let body = json!({ "reason": "allergen", "content": " Riz au thon\n- 80 g de riz\u{0} ", "comment": "" });
    assert_eq!(
        report(&app, None, body.clone()).await,
        StatusCode::UNAUTHORIZED
    );
    assert_eq!(report(&app, Some(&token), body).await, StatusCode::CREATED);
    let rows = || async {
        db.query_all(Statement::from_sql_and_values(
            DbBackend::Postgres,
            "SELECT reason, content, comment FROM ai_reports WHERE install_id = $1",
            [id.into()],
        ))
        .await
        .unwrap()
    };
    let stored = rows().await;
    assert_eq!(stored.len(), 1);
    assert_eq!(
        stored[0].try_get::<String>("", "content").unwrap(),
        "Riz au thon\n- 80 g de riz"
    );
    assert_eq!(
        stored[0].try_get::<Option<String>>("", "comment").unwrap(),
        None
    );
    call(&app, Method::DELETE, "/v1/installs/me", Some(&token), None).await;
    assert!(rows().await.is_empty());
}

#[tokio::test]
async fn refuses_unknown_reasons_and_oversized_texts() {
    let (app, _) = setup().await;
    let (_, token) = register(&app).await;
    for body in [
        json!({ "reason": "boring", "content": "Riz" }),
        json!({ "reason": "other", "content": "  " }),
        json!({ "reason": "other", "content": "é".repeat(4001) }),
        json!({ "reason": "other", "content": "Riz", "comment": "é".repeat(501) }),
    ] {
        assert_eq!(
            report(&app, Some(&token), body).await,
            StatusCode::BAD_REQUEST
        );
    }
    let longest =
        json!({ "reason": "other", "content": "é".repeat(4000), "comment": "é".repeat(500) });
    assert_eq!(
        report(&app, Some(&token), longest).await,
        StatusCode::CREATED
    );
}

#[tokio::test]
async fn reports_are_rate_limited() {
    let mut limits = relaxed_limits();
    limits.reports = Rate::per_hour(2);
    let (app, _) = setup_limits(limits, None).await;
    let (_, token) = register(&app).await;
    let body = json!({ "reason": "wrong", "content": "Riz" });
    for expected in [
        StatusCode::CREATED,
        StatusCode::CREATED,
        StatusCode::TOO_MANY_REQUESTS,
    ] {
        assert_eq!(report(&app, Some(&token), body.clone()).await, expected);
    }
}
