//! Preuve d'achat : l'installation devient abonnée (spec 022 FR-2210, spec 028 FR-2802).

use axum::extract::State;
use axum::routing::post;
use axum::{Json, Router};
use chrono::{DateTime, Utc};
use serde::{Deserialize, Serialize};

use crate::AppState;
use crate::auth::AuthInstall;
use crate::entitlement::Entitlement;
use crate::error::{ApiJson, ApiResult};
use crate::subscriptions;

#[derive(Deserialize)]
struct VerifyRequest {
    /// Transaction signée par Apple (`Transaction.jwsRepresentation`), ou preuve de dev.
    proof: String,
}

#[derive(Serialize)]
struct Verified {
    entitlement: Entitlement,
    expires_at: Option<DateTime<Utc>>,
}

pub fn router() -> Router<AppState> {
    Router::new().route("/v1/entitlements/verify", post(verify))
}

async fn verify(
    State(state): State<AppState>,
    AuthInstall(install): AuthInstall,
    ApiJson(request): ApiJson<VerifyRequest>,
) -> ApiResult<Json<Verified>> {
    let transaction = state.verifier.verify(&request.proof, Utc::now()).await?;
    let expires_at = subscriptions::apply_proof(&state.db, install.id, &transaction).await?;
    Ok(Json(Verified {
        entitlement: if expires_at.is_some() {
            Entitlement::Subscribed
        } else {
            Entitlement::None
        },
        expires_at,
    }))
}
