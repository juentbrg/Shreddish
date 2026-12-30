//! API Shreddish : installations anonymes, quota IA, droits d'accès (spec 022), proxy OpenAI (spec 023).

pub mod admin;
pub mod ai_guard;
pub mod attest;
pub mod auth;
pub mod config;
pub mod entities;
pub mod entitlement;
pub mod error;
pub mod google_oidc;
pub mod google_play;
pub mod invites;
pub mod migration;
pub mod prompts;
pub mod quota;
pub mod retention;
mod routes;
pub mod security;
pub mod site;
pub mod subscriptions;
pub mod ticket;
pub mod totp;

use std::sync::Arc;

use axum::Router;
use axum::extract::Request;
use axum::http::HeaderName;
use sea_orm::DatabaseConnection;
use tower_http::request_id::{MakeRequestUuid, PropagateRequestIdLayer, SetRequestIdLayer};
use tower_http::trace::{DefaultOnResponse, TraceLayer};
use tracing::Level;

use crate::config::{Limits, OpenAiConfig, TicketPolicy};
use crate::entitlement::Verifier;
use crate::error::AppError;

#[derive(Clone)]
pub struct AppState {
    pub db: DatabaseConnection,
    pub limits: Limits,
    pub tickets: TicketPolicy,
    /// Absent : service IA coupé (spec 023 FR-2308).
    pub ai: Option<AiClient>,
    /// Garde-fous de l'IA : plafonds de coût, signalements (spec 032 S-14).
    pub ai_guard: Arc<ai_guard::AiGuard>,
    pub verifier: Arc<dyn Verifier>,
    /// Abonnements Google Play (spec 030).
    pub play: Arc<dyn google_play::PlayVerifier>,
    /// Jeton OIDC signé par Google attendu sur les notifications Google Play (spec 032 S-21).
    pub play_push_oidc: Option<Arc<google_oidc::PushOidc>>,
    /// Secret de l'adresse des notifications Google Play (`?token=`), repli. Sans OIDC ni secret : route refusée.
    pub play_push_token: Option<String>,
    /// Nom du paquet Android attendu dans les notifications ; absent : non vérifié (dev).
    pub play_package: Option<String>,
    /// Back-office (spec 028) ; absent : `/admin` non monté.
    pub admin: Option<Arc<admin::Admin>>,
    /// Limites de débit par adresse (spec 028 FR-2811).
    pub rate_limits: security::RateLimits,
    pub limiter: Arc<security::RateLimiter>,
    pub site: Arc<config::SiteConfig>,
    /// App Attest (spec 038) ; absent : contrôle coupé.
    pub attest: Option<Arc<attest::AppAttest>>,
    /// Adresse du client lue dans `X-Real-IP` (proxy du VPS).
    pub trust_proxy: bool,
}

/// Client OpenAI côté serveur.
#[derive(Clone)]
pub struct AiClient {
    pub config: OpenAiConfig,
    pub http: reqwest::Client,
    /// Places d'appel vers OpenAI (`max_concurrent`).
    pub gate: Arc<tokio::sync::Semaphore>,
}

impl AiClient {
    pub fn new(config: OpenAiConfig) -> Result<Self, reqwest::Error> {
        let http = reqwest::Client::builder()
            .connect_timeout(std::time::Duration::from_secs(10))
            .read_timeout(config.timeout)
            .build()?;
        let gate = Arc::new(tokio::sync::Semaphore::new(config.max_concurrent));
        Ok(Self { config, http, gate })
    }
}

const REQUEST_ID: HeaderName = HeaderName::from_static("x-request-id");

/// Routes et couches. Traces : méthode, chemin sans requête, statut, durée, identifiant ; jamais les en-têtes
/// (jeton) ni les corps (FR-2213).
pub fn router(state: AppState) -> Router {
    let admin = state.admin.is_some();
    let admin_routes = if admin {
        admin::router().layer(axum::middleware::from_fn_with_state(
            state.clone(),
            security::admin_guard,
        ))
    } else {
        Router::new()
    };
    Router::new()
        .merge(admin_routes)
        .merge(routes::health::router())
        .merge(routes::installs::router())
        .merge(routes::attest::router())
        .merge(routes::quota::router())
        .merge(routes::entitlements::router())
        .merge(routes::invites::router())
        .merge(routes::ai::router())
        .merge(routes::reports::router())
        .merge(routes::appstore::router())
        .merge(routes::googleplay::router())
        .merge(site::router(state.clone()))
        .fallback(|| async { AppError::NotFound })
        .layer(axum::middleware::from_fn_with_state(state.clone(), security::rate_limit))
        .with_state(state)
        .layer(PropagateRequestIdLayer::new(REQUEST_ID))
        .layer(
            TraceLayer::new_for_http()
                .make_span_with(|request: &Request| {
                    let id = request.headers().get(REQUEST_ID).and_then(|v| v.to_str().ok()).unwrap_or("-");
                    tracing::info_span!("request", method = %request.method(), path = %request.uri().path(), id)
                })
                .on_response(DefaultOnResponse::new().level(Level::INFO)),
        )
        .layer(SetRequestIdLayer::new(REQUEST_ID, MakeRequestUuid))
}
