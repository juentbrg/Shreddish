//! Outils communs des tests d'intégration : vrai Postgres (`TEST_DATABASE_URL`, base de `compose.yaml`).
#![allow(dead_code)]

use std::sync::{Arc, OnceLock};

use axum::Router;
use axum::body::Body;
use axum::http::{Method, Request, StatusCode};
use http_body_util::BodyExt;
use sea_orm::{ConnectionTrait, Database, DatabaseConnection, DbBackend, Statement};

use serde_json::{Value, json};
use shreddish_api::config::{Limits, TicketPolicy};
use shreddish_api::entitlement::{DevVerifier, Verifier};

use shreddish_api::{AiClient, AppState, router};
use tower::ServiceExt;
use uuid::Uuid;

pub const LIMITS: Limits = Limits {
    week: 3,
    meal: 30,
    day: 10,
    recipe: 50,
};

/// Plafond par abonnement des tests : 2× le quota d'une installation.
pub const SUBSCRIPTION_LIMITS: Limits = Limits {
    week: 6,
    meal: 60,
    day: 20,
    recipe: 100,
};

/// Garde-fous de l'IA des tests : plafonds par abonnement ci-dessus, le reste par défaut (production).
pub fn ai_policy() -> shreddish_api::config::AiPolicy {
    shreddish_api::config::AiPolicy {
        subscription: SUBSCRIPTION_LIMITS,
        ..Default::default()
    }
}

/// Secret des notifications Google Play des tests.
pub const PLAY_PUSH_TOKEN: &str = "test-push-token-0123456789abcdef";

pub fn database_url() -> String {
    dotenvy::from_filename(concat!(env!("CARGO_MANIFEST_DIR"), "/.env.example")).ok();
    std::env::var("TEST_DATABASE_URL")
        .expect("TEST_DATABASE_URL manquant : docker compose -f backend/compose.yaml up -d")
}

/// Migrations une seule fois par binaire de test, dans leur propre runtime.
pub fn migrate_once() {
    static DONE: OnceLock<()> = OnceLock::new();
    DONE.get_or_init(|| {
        std::thread::spawn(|| {
            tokio::runtime::Runtime::new().unwrap().block_on(async {
                let db = Database::connect(database_url()).await.unwrap();
                shreddish_api::migration::migrate(&db).await.unwrap();
            });
        })
        .join()
        .unwrap();
    });
}

pub async fn setup() -> (Router, DatabaseConnection) {
    setup_with(None).await
}

/// `ai` : client OpenAI (simulé), absent = service IA coupé.
pub async fn setup_with(ai: Option<AiClient>) -> (Router, DatabaseConnection) {
    setup_full(ai, Arc::new(DevVerifier)).await
}

/// Vérificateur choisi (App Store avec racine de test, spec 028).
pub async fn setup_with_verifier(verifier: Arc<dyn Verifier>) -> (Router, DatabaseConnection) {
    setup_full(None, verifier).await
}

pub async fn setup_full(
    ai: Option<AiClient>,
    verifier: Arc<dyn Verifier>,
) -> (Router, DatabaseConnection) {
    setup_state(ai, verifier, None).await
}

/// Limites de débit relâchées : les tests enchaînent les requêtes depuis la même adresse.
pub fn relaxed_limits() -> shreddish_api::security::RateLimits {
    use shreddish_api::security::Rate;
    let many = Rate::per_minute(1_000_000);
    shreddish_api::security::RateLimits {
        admin: many,
        login: Rate::per_minute(5),
        login_global: many,
        installs: many,
        notifications: many,
        app: many,
        app_address: many,
        api: many,
        invites: many,
        ai_minute: many,
        ai_hour: many,
        reports: many,
    }
}

/// Back-office monté (spec 028).
pub async fn setup_admin(
    admin: shreddish_api::config::AdminConfig,
) -> (Router, DatabaseConnection) {
    setup_state(None, Arc::new(DevVerifier), Some(admin)).await
}

/// Limites de débit choisies (tests de sécurité).
pub async fn setup_limits(
    limits: shreddish_api::security::RateLimits,
    admin: Option<shreddish_api::config::AdminConfig>,
) -> (Router, DatabaseConnection) {
    setup_with_limits(None, Arc::new(DevVerifier), admin, limits, true).await
}

/// Sans proxy de confiance : `X-Real-IP` ignoré (tests de sécurité).
pub async fn setup_untrusted(
    limits: shreddish_api::security::RateLimits,
) -> (Router, DatabaseConnection) {
    setup_with_limits(None, Arc::new(DevVerifier), None, limits, false).await
}

async fn setup_state(
    ai: Option<AiClient>,
    verifier: Arc<dyn Verifier>,
    admin: Option<shreddish_api::config::AdminConfig>,
) -> (Router, DatabaseConnection) {
    setup_with_limits(ai, verifier, admin, relaxed_limits(), true).await
}

async fn setup_with_limits(
    ai: Option<AiClient>,
    verifier: Arc<dyn Verifier>,
    admin: Option<shreddish_api::config::AdminConfig>,
    rate_limits: shreddish_api::security::RateLimits,
    trust_proxy: bool,
) -> (Router, DatabaseConnection) {
    let (state, db) = state_with_limits(ai, verifier, admin, rate_limits, trust_proxy).await;
    (router(state), db)
}

/// Garde-fous de l'IA choisis : limites de débit et réglages (spec 032 S-14).
pub async fn setup_ai_guard(
    ai: Option<AiClient>,
    rate_limits: shreddish_api::security::RateLimits,
    policy: shreddish_api::config::AiPolicy,
) -> (Router, DatabaseConnection) {
    let (mut state, db) =
        state_with_limits(ai, Arc::new(DevVerifier), None, rate_limits, true).await;
    state.ai_guard = Arc::new(shreddish_api::ai_guard::AiGuard::new(policy));
    (router(state), db)
}

/// Notifications Google Play : jeton OIDC (`oidc`) et secret d'adresse (`push_token`) choisis (spec 032 S-21).
pub async fn setup_play_push(
    oidc: Option<Arc<shreddish_api::google_oidc::PushOidc>>,
    push_token: Option<&str>,
) -> (Router, DatabaseConnection) {
    let (mut state, db) =
        state_with_limits(None, Arc::new(DevVerifier), None, relaxed_limits(), true).await;
    state.play_push_oidc = oidc;
    state.play_push_token = push_token.map(str::to_owned);
    (router(state), db)
}

/// App Attest exigé (spec 038).
pub async fn setup_attest(
    attest: shreddish_api::attest::AppAttest,
) -> (Router, DatabaseConnection) {
    let (mut state, db) =
        state_with_limits(None, Arc::new(DevVerifier), None, relaxed_limits(), true).await;
    state.attest = Some(Arc::new(attest));
    (router(state), db)
}

async fn state_with_limits(
    ai: Option<AiClient>,
    verifier: Arc<dyn Verifier>,
    admin: Option<shreddish_api::config::AdminConfig>,
    rate_limits: shreddish_api::security::RateLimits,
    trust_proxy: bool,
) -> (AppState, DatabaseConnection) {
    migrate_once();
    let db = Database::connect(database_url()).await.unwrap();
    let state = AppState {
        db: db.clone(),
        limits: LIMITS,
        tickets: TicketPolicy::default(),
        ai,
        ai_guard: Arc::new(shreddish_api::ai_guard::AiGuard::new(ai_policy())),
        verifier,
        play: Arc::new(shreddish_api::google_play::DevPlayVerifier),
        play_push_oidc: None,
        play_push_token: Some(PLAY_PUSH_TOKEN.into()),
        play_package: Some("app.shreddish".into()),
        admin: admin.map(|admin| Arc::new(shreddish_api::admin::Admin::new(admin))),
        rate_limits,
        limiter: Arc::default(),
        trust_proxy,
        site: Arc::new(shreddish_api::config::SiteConfig {
            url: "https://shreddish.test".into(),
            ..Default::default()
        }),
        attest: None,
    };
    (state, db)
}

pub async fn call(
    app: &Router,
    method: Method,
    path: &str,
    token: Option<&str>,
    body: Option<Value>,
) -> (StatusCode, Value) {
    let (status, body, _) = call_full(app, method, path, token, body).await;
    (status, body)
}

pub async fn call_full(
    app: &Router,
    method: Method,
    path: &str,
    token: Option<&str>,
    body: Option<Value>,
) -> (StatusCode, Value, axum::http::HeaderMap) {
    let mut request = Request::builder().method(method).uri(path);
    if let Some(token) = token {
        request = request.header("authorization", format!("Bearer {token}"));
    }
    let request = match body {
        Some(body) => request
            .header("content-type", "application/json")
            .body(Body::from(body.to_string())),
        None => request.body(Body::empty()),
    }
    .unwrap();
    let response = app.clone().oneshot(request).await.unwrap();
    let (status, headers) = (response.status(), response.headers().clone());
    let bytes = response.into_body().collect().await.unwrap().to_bytes();
    (
        status,
        serde_json::from_slice(&bytes).unwrap_or(Value::Null),
        headers,
    )
}

pub async fn register(app: &Router) -> (Uuid, String) {
    let (status, body) = call(app, Method::POST, "/v1/installs", None, None).await;
    assert_eq!(status, StatusCode::CREATED);
    (
        body["install_id"].as_str().unwrap().parse().unwrap(),
        body["token"].as_str().unwrap().to_string(),
    )
}

pub async fn subscribe(app: &Router, token: &str) {
    let proof = json!({ "proof": "dev-subscription:30" });
    let (status, _) = call(
        app,
        Method::POST,
        "/v1/entitlements/verify",
        Some(token),
        Some(proof),
    )
    .await;
    assert_eq!(status, StatusCode::OK);
}

pub async fn exec(db: &DatabaseConnection, sql: &str, id: Uuid) {
    db.execute(Statement::from_sql_and_values(
        DbBackend::Postgres,
        sql,
        [id.into()],
    ))
    .await
    .unwrap();
}
