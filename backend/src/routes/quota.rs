//! Lecture et consommation du quota IA (spec 022 FR-2206, FR-2207).

use axum::extract::State;
use axum::http::HeaderMap;
use axum::routing::{get, post};
use axum::{Json, Router};
use chrono::Utc;
use serde::{Deserialize, Serialize};

use crate::AppState;
use crate::ai_guard::AiGuard;
use crate::auth::AuthInstall;
use crate::error::{ApiJson, ApiResult};
use crate::quota::{self, Kind, Snapshot, Usage};
use crate::ticket::Ticket;

#[derive(Deserialize)]
struct ConsumeRequest {
    kind: Kind,
}

#[derive(Serialize)]
struct Consumed {
    kind: Kind,
    #[serde(flatten)]
    usage: Usage,
    ticket: Ticket,
}

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/v1/quota", get(read))
        .route("/v1/quota/consume", post(consume))
}

async fn read(
    State(state): State<AppState>,
    AuthInstall(install): AuthInstall,
) -> ApiResult<Json<Snapshot>> {
    Ok(Json(
        quota::snapshot(&state.db, &install, &state.limits, Utc::now()).await?,
    ))
}

async fn consume(
    State(state): State<AppState>,
    AuthInstall(install): AuthInstall,
    headers: HeaderMap,
    ApiJson(request): ApiJson<ConsumeRequest>,
) -> ApiResult<Json<Consumed>> {
    super::attest::check(&state, &install, request.kind.as_str(), &headers).await?;
    // Installation signalée ou plafond de coût atteint : aucune action comptée (spec 032 S-14).
    let now = Utc::now();
    AiGuard::check_flag(&install, now)?;
    state
        .ai_guard
        .check_budget(&state.db, install.id, now)
        .await?;
    let (usage, ticket) = quota::consume(
        &state.db,
        install.id,
        request.kind,
        &state.limits,
        &state.ai_guard.policy.subscription,
        &state.tickets,
        now,
    )
    .await?;
    Ok(Json(Consumed {
        kind: request.kind,
        usage,
        ticket,
    }))
}
