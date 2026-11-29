//! Notifications temps réel Google Play (RTDN, spec 030) : Pub/Sub en push vers
//! `/v1/googleplay/notifications?token=<GOOGLE_PLAY_PUSH_TOKEN>`. L'état vient toujours de Google (abonnement
//! relu par son jeton), jamais du message ; doublon (même identifiant de message) ignoré.

use axum::Router;
use axum::extract::{Query, State};
use axum::http::StatusCode;
use axum::routing::post;
use base64::Engine;
use chrono::{DateTime, TimeZone, Utc};
use serde::Deserialize;
use sha2::{Digest, Sha256};

use crate::AppState;
use crate::entitlement::VerifiedNotification;
use crate::error::{ApiJson, ApiResult, AppError};
use crate::google_play::{REVOKED, notification_name};
use crate::subscriptions;

#[derive(Deserialize)]
struct PushQuery {
    token: Option<String>,
}

#[derive(Deserialize)]
struct PushBody {
    message: PushMessage,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct PushMessage {
    data: String,
    message_id: String,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct DeveloperNotification {
    package_name: String,
    event_time_millis: String,
    subscription_notification: Option<SubscriptionNotification>,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct SubscriptionNotification {
    notification_type: i64,
    purchase_token: String,
}

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/v1/googleplay/notifications", post(notify))
        .layer(axum::extract::DefaultBodyLimit::max(64 * 1024))
}

/// Comparaison en temps constant (empreintes) : le secret ne fuit pas par la durée de la réponse.
fn same_secret(given: &str, expected: &str) -> bool {
    Sha256::digest(given.as_bytes()) == Sha256::digest(expected.as_bytes())
}

/// 204 aussi pour un doublon, un test ou une notification hors abonnement (Pub/Sub cesse de renvoyer) ; secret
/// faux : 401 ; Google injoignable : 503 (Pub/Sub renvoie plus tard).
async fn notify(
    State(state): State<AppState>,
    Query(query): Query<PushQuery>,
    ApiJson(body): ApiJson<PushBody>,
) -> ApiResult<StatusCode> {
    let expected = state.play_push_token.as_deref().ok_or(AppError::NotFound)?;
    if !query
        .token
        .as_deref()
        .is_some_and(|token| same_secret(token, expected))
    {
        return Err(AppError::Unauthenticated);
    }
    let invalid = || AppError::InvalidRequest("Notification Google Play invalide.".into());
    let data = base64::engine::general_purpose::STANDARD
        .decode(&body.message.data)
        .map_err(|_| invalid())?;
    let notification: DeveloperNotification =
        serde_json::from_slice(&data).map_err(|_| invalid())?;
    if let Some(package) = &state.play_package
        && &notification.package_name != package
    {
        return Err(invalid());
    }
    let Some(subscription) = notification.subscription_notification else {
        // Test de la console, achat unique : rien à enregistrer.
        return Ok(StatusCode::NO_CONTENT);
    };
    let now = Utc::now();
    let mut play = state
        .play
        .subscription(&subscription.purchase_token, now)
        .await?;
    if subscription.notification_type == REVOKED {
        play.transaction.revoked_at = Some(now);
    }
    let signed_at: DateTime<Utc> = notification
        .event_time_millis
        .parse::<i64>()
        .ok()
        .and_then(|millis| Utc.timestamp_millis_opt(millis).single())
        .unwrap_or(now);
    let event = VerifiedNotification {
        uuid: format!("gp:{}", body.message.message_id),
        notification_type: notification_name(subscription.notification_type).into(),
        subtype: None,
        signed_at,
        transaction: Some(play.transaction.clone()),
        renewal: Some(play.renewal.clone()),
    };
    let new = subscriptions::record_notification(&state.db, &event).await?;
    if new
        && play.needs_acknowledgement
        && let Err(error) = state
            .play
            .acknowledge(&play.transaction.product_id, &subscription.purchase_token)
            .await
    {
        tracing::warn!(%error, "accusé Google Play reporté");
    }
    tracing::info!(r#type = %event.notification_type, new, "notification Google Play");
    Ok(StatusCode::NO_CONTENT)
}
