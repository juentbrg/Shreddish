//! Page « IA » du back-office (spec 032 S-14) : coût estimé du jour par installation, installations signalées
//! pour abus, levée d'un signalement.

use axum::Router;
use axum::extract::{Path, State};
use axum::routing::{get, post};
use chrono::{DateTime, Utc};
use sea_orm::ConnectionTrait;
use uuid::Uuid;

use super::views::{AiPage, AiReportRow, AiTable, FlaggedRow, SpendRow};
use super::{AdminSession, audit, render, sql};
use crate::AppState;
use crate::error::AppError;

type PageResult = Result<axum::response::Response, AppError>;

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/admin/ai", get(page))
        .route("/admin/ai/{id}/clear", post(clear))
        .route("/admin/ai/reports/{id}/done", post(report_done))
}

fn usd(value: f64) -> String {
    format!("{value:.3} $")
}

fn when(value: Option<DateTime<Utc>>) -> String {
    value
        .map(|d| d.format("%d/%m/%Y %H:%M").to_string())
        .unwrap_or_else(|| "–".into())
}

async fn table(state: &AppState, message: Option<String>) -> Result<AiTable, AppError> {
    let policy = &state.ai_guard.policy;
    let now = Utc::now();
    let reports = state
        .db
        .query_all(sql(
            "SELECT id, reason, content, comment, created_at FROM ai_reports
             WHERE handled_at IS NULL ORDER BY created_at DESC LIMIT 100",
            vec![],
        ))
        .await?
        .iter()
        .map(|row| {
            Ok(AiReportRow {
                id: row.try_get::<Uuid>("", "id")?.to_string(),
                at: when(row.try_get("", "created_at")?),
                reason: match row.try_get::<String>("", "reason")?.as_str() {
                    "dangerous" => "Dangereux ou immangeable",
                    "allergen" => "Allergène ou aliment exclu",
                    "offensive" => "Contenu choquant",
                    "wrong" => "Quantités ou recette incohérentes",
                    _ => "Autre raison",
                },
                content: row.try_get("", "content")?,
                comment: row
                    .try_get::<Option<String>>("", "comment")?
                    .unwrap_or_default(),
            })
        })
        .collect::<Result<_, sea_orm::DbErr>>()?;
    let flagged = state
        .db
        .query_all(sql(
            "SELECT id, ai_flagged_at, ai_flagged_until, ai_flag_reason FROM installs
             WHERE ai_flagged_at IS NOT NULL ORDER BY ai_flagged_at DESC LIMIT 200",
            vec![],
        ))
        .await?
        .iter()
        .map(|row| {
            let until: Option<DateTime<Utc>> = row.try_get("", "ai_flagged_until")?;
            Ok(FlaggedRow {
                install: row.try_get::<Uuid>("", "id")?.to_string(),
                at: when(row.try_get("", "ai_flagged_at")?),
                until: when(until),
                active: until.is_some_and(|until| until > now),
                reason: row
                    .try_get::<Option<String>>("", "ai_flag_reason")?
                    .unwrap_or_default(),
            })
        })
        .collect::<Result<_, sea_orm::DbErr>>()?;
    let cost =
        |input: i64, cached: i64, output: i64| policy.cost_micro_usd(input, cached, output) / 1e6;
    let spend = state
        .db
        .query_all(sql(
            "SELECT key, calls, input_tokens, cached_tokens, output_tokens FROM ai_spend
             WHERE scope = 'install' AND day = $1
             ORDER BY (input_tokens - cached_tokens) * $2 + cached_tokens * $3 + output_tokens * $4 DESC
             LIMIT 100",
            vec![
                now.date_naive().into(),
                policy.price_input.into(),
                policy.price_cached_input.into(),
                policy.price_output.into(),
            ],
        ))
        .await?
        .iter()
        .map(|row| {
            let input: i64 = row.try_get("", "input_tokens")?;
            let output: i64 = row.try_get("", "output_tokens")?;
            Ok(SpendRow {
                install: row.try_get("", "key")?,
                calls: row.try_get("", "calls")?,
                input,
                output,
                cost: usd(cost(input, row.try_get("", "cached_tokens")?, output)),
            })
        })
        .collect::<Result<_, sea_orm::DbErr>>()?;
    let total = state
        .db
        .query_one(sql(
            "SELECT calls::bigint AS calls, input_tokens, cached_tokens, output_tokens FROM ai_spend
             WHERE scope = 'global' AND key = '' AND day = $1",
            vec![now.date_naive().into()],
        ))
        .await?;
    let (total_calls, total_cost) = match total {
        Some(row) => (
            row.try_get::<i64>("", "calls")?,
            cost(
                row.try_get("", "input_tokens")?,
                row.try_get("", "cached_tokens")?,
                row.try_get("", "output_tokens")?,
            ),
        ),
        None => (0, 0.0),
    };
    Ok(AiTable {
        reports,
        flagged,
        spend,
        total_calls,
        total_cost: usd(total_cost),
        cap: usd(policy.daily_cost_cap_usd),
        global_cap: usd(policy.global_daily_cost_cap_usd),
        message,
    })
}

async fn page(State(state): State<AppState>, session: AdminSession) -> PageResult {
    Ok(render(&AiPage {
        csrf: session.csrf,
        table: table(&state, None).await?,
    }))
}

/// Signalement levé : IA rendue aussitôt, action journalisée.
async fn clear(
    State(state): State<AppState>,
    _session: AdminSession,
    Path(id): Path<Uuid>,
) -> PageResult {
    let cleared = state
        .db
        .execute(sql(
            "UPDATE installs SET ai_flagged_at = NULL, ai_flagged_until = NULL, ai_flag_reason = NULL
             WHERE id = $1 AND ai_flagged_at IS NOT NULL",
            vec![id.into()],
        ))
        .await?
        .rows_affected()
        > 0;
    let message = if cleared {
        audit(&state.db, "signalement IA levé", Some(id.to_string())).await?;
        "Signalement levé."
    } else {
        "Installation inconnue ou non signalée."
    };
    Ok(render(&table(&state, Some(message.into())).await?))
}

/// Signalement de contenu traité : sorti de la liste, gardé jusqu'à sa purge.
async fn report_done(
    State(state): State<AppState>,
    _session: AdminSession,
    Path(id): Path<Uuid>,
) -> PageResult {
    state
        .db
        .execute(sql(
            "UPDATE ai_reports SET handled_at = now() WHERE id = $1 AND handled_at IS NULL",
            vec![id.into()],
        ))
        .await?;
    Ok(render(&table(&state, Some("Contenu traité.".into())).await?))
}
