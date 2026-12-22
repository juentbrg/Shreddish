//! Repas de l'IA signalé depuis l'app (spec 032) : contenu et motif gardés pour vérification, lus dans `/admin/ai`.

use axum::extract::{DefaultBodyLimit, State};
use axum::http::StatusCode;
use axum::response::{IntoResponse, Response};
use axum::routing::post;
use axum::{Router, http::HeaderMap};
use sea_orm::{ConnectionTrait, Statement};
use serde::Deserialize;
use uuid::Uuid;

use crate::AppState;
use crate::auth::AuthInstall;
use crate::error::{ApiJson, ApiResult, AppError};
use crate::security::too_many;

const MAX_CONTENT: usize = 4000;
const MAX_COMMENT: usize = 500;

#[derive(Deserialize, Clone, Copy)]
#[serde(rename_all = "snake_case")]
enum Reason {
    Dangerous,
    Allergen,
    Offensive,
    Wrong,
    Other,
}

impl Reason {
    fn key(self) -> &'static str {
        match self {
            Self::Dangerous => "dangerous",
            Self::Allergen => "allergen",
            Self::Offensive => "offensive",
            Self::Wrong => "wrong",
            Self::Other => "other",
        }
    }
}

#[derive(Deserialize)]
struct ReportRequest {
    reason: Reason,
    content: String,
    #[serde(default)]
    comment: Option<String>,
}

pub fn router() -> Router<AppState> {
    // 4 000 + 500 caractères, 4 octets au plus chacun, échappements compris.
    Router::new()
        .route("/v1/ai/reports", post(report))
        .layer(DefaultBodyLimit::max(64 * 1024))
}

/// Texte sans octet nul (refusé par Postgres) ni espaces autour.
fn clean(text: &str) -> String {
    text.replace('\0', "").trim().to_owned()
}

async fn report(
    State(state): State<AppState>,
    AuthInstall(install): AuthInstall,
    ApiJson(request): ApiJson<ReportRequest>,
) -> ApiResult<Response> {
    if let Err(retry) = state
        .limiter
        .check(&format!("report:{}", install.id), state.rate_limits.reports)
    {
        return Ok(too_many(retry));
    }
    let content = clean(&request.content);
    let comment = request
        .comment
        .as_deref()
        .map(clean)
        .filter(|comment| !comment.is_empty());
    if content.is_empty() || content.chars().count() > MAX_CONTENT {
        return Err(AppError::InvalidRequest(
            "Contenu absent ou trop long.".into(),
        ));
    }
    if comment
        .as_ref()
        .is_some_and(|c| c.chars().count() > MAX_COMMENT)
    {
        return Err(AppError::InvalidRequest("Commentaire trop long.".into()));
    }
    state
        .db
        .execute(Statement::from_sql_and_values(
            state.db.get_database_backend(),
            "INSERT INTO ai_reports (id, install_id, reason, content, comment) VALUES ($1, $2, $3, $4, $5)",
            [
                Uuid::new_v4().into(),
                install.id.into(),
                request.reason.key().into(),
                content.into(),
                comment.into(),
            ],
        ))
        .await?;
    tracing::warn!(
        reason = request.reason.key(),
        "contenu de l'IA signalé : /admin/ai"
    );
    Ok((StatusCode::CREATED, HeaderMap::new()).into_response())
}
