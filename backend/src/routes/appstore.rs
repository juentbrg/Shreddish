//! Notifications App Store Server V2 (spec 028 FR-2803) : sans jeton, payload signé par Apple.

use axum::extract::State;
use axum::routing::post;
use axum::{Json, Router};
use serde::Deserialize;
use serde_json::{Value, json};

use crate::AppState;
use crate::error::{ApiJson, ApiResult};
use crate::subscriptions;

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct NotificationBody {
    signed_payload: String,
}

pub fn router() -> Router<AppState> {
    // Notification signée : quelques Kio ; 64 Kio au plus.
    Router::new()
        .route("/v1/appstore/notifications", post(notify))
        .layer(axum::extract::DefaultBodyLimit::max(64 * 1024))
}

/// 200 aussi pour un doublon (Apple cesse de renvoyer) ; signature invalide : 400, rien d'enregistré.
async fn notify(
    State(state): State<AppState>,
    ApiJson(body): ApiJson<NotificationBody>,
) -> ApiResult<Json<Value>> {
    let notification = state
        .verifier
        .verify_notification(&body.signed_payload)
        .await?;
    let new = subscriptions::record_notification(&state.db, &notification).await?;
    tracing::info!(r#type = %notification.notification_type, new, "notification App Store");
    Ok(Json(json!({})))
}
