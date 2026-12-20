//! Notifications temps réel Google Play (RTDN, spec 030) : Pub/Sub en push vers `/v1/googleplay/notifications`,
//! authentifié par un jeton OIDC signé par Google (`Authorization: Bearer`, spec 032 S-21) ; repli, s'il est
//! configuré : `?token=<GOOGLE_PLAY_PUSH_TOKEN>`. L'état vient toujours de Google (abonnement
//! relu par son jeton), jamais du message ; doublon (même identifiant de message) ignoré.

use axum::Router;
use axum::extract::{Query, State};
use axum::http::{HeaderMap, StatusCode, header};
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

/// Jeton OIDC valide, sinon secret d'adresse s'il est configuré. Ni l'un ni l'autre configuré : 404.
async fn authenticate(
    state: &AppState,
    headers: &HeaderMap,
    query: &PushQuery,
) -> Result<(), AppError> {
    if state.play_push_oidc.is_none() && state.play_push_token.is_none() {
        return Err(AppError::NotFound);
    }
    let mut failure = AppError::Unauthenticated;
    if let Some(oidc) = &state.play_push_oidc {
        let bearer = headers
            .get(header::AUTHORIZATION)
            .and_then(|value| value.to_str().ok())
            .and_then(|value| value.strip_prefix("Bearer "));
        if let Some(bearer) = bearer {
            match oidc.verify(bearer.trim()).await {
                Ok(()) => return Ok(()),
                Err(error) => failure = error,
            }
        }
    }
    if let Some(expected) = state.play_push_token.as_deref()
        && query
            .token
            .as_deref()
            .is_some_and(|token| same_secret(token, expected))
    {
        if state.play_push_oidc.is_some() {
            tracing::warn!("notification Google Play acceptée par le secret d'adresse (repli)");
        }
        return Ok(());
    }
    Err(failure)
}

/// 204 aussi pour un doublon, un test ou une notification hors abonnement (Pub/Sub cesse de renvoyer) ; jeton ou
/// secret faux : 401 ; Google injoignable (clés OIDC, abonnement) : 503 (Pub/Sub renvoie plus tard).
async fn notify(
    State(state): State<AppState>,
    headers: HeaderMap,
    Query(query): Query<PushQuery>,
    ApiJson(body): ApiJson<PushBody>,
) -> ApiResult<StatusCode> {
    authenticate(&state, &headers, &query).await?;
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
