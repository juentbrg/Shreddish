//! Enregistrement d'une installation (spec 022 FR-2201).

use axum::body::Bytes;
use axum::extract::State;
use axum::http::StatusCode;
use axum::routing::post;
use axum::{Json, Router};
use chrono::Utc;
use sea_orm::{ActiveModelTrait, Set};
use serde::{Deserialize, Serialize};
use uuid::Uuid;

use crate::AppState;
use crate::auth::{new_token, token_hash};
use crate::entities::installs;
use crate::error::{ApiResult, AppError};

#[derive(Serialize)]
struct Registered {
    install_id: Uuid,
    token: String,
}

/// Corps facultatif : `{"platform": "android"}` ; absent (app iOS d'avant la spec 030) : `ios`.
#[derive(Deserialize, Default)]
struct RegisterRequest {
    #[serde(default)]
    platform: Option<String>,
}

pub fn router() -> Router<AppState> {
    Router::new().route("/v1/installs", post(register))
}

async fn register(
    State(state): State<AppState>,
    body: Bytes,
) -> ApiResult<(StatusCode, Json<Registered>)> {
    let request: RegisterRequest = if body.iter().all(u8::is_ascii_whitespace) {
        RegisterRequest::default()
    } else {
        serde_json::from_slice(&body)
            .map_err(|_| AppError::InvalidRequest("Corps JSON invalide.".into()))?
    };
    let platform = match request.platform.as_deref() {
        None | Some("ios") => "ios",
        Some("android") => "android",
        Some(_) => return Err(AppError::InvalidRequest("Plateforme inconnue.".into())),
    };
    let token = new_token();
    let now = Utc::now();
    let install = installs::ActiveModel {
        id: Set(Uuid::new_v4()),
        token_hash: Set(token_hash(&token)),
        entitlement: Set("none".into()),
        subscription_expires_at: Set(None),
        created_at: Set(now),
        revoked_at: Set(None),
        platform: Set(platform.into()),
        last_seen_at: Set(now),
    }
    .insert(&state.db)
    .await?;
    Ok((
        StatusCode::CREATED,
        Json(Registered {
            install_id: install.id,
            token,
        }),
    ))
}
