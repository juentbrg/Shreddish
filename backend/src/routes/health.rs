//! État du service, sans jeton (spec 022 FR-2212).

use std::sync::Mutex;
use std::time::{Duration, Instant};

use axum::extract::State;
use axum::http::StatusCode;
use axum::routing::get;
use axum::{Json, Router};
use serde::Serialize;

use crate::AppState;

#[derive(Serialize)]
struct Health {
    status: &'static str,
    database: bool,
}

pub fn router() -> Router<AppState> {
    Router::new().route("/health", get(health))
}

/// Base joignable, retenu 2 secondes : une rafale sur cette adresse sans limite de débit ne sollicite pas la base.
static REACHED: Mutex<Option<Instant>> = Mutex::new(None);

async fn health(State(state): State<AppState>) -> (StatusCode, Json<Health>) {
    let recent = REACHED
        .lock()
        .is_ok_and(|at| at.is_some_and(|at| at.elapsed() < Duration::from_secs(2)));
    let database = recent || state.db.ping().await.is_ok();
    if database && !recent && let Ok(mut at) = REACHED.lock() {
        *at = Some(Instant::now());
    }
    let code = if database {
        StatusCode::OK
    } else {
        StatusCode::SERVICE_UNAVAILABLE
    };
    (
        code,
        Json(Health {
            status: if database { "ok" } else { "degraded" },
            database,
        }),
    )
}
