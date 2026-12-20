//! Enregistrement d'une installation (spec 022 FR-2201) et suppression à la demande de l'app (spec 032 S-10).

use axum::body::Bytes;
use axum::extract::State;
use axum::http::header::AUTHORIZATION;
use axum::http::{HeaderMap, StatusCode};
use axum::routing::{delete, post};
use axum::{Json, Router};
use chrono::Utc;
use sea_orm::{ActiveModelTrait, ConnectionTrait, Set, Statement, TransactionTrait};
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
    Router::new()
        .route("/v1/installs", post(register))
        .route("/v1/installs/me", delete(erase))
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
        ai_flagged_at: Set(None),
        ai_flagged_until: Set(None),
        ai_flag_reason: Set(None),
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

/// « Supprimer toutes mes données » (spec 032 S-10) : l'installation part avec ses compteurs, tickets, liaison
/// d'abonnement et accès offerts (cascade). Gardés, sans elle : l'abonnement et ses événements (25 mois après
/// sa fin, comptabilité, spec 028 FR-2815) ; un code d'invitation activé, dont l'accès prend fin maintenant
/// (effacé 25 mois après, comme tout code échu). Jeton inconnu (déjà supprimée) : 204, rejouable sans erreur.
/// Installation révoquée : supprimée aussi. Aucune ligne au journal du back-office (il ne garderait que
/// l'identifiant effacé).
async fn erase(State(state): State<AppState>, headers: HeaderMap) -> ApiResult<StatusCode> {
    let token = headers
        .get(AUTHORIZATION)
        .and_then(|value| value.to_str().ok())
        .and_then(|value| value.strip_prefix("Bearer "))
        .filter(|token| !token.is_empty())
        .ok_or(AppError::Unauthenticated)?;
    let sql = |sql: &str, values: Vec<sea_orm::Value>| {
        Statement::from_sql_and_values(state.db.get_database_backend(), sql, values)
    };
    let txn = state.db.begin().await?;
    let Some(row) = txn
        .query_one(sql(
            "SELECT id FROM installs WHERE token_hash = $1 FOR UPDATE",
            vec![token_hash(token).into()],
        ))
        .await?
    else {
        txn.rollback().await?;
        return Ok(StatusCode::NO_CONTENT);
    };
    let id: Uuid = row.try_get("", "id")?;
    txn.execute(sql(
        "UPDATE invites SET access_until = now() WHERE install_id = $1 AND access_until > now()",
        vec![id.into()],
    ))
    .await?;
    txn.execute(sql("DELETE FROM installs WHERE id = $1", vec![id.into()]))
        .await?;
    // Tokens consommés par l'installation ; ceux de l'abonnement et du serveur restent (anonymes, plafonds).
    txn.execute(sql(
        "DELETE FROM ai_spend WHERE scope = 'install' AND key = $1",
        vec![id.to_string().into()],
    ))
    .await?;
    txn.commit().await?;
    tracing::info!("installation supprimée à la demande de l'app");
    Ok(StatusCode::NO_CONTENT)
}
