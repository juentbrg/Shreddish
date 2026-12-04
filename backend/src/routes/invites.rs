//! Activation d'un code d'invitation par l'app (spec 031 FR-3103).

use axum::extract::State;
use axum::routing::post;
use axum::{Json, Router};
use chrono::{DateTime, Utc};
use serde::{Deserialize, Serialize};

use crate::AppState;
use crate::auth::AuthInstall;
use crate::entitlement::Entitlement;
use crate::error::{ApiJson, ApiResult};
use crate::invites;

#[derive(Deserialize)]
struct RedeemRequest {
    code: String,
}

#[derive(Serialize)]
struct Redeemed {
    entitlement: Entitlement,
    expires_at: DateTime<Utc>,
}

pub fn router() -> Router<AppState> {
    Router::new().route("/v1/invites/redeem", post(redeem))
}

async fn redeem(
    State(state): State<AppState>,
    AuthInstall(install): AuthInstall,
    ApiJson(request): ApiJson<RedeemRequest>,
) -> ApiResult<Json<Redeemed>> {
    let expires_at = invites::redeem(&state.db, install.id, &request.code, Utc::now()).await?;
    Ok(Json(Redeemed {
        entitlement: Entitlement::Subscribed,
        expires_at,
    }))
}
