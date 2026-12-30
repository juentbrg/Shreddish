//! Garde-fous de l'IA contre une app modifiée (spec 032 S-14) : débit du proxy, signalement, plafond par
//! abonnement, coût estimé à partir des tokens réels, coupe-circuit. OpenAI simulé : aucun appel facturé.

mod common;

use std::convert::Infallible;
use std::sync::Arc;
use std::sync::atomic::{AtomicI64, Ordering};
use std::time::Duration;

use axum::body::Body;
use axum::extract::State;
use axum::http::{HeaderMap, Method, Request, StatusCode};
use axum::response::{IntoResponse, Response};
use axum::routing::post;
use axum::{Json, Router};
use chrono::Utc;
use common::*;
use futures::StreamExt;
use http_body_util::BodyExt;
use sea_orm::{ConnectionTrait, DatabaseConnection, DbBackend, Statement};
use serde_json::{Value, json};
use shreddish_api::AiClient;
use shreddish_api::config::{AiPolicy, OpenAiConfig};
use shreddish_api::security::Rate;
use tower::ServiceExt;
use uuid::Uuid;

/// OpenAI simulé : `usage` avec `output` tokens de sortie (1 000 d'entrée, 200 en cache). `output` négatif :
/// génération lente (réponse, ou fin du flux, après 5 s) pour les clients qui partent avant la fin.
async fn fake_openai(output: Arc<AtomicI64>) -> AiClient {
    async fn reply(State(output): State<Arc<AtomicI64>>, Json(body): Json<Value>) -> Response {
        let tokens = output.load(Ordering::SeqCst);
        let slow = tokens < 0;
        let usage = json!({ "input_tokens": 1000, "input_tokens_details": { "cached_tokens": 200 },
            "output_tokens": tokens.abs() });
        if body["stream"] == json!(true) {
            let completed = json!({ "type": "response.completed",
                "response": { "status": "completed", "output": [], "usage": usage } });
            let delta = "data: {\"type\":\"response.output_text.delta\",\"delta\":\"{}\"}\n\n";
            let end = format!("data: {completed}\n\n");
            let stream = futures::stream::once(
                async move { Ok::<_, Infallible>(delta.to_owned()) },
            )
            .chain(futures::stream::once(async move {
                if slow {
                    tokio::time::sleep(Duration::from_secs(5)).await;
                }
                Ok::<_, Infallible>(end)
            }));
            return (
                [("content-type", "text/event-stream")],
                Body::from_stream(stream),
            )
                .into_response();
        }
        if slow {
            tokio::time::sleep(Duration::from_secs(5)).await;
        }
        Json(json!({ "status": "completed", "output": [], "usage": usage })).into_response()
    }
    let app = Router::new()
        .route("/v1/responses", post(reply))
        .with_state(output);
    let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
    let base = format!("http://{}/v1", listener.local_addr().unwrap());
    tokio::spawn(async move { axum::serve(listener, app).await.unwrap() });
    AiClient::new(OpenAiConfig::new("sk-serveur", base)).unwrap()
}

async fn subscribed(app: &Router) -> (Uuid, String) {
    let (id, token) = register(app).await;
    subscribe(app, &token).await;
    (id, token)
}

async fn consume(app: &Router, token: &str, kind: &str) -> (StatusCode, Value) {
    call(
        app,
        Method::POST,
        "/v1/quota/consume",
        Some(token),
        Some(json!({ "kind": kind })),
    )
    .await
}

async fn ticket(app: &Router, token: &str) -> String {
    let (status, body) = consume(app, token, "week").await;
    assert_eq!(status, StatusCode::OK, "{body}");
    body["ticket"]["id"].as_str().unwrap().to_owned()
}

async fn proxy(
    app: &Router,
    token: &str,
    ticket: &str,
    stream: bool,
) -> (StatusCode, HeaderMap, Value) {
    let body = json!({
        "input": r#"{"task":"week","day_count":7}"#,
        "stream": stream,
        "text": { "format": { "type": "json_schema", "name": "WeekPlanResponse", "schema": { "type": "object" } } },
    });
    let request = Request::post("/v1/ai/responses")
        .header("authorization", format!("Bearer {token}"))
        .header("x-shreddish-ticket", ticket)
        .header("content-type", "application/json")
        .body(Body::from(body.to_string()))
        .unwrap();
    let response = app.clone().oneshot(request).await.unwrap();
    let (status, headers) = (response.status(), response.headers().clone());
    let bytes = response.into_body().collect().await.unwrap().to_bytes();
    (
        status,
        headers,
        serde_json::from_slice(&bytes).unwrap_or(Value::Null),
    )
}

async fn sql(db: &DatabaseConnection, query: &str, values: Vec<sea_orm::Value>) {
    db.execute(Statement::from_sql_and_values(
        DbBackend::Postgres,
        query,
        values,
    ))
    .await
    .unwrap();
}

/// Tokens de sortie enregistrés aujourd'hui pour une portée.
async fn output_tokens(db: &DatabaseConnection, scope: &str, key: &str) -> Option<i64> {
    db.query_one(Statement::from_sql_and_values(
        DbBackend::Postgres,
        "SELECT output_tokens FROM ai_spend WHERE scope = $1 AND key = $2 AND day = $3",
        [scope.into(), key.into(), Utc::now().date_naive().into()],
    ))
    .await
    .unwrap()
    .map(|row| row.try_get::<i64>("", "output_tokens").unwrap())
}

async fn original_transaction(db: &DatabaseConnection, install: Uuid) -> String {
    db.query_one(Statement::from_sql_and_values(
        DbBackend::Postgres,
        "SELECT original_transaction_id FROM install_subscriptions WHERE install_id = $1",
        [install.into()],
    ))
    .await
    .unwrap()
    .unwrap()
    .try_get("", "original_transaction_id")
    .unwrap()
}

/// Installation liée au même abonnement qu'une autre (autre appareil du foyer).
async fn link_to(db: &DatabaseConnection, install: Uuid, original: &str) {
    sql(
        db,
        "INSERT INTO install_subscriptions (install_id, original_transaction_id) VALUES ($1, $2)",
        vec![install.into(), original.into()],
    )
    .await;
    sql(
        db,
        "UPDATE installs SET entitlement = 'subscribed', subscription_expires_at = now() + interval '30 days'
         WHERE id = $1",
        vec![install.into()],
    )
    .await;
}

#[tokio::test]
async fn proxy_burst_is_refused_with_retry_after_and_repeat_offender_is_flagged() {
    let mut limits = relaxed_limits();
    limits.ai_minute = Rate::per_minute(2);
    let policy = AiPolicy {
        strikes: 1,
        ..ai_policy()
    };
    let (app, db) = setup_ai_guard(
        Some(fake_openai(Arc::new(AtomicI64::new(10))).await),
        limits,
        policy,
    )
    .await;
    let (id, token) = subscribed(&app).await;
    let ticket = ticket(&app, &token).await;
    for _ in 0..2 {
        assert_eq!(proxy(&app, &token, &ticket, false).await.0, StatusCode::OK);
    }
    let (status, headers, body) = proxy(&app, &token, &ticket, false).await;
    assert_eq!(status, StatusCode::TOO_MANY_REQUESTS);
    assert_eq!(body["error"]["code"], "rate_limited");
    assert!(headers.contains_key("retry-after"));

    // Signalée : plus d'action ni d'appel, motif `flagged`, remise à la fin du signalement.
    let (status, body) = consume(&app, &token, "meal").await;
    assert_eq!(status, StatusCode::TOO_MANY_REQUESTS);
    assert_eq!(body["error"]["code"], "quota_exceeded");
    assert_eq!(body["error"]["details"]["scope"], "flagged");
    let row = db
        .query_one(Statement::from_sql_and_values(
            DbBackend::Postgres,
            "SELECT ai_flag_reason, ai_flagged_until > now() + interval '23 hours' AS long
             FROM installs WHERE id = $1",
            [id.into()],
        ))
        .await
        .unwrap()
        .unwrap();
    assert_eq!(
        row.try_get::<String>("", "ai_flag_reason").unwrap(),
        "débit"
    );
    assert!(row.try_get::<bool>("", "long").unwrap());
    // Signalement levé (back-office) : IA rendue.
    sql(
        &db,
        "UPDATE installs SET ai_flagged_at = NULL, ai_flagged_until = NULL WHERE id = $1",
        vec![id.into()],
    )
    .await;
    assert_eq!(consume(&app, &token, "meal").await.0, StatusCode::OK);
}

#[tokio::test]
async fn subscription_cap_spans_installs_and_survives_reinstall() {
    let (app, db) = setup_ai_guard(None, relaxed_limits(), ai_policy()).await;
    let (first, first_token) = subscribed(&app).await;
    let original = original_transaction(&db, first).await;
    let (second, second_token) = register(&app).await;
    link_to(&db, second, &original).await;
    // Quota d'une installation : 3 semaines ; abonnement : 6.
    for token in [&first_token, &second_token] {
        for _ in 0..3 {
            assert_eq!(consume(&app, token, "week").await.0, StatusCode::OK);
        }
    }
    let (third, third_token) = register(&app).await;
    link_to(&db, third, &original).await;
    let (status, body) = consume(&app, &third_token, "week").await;
    assert_eq!(status, StatusCode::TOO_MANY_REQUESTS);
    assert_eq!(body["error"]["code"], "quota_exceeded");
    assert_eq!(body["error"]["details"]["limit"], 6);
    // Refus de l'abonnement : action de l'installation non comptée.
    let snapshot = call(&app, Method::GET, "/v1/quota", Some(&third_token), None)
        .await
        .1;
    assert_eq!(snapshot["kinds"]["week"]["used"], 0);
    // Autre type d'action : libre.
    assert_eq!(consume(&app, &third_token, "meal").await.0, StatusCode::OK);

    // Installation supprimée puis recréée sur le même abonnement : compteur de l'abonnement gardé.
    let (status, _) = call(
        &app,
        Method::DELETE,
        "/v1/installs/me",
        Some(&second_token),
        None,
    )
    .await;
    assert_eq!(status, StatusCode::NO_CONTENT);
    let (fourth, fourth_token) = register(&app).await;
    link_to(&db, fourth, &original).await;
    assert_eq!(
        consume(&app, &fourth_token, "week").await.0,
        StatusCode::TOO_MANY_REQUESTS
    );
}

#[tokio::test]
async fn real_tokens_are_recorded_and_daily_cost_cap_refuses() {
    // Plafond 0,001 $ : 3 000 tokens de sortie à 0,50 $ le million (0,0015 $) le dépassent en un appel.
    let policy = AiPolicy {
        daily_cost_cap_usd: 0.001,
        ..ai_policy()
    };
    let (app, db) = setup_ai_guard(
        Some(fake_openai(Arc::new(AtomicI64::new(3000))).await),
        relaxed_limits(),
        policy,
    )
    .await;
    let (id, token) = subscribed(&app).await;
    let original = original_transaction(&db, id).await;
    let ticket = ticket(&app, &token).await;
    assert_eq!(proxy(&app, &token, &ticket, false).await.0, StatusCode::OK);
    assert_eq!(
        output_tokens(&db, "install", &id.to_string()).await,
        Some(3000)
    );
    assert_eq!(
        output_tokens(&db, "subscription", &original).await,
        Some(3000)
    );
    assert!(output_tokens(&db, "global", "").await.unwrap() >= 3000);

    let (status, _, body) = proxy(&app, &token, &ticket, false).await;
    assert_eq!(status, StatusCode::TOO_MANY_REQUESTS);
    assert_eq!(body["error"]["code"], "quota_exceeded");
    assert_eq!(body["error"]["details"]["scope"], "cost");
    let (status, body) = consume(&app, &token, "recipe").await;
    assert_eq!(status, StatusCode::TOO_MANY_REQUESTS);
    assert_eq!(body["error"]["details"]["scope"], "cost");

    // Autre appareil du même abonnement : plafond partagé.
    let (other, other_token) = register(&app).await;
    link_to(&db, other, &original).await;
    let (status, body) = consume(&app, &other_token, "recipe").await;
    assert_eq!(status, StatusCode::TOO_MANY_REQUESTS);
    assert_eq!(body["error"]["details"]["scope"], "cost");
}

#[tokio::test]
async fn streamed_usage_is_recorded_when_the_stream_ends() {
    let (app, db) = setup_ai_guard(
        Some(fake_openai(Arc::new(AtomicI64::new(1234))).await),
        relaxed_limits(),
        ai_policy(),
    )
    .await;
    let (id, token) = subscribed(&app).await;
    let ticket = ticket(&app, &token).await;
    assert_eq!(proxy(&app, &token, &ticket, true).await.0, StatusCode::OK);
    // Enregistré en tâche de fond à la fin du flux.
    let mut recorded = None;
    for _ in 0..50 {
        recorded = output_tokens(&db, "install", &id.to_string()).await;
        if recorded.is_some() {
            break;
        }
        tokio::time::sleep(Duration::from_millis(20)).await;
    }
    assert_eq!(recorded, Some(1234));
}

#[tokio::test]
async fn global_cost_breaker_answers_503() {
    let policy = AiPolicy {
        global_daily_cost_cap_usd: 1e-9,
        ..ai_policy()
    };
    let (app, db) = setup_ai_guard(None, relaxed_limits(), policy).await;
    sql(
        &db,
        "INSERT INTO ai_spend (scope, key, day, calls, output_tokens) VALUES ('global', '', $1, 1, 1)
         ON CONFLICT (scope, key, day) DO UPDATE SET output_tokens = ai_spend.output_tokens + 1",
        vec![Utc::now().date_naive().into()],
    )
    .await;
    let (_, token) = subscribed(&app).await;
    let (status, body) = consume(&app, &token, "meal").await;
    assert_eq!(status, StatusCode::SERVICE_UNAVAILABLE);
    assert_eq!(body["error"]["code"], "ai_unavailable");
}

/// Tokens enregistrés aujourd'hui pour l'installation, attendus jusqu'à 2 s (enregistrement en tâche de fond).
async fn wait_output(db: &DatabaseConnection, install: Uuid) -> Option<i64> {
    for _ in 0..100 {
        if let Some(tokens) = output_tokens(db, "install", &install.to_string()).await {
            return Some(tokens);
        }
        tokio::time::sleep(Duration::from_millis(20)).await;
    }
    None
}

fn request(token: &str, ticket: &str, stream: bool) -> Request<Body> {
    let body = json!({
        "input": r#"{"task":"week","day_count":7}"#,
        "stream": stream,
        "text": { "format": { "type": "json_schema", "name": "WeekPlanResponse", "schema": { "type": "object" } } },
    });
    Request::post("/v1/ai/responses")
        .header("authorization", format!("Bearer {token}"))
        .header("x-shreddish-ticket", ticket)
        .header("content-type", "application/json")
        .body(Body::from(body.to_string()))
        .unwrap()
}

#[tokio::test]
async fn client_leaving_during_generation_is_still_charged() {
    // App modifiée qui raccroche avant la réponse : appel compté au maximum de sortie (16 000 tokens).
    let (app, db) = setup_ai_guard(
        Some(fake_openai(Arc::new(AtomicI64::new(-500))).await),
        relaxed_limits(),
        ai_policy(),
    )
    .await;
    let (id, token) = subscribed(&app).await;
    let ticket = ticket(&app, &token).await;
    let abandoned = tokio::time::timeout(
        Duration::from_millis(300),
        app.clone().oneshot(request(&token, &ticket, false)),
    )
    .await;
    assert!(abandoned.is_err());
    assert_eq!(wait_output(&db, id).await, Some(16_000));
}

#[tokio::test]
async fn client_cutting_a_stream_is_still_charged() {
    let (app, db) = setup_ai_guard(
        Some(fake_openai(Arc::new(AtomicI64::new(-500))).await),
        relaxed_limits(),
        ai_policy(),
    )
    .await;
    let (id, token) = subscribed(&app).await;
    let ticket = ticket(&app, &token).await;
    let response = app
        .clone()
        .oneshot(request(&token, &ticket, true))
        .await
        .unwrap();
    assert_eq!(response.status(), StatusCode::OK);
    let mut body = response.into_body();
    // Premier morceau lu, puis départ avant l'événement final : tokens estimés sur ce qui a été reçu.
    let first = body.frame().await.unwrap().unwrap();
    assert!(first.is_data());
    drop(body);
    // Texte reçu (2 octets) et réflexion comptée par excès, pas l'habillage des événements.
    let tokens = wait_output(&db, id).await.unwrap();
    assert!((1_000..1_100).contains(&tokens), "{tokens}");
}
