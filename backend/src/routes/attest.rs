//! App Attest (spec 038) : défi, enregistrement d'une clé attestée, contrôle de la signature d'une action.

use axum::extract::{DefaultBodyLimit, State};
use axum::http::{HeaderMap, StatusCode};
use axum::routing::post;
use axum::{Json, Router};
use base64::Engine;
use base64::engine::general_purpose::STANDARD;
use rustls_pki_types::UnixTime;
use sea_orm::{ConnectionTrait, DatabaseConnection, Statement};
use serde::{Deserialize, Serialize};

use crate::AppState;
use crate::attest::{CHALLENGE_TTL, client_data};
use crate::auth::AuthInstall;
use crate::entities::installs;
use crate::error::{ApiJson, ApiResult, AppError};

/// Signature de l'action, en base64.
const ASSERTION_HEADER: &str = "x-shreddish-assertion";
/// Attestation réelle ≈ 8 Ko en base64.
const MAX_BODY: usize = 32 * 1024;

#[derive(Serialize)]
struct Challenge {
    challenge: String,
}

#[derive(Deserialize)]
struct AttestRequest {
    key_id: String,
    attestation: String,
}

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/v1/attest/challenge", post(challenge))
        .route("/v1/attest", post(attest))
        .layer(DefaultBodyLimit::max(MAX_BODY))
}

fn sql(db: &DatabaseConnection, sql: &str, values: Vec<sea_orm::Value>) -> Statement {
    Statement::from_sql_and_values(db.get_database_backend(), sql, values)
}

/// Défi à usage unique, un seul en cours par installation.
async fn challenge(
    State(state): State<AppState>,
    AuthInstall(install): AuthInstall,
) -> ApiResult<Json<Challenge>> {
    if state.attest.is_none() {
        return Err(AppError::NotFound);
    }
    let challenge = rand::random::<[u8; 32]>();
    let expires = chrono::Utc::now() + CHALLENGE_TTL;
    state
        .db
        .execute(sql(
            &state.db,
            "UPDATE installs SET attest_challenge = $2, attest_challenge_expires_at = $3 WHERE id = $1",
            vec![install.id.into(), challenge.to_vec().into(), expires.into()],
        ))
        .await?;
    Ok(Json(Challenge {
        challenge: STANDARD.encode(challenge),
    }))
}

async fn attest(
    State(state): State<AppState>,
    AuthInstall(install): AuthInstall,
    ApiJson(request): ApiJson<AttestRequest>,
) -> ApiResult<StatusCode> {
    let verifier = state.attest.as_ref().ok_or(AppError::NotFound)?;
    let decode = |text: &str| {
        STANDARD
            .decode(text)
            .map_err(|_| AppError::InvalidRequest("Base64 invalide.".into()))
    };
    let (key_id, object) = (decode(&request.key_id)?, decode(&request.attestation)?);
    // Défi lu et effacé ensemble : une attestation refusée en demande un neuf.
    let row = state
        .db
        .query_one(sql(
            &state.db,
            "UPDATE installs i SET attest_challenge = NULL, attest_challenge_expires_at = NULL
             FROM (SELECT id, attest_challenge AS challenge FROM installs
                   WHERE id = $1 AND attest_challenge_expires_at > now() FOR UPDATE) old
             WHERE i.id = old.id RETURNING old.challenge",
            vec![install.id.into()],
        ))
        .await?
        .ok_or(AppError::AttestationRequired)?;
    let challenge: Vec<u8> = row.try_get("", "challenge")?;
    let public_key = verifier
        .verify_attestation(&object, &key_id, &challenge, UnixTime::now())
        .map_err(|reason| {
            tracing::warn!(%reason, "attestation refusée");
            AppError::AttestationRequired
        })?;
    // Clé déjà liée à une autre installation : refusée (rejeu).
    let updated = state
        .db
        .execute(sql(
            &state.db,
            "UPDATE installs SET attest_key_id = $2, attest_public_key = $3, attest_counter = 0
             WHERE id = $1 AND NOT EXISTS (SELECT 1 FROM installs WHERE attest_key_id = $2)",
            vec![install.id.into(), key_id.into(), public_key.into()],
        ))
        .await?;
    if updated.rows_affected() == 0 {
        tracing::warn!("clé App Attest déjà utilisée");
        return Err(AppError::AttestationRequired);
    }
    Ok(StatusCode::NO_CONTENT)
}

/// Action IA signée par la clé attestée de l'installation. Contrôle coupé sans `APP_ATTEST_APP_ID`. Android : pas
/// d'App Attest ; une installation liée à un abonnement App Store reste contrôlée, quelle que soit la plateforme
/// qu'elle annonce.
pub async fn check(
    state: &AppState,
    install: &installs::Model,
    kind: &str,
    headers: &HeaderMap,
) -> Result<(), AppError> {
    let Some(verifier) = &state.attest else {
        return Ok(());
    };
    let row = state
        .db
        .query_one(sql(
            &state.db,
            "SELECT attest_public_key, attest_counter, platform = 'ios' OR EXISTS (
                 SELECT 1 FROM install_subscriptions l JOIN subscriptions s USING (original_transaction_id)
                 WHERE l.install_id = installs.id AND s.store = 'app_store') AS required
             FROM installs WHERE id = $1",
            vec![install.id.into()],
        ))
        .await?
        .ok_or(AppError::Unauthenticated)?;
    if !row.try_get::<bool>("", "required")? {
        return Ok(());
    }
    let public_key: Option<Vec<u8>> = row.try_get("", "attest_public_key")?;
    let previous: i64 = row.try_get("", "attest_counter")?;
    let assertion = headers
        .get(ASSERTION_HEADER)
        .and_then(|value| STANDARD.decode(value.as_bytes()).ok());
    let (Some(public_key), Some(assertion)) = (public_key, assertion) else {
        return Err(AppError::AttestationRequired);
    };
    let counter = verifier
        .verify_assertion(
            &assertion,
            &client_data(kind, &install.token_hash),
            &public_key,
            u32::try_from(previous).unwrap_or(u32::MAX),
        )
        .map_err(|reason| {
            tracing::warn!(%reason, install = %install.id, "signature d'action refusée");
            AppError::AttestationRequired
        })?;
    // Deux requêtes avec la même signature : une seule passe.
    let updated = state
        .db
        .execute(sql(
            &state.db,
            "UPDATE installs SET attest_counter = $2 WHERE id = $1 AND attest_counter < $2",
            vec![install.id.into(), i64::from(counter).into()],
        ))
        .await?;
    if updated.rows_affected() == 0 {
        return Err(AppError::AttestationRequired);
    }
    Ok(())
}
