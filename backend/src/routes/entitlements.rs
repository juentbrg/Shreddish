//! Preuve d'achat : l'installation devient abonnée (spec 022 FR-2210, spec 028 FR-2802, spec 030 Google Play).

use axum::extract::State;
use axum::routing::post;
use axum::{Json, Router};
use chrono::{DateTime, Utc};
use serde::{Deserialize, Serialize};

use crate::AppState;
use crate::auth::AuthInstall;
use crate::entitlement::Entitlement;
use crate::error::{ApiJson, ApiResult, AppError};
use crate::subscriptions;

/// App Store : `{"proof": "<jws>"}`. Google Play (spec 030) : `{"store": "google_play", "purchase_token": "…"}`.
#[derive(Deserialize)]
struct VerifyRequest {
    /// Transaction signée par Apple (`Transaction.jwsRepresentation`), ou preuve de dev.
    #[serde(default)]
    proof: Option<String>,
    #[serde(default)]
    store: Option<String>,
    /// Jeton d'achat Google Play (`Purchase.getPurchaseToken()`).
    #[serde(default)]
    purchase_token: Option<String>,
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
    let expires_at = match (
        request.store.as_deref(),
        request.proof,
        request.purchase_token,
    ) {
        (None | Some("app_store"), Some(proof), _) => {
            let transaction = state.verifier.verify(&proof, Utc::now()).await?;
            subscriptions::apply_proof(&state.db, install.id, &transaction, None).await?
        }
        (Some("google_play"), _, Some(token)) if !token.is_empty() && token.len() <= 4096 => {
            let play = state.play.subscription(&token, Utc::now()).await?;
            let expires_at = subscriptions::apply_proof(
                &state.db,
                install.id,
                &play.transaction,
                Some(&play.renewal),
            )
            .await?;
            if play.needs_acknowledgement {
                // Sans accusé sous 3 jours, Google rembourse : renvoyé par la notification suivante sinon.
                if let Err(error) = state
                    .play
                    .acknowledge(&play.transaction.product_id, &token)
                    .await
                {
                    tracing::warn!(%error, "accusé Google Play reporté");
                }
            }
            expires_at
        }
        _ => return Err(AppError::InvalidRequest("Preuve d'achat absente.".into())),
    };
    Ok(Json(Verified {
        entitlement: if expires_at.is_some() {
            Entitlement::Subscribed
        } else {
            Entitlement::None
        },
        expires_at,
    }))
}
