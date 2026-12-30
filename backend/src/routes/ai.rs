//! Proxy OpenAI : appel de génération avec la clé du serveur, dans un ticket d'appels (spec 023).

use axum::Router;
use axum::body::{Body, Bytes};
use axum::extract::{DefaultBodyLimit, State};
use std::time::Duration;

use axum::http::header::{CACHE_CONTROL, CONTENT_TYPE};
use axum::http::{HeaderMap, StatusCode};
use axum::response::{IntoResponse, Response};
use axum::routing::post;
use chrono::Utc;
use futures::StreamExt;
use serde::Deserialize;
use serde_json::{Value, json};
use tokio::sync::OwnedSemaphorePermit;
use tokio::time::Instant;
use uuid::Uuid;

use crate::ai_guard::{AiGuard, StreamUsage, Tokens};
use crate::auth::AuthInstall;
use crate::config::OpenAiConfig;
use crate::error::{ApiJson, AppError};
use crate::{AiClient, AppState, prompts, security, ticket};
use sea_orm::DatabaseConnection;

/// Corps admis (FR-2305) : tout autre champ (modèle, conservation, consignes et schéma de l'app…) est ignoré.
#[derive(Deserialize)]
struct ProxyRequest {
    input: String,
    text: TextFormat,
    #[serde(default)]
    stream: bool,
}

#[derive(Deserialize)]
struct TextFormat {
    format: Format,
}

#[derive(Deserialize)]
struct Format {
    #[serde(rename = "type")]
    kind: String,
    name: String,
}

const TICKET_HEADER: &str = "x-shreddish-ticket";

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/v1/ai/responses", post(responses))
        .layer(DefaultBodyLimit::max(256 * 1024))
}

async fn responses(
    State(state): State<AppState>,
    AuthInstall(install): AuthInstall,
    headers: HeaderMap,
    ApiJson(request): ApiJson<ProxyRequest>,
) -> Result<Response, AppError> {
    let ai = state.ai.as_ref().ok_or(AppError::AiUnavailable)?;
    let now = Utc::now();
    AiGuard::check_flag(&install, now)?;
    // Débit propre au proxy IA, par installation (spec 032 S-14) : jamais atteint par l'app, vite par une boucle.
    let rates = &state.rate_limits;
    for (window, rate) in [("m", rates.ai_minute), ("h", rates.ai_hour)] {
        if let Err(retry) = state
            .limiter
            .check(&format!("ai-{window}:{}", install.id), rate)
        {
            tracing::warn!(rule = "ai", "limite de débit atteinte");
            state
                .ai_guard
                .refused(&state.db, install.id, "débit")
                .await?;
            return Ok(security::too_many(retry));
        }
    }
    let ticket_id = headers
        .get(TICKET_HEADER)
        .and_then(|value| value.to_str().ok())
        .and_then(|value| value.parse::<Uuid>().ok())
        .ok_or_else(|| {
            AppError::InvalidRequest("En-tête X-Shreddish-Ticket absent ou invalide.".into())
        })?;
    if request.text.format.kind != "json_schema" {
        return Err(AppError::InvalidRequest(
            "Format de sortie json_schema exigé.".into(),
        ));
    }
    // Compté avant tout appel : un seul abonné n'occupe jamais toutes les places d'OpenAI.
    let Some(active) = state.ai_guard.enter(install.id) else {
        tracing::warn!(rule = "ai-active", "trop d'appels simultanés");
        return Ok(security::too_many(Duration::from_secs(5)));
    };
    let schema = request.text.format.name.as_str();
    let kind = ticket::kind_of(&state.db, ticket_id, install.id).await?;
    let instructions = prompts::instructions(schema)
        .filter(|_| ticket::allows(kind, schema))
        .ok_or_else(|| AppError::InvalidRequest("Schéma non admis pour ce ticket.".into()))?;
    let answer_schema = prompts::schema(schema)
        .ok_or_else(|| AppError::InvalidRequest("Schéma non admis pour ce ticket.".into()))?;
    prompts::check_input(schema, &request.input)?;
    match state
        .ai_guard
        .check_budget(&state.db, install.id, now)
        .await
    {
        Err(error @ AppError::AiCapReached { .. }) => {
            state
                .ai_guard
                .refused(&state.db, install.id, "coût")
                .await?;
            return Err(error);
        }
        checked => checked?,
    }
    ticket::take_call(&state.db, ticket_id, install.id, Utc::now()).await?;
    // Tokens comptés dès l'appel pris : client parti pendant la génération (requête abandonnée), flux coupé,
    // réponse sans `usage` : estimation par excès, réponse entière facturée par OpenAI malgré tout.
    let mut tap = SpendTap {
        db: state.db.clone(),
        install_id: install.id,
        input_bytes: instructions.len()
            + request.input.len()
            + answer_schema.to_string().len(),
        max_output: ai.config.max_output_tokens.max(0) as usize * 3,
        usage: StreamUsage::default(),
        armed: true,
    };

    let body = upstream_body(&ai.config, instructions, answer_schema, &request);
    let failed = |error: AppError| async {
        // Appel en échec : rendu au ticket (US3). Échec de la restitution : journalisé seulement.
        if let Err(give_back) = ticket::give_back(&state.db, ticket_id).await {
            tracing::error!(?give_back, "restitution d'appel impossible");
        }
        Err(error)
    };
    let (response, permit) = match send_upstream(ai, &body, request.stream).await {
        Ok(sent) => sent,
        Err(error) => {
            tap.armed = false;
            return failed(error).await;
        }
    };
    if !response.status().is_success() {
        // Jamais l'erreur OpenAI brute : l'app lirait 401 comme « clé invalide » (FR-2308).
        tracing::warn!(status = %response.status(), "OpenAI en erreur");
        tap.armed = false;
        return failed(AppError::UpstreamError).await;
    }
    if request.stream {
        // Flux transmis au fil de l'eau ; client parti : flux abandonné, connexion OpenAI fermée (FR-2307).
        // Place d'OpenAI gardée jusqu'à la fin du flux, au plus tard après le délai d'OpenAI : un client qui ne lit plus ne la
        // bloque pas. Tokens lus dans l'événement final, enregistrés à la fin du flux.
        let (done, finished) = tokio::sync::oneshot::channel::<()>();
        let longest = ai.config.timeout;
        tokio::spawn(async move {
            let _held = permit;
            let _ = tokio::time::timeout(longest, finished).await;
        });
        let body = Body::from_stream(response.bytes_stream().map(move |chunk| {
            let _open = (&done, &active);
            if let Ok(bytes) = &chunk {
                tap.usage.feed(bytes);
            }
            chunk
        }));
        return Ok((
            [
                (CONTENT_TYPE, "text/event-stream"),
                (CACHE_CONTROL, "no-cache"),
            ],
            body,
        )
            .into_response());
    }
    let bytes: Bytes = match response.bytes().await {
        Ok(bytes) => bytes,
        Err(error) => return failed(upstream_error(&error)).await,
    };
    drop(permit);
    tap.usage.bytes = bytes.len();
    tap.usage.text = bytes.len();
    tap.usage.tokens = serde_json::from_slice::<Value>(&bytes)
        .ok()
        .and_then(|root| root.get("usage").and_then(Tokens::from_usage));
    tap.armed = false;
    if let Err(error) = AiGuard::record(&state.db, install.id, tap.tokens(), Utc::now()).await {
        tracing::error!(?error, "tokens IA non enregistrés");
    }
    Ok(([(CONTENT_TYPE, "application/json")], bytes).into_response())
}

/// Tokens d'un appel pris, enregistrés quoi qu'il arrive : à la fin du flux, ou quand la requête est abandonnée
/// (client parti). Désarmé si OpenAI n'a pas répondu (appel rendu au ticket).
struct SpendTap {
    db: DatabaseConnection,
    install_id: Uuid,
    input_bytes: usize,
    /// Sortie au plus, en octets : estimation quand rien n'a encore été reçu.
    max_output: usize,
    usage: StreamUsage,
    armed: bool,
}

/// Réflexion du modèle, facturée mais absente du flux : environ 1 000 tokens, par excès.
const REASONING_BYTES: usize = 3_000;

impl SpendTap {
    fn tokens(&self) -> Tokens {
        self.usage.tokens.unwrap_or_else(|| {
            tracing::warn!("usage absent de la réponse OpenAI : tokens estimés");
            // Texte reçu plus une réflexion entière du modèle, jamais plus que la sortie admise.
            let output = if self.usage.bytes == 0 {
                self.max_output
            } else {
                (self.usage.text + REASONING_BYTES).min(self.max_output)
            };
            Tokens::estimate(self.input_bytes, output)
        })
    }
}

impl Drop for SpendTap {
    fn drop(&mut self) {
        if self.armed {
            AiGuard::record_later(self.db.clone(), self.install_id, self.tokens());
        }
    }
}

/// Appel OpenAI en file d'attente (FR-2313) : place parmi les appels simultanés, puis, à chaque refus de débit
/// (429), nouvel essai après le délai indiqué par OpenAI, tant que l'attente cumulée reste sous
/// `rate_limit_wait`. Crédit épuisé (`insufficient_quota`) : refus immédiat.
async fn send_upstream(
    ai: &AiClient,
    body: &Value,
    stream: bool,
) -> Result<(reqwest::Response, OwnedSemaphorePermit), AppError> {
    let url = format!("{}/responses", ai.config.base_url.trim_end_matches('/'));
    let deadline = Instant::now() + ai.config.rate_limit_wait;
    let mut backoff = Duration::from_millis(500);
    loop {
        let Ok(Ok(permit)) =
            tokio::time::timeout_at(deadline, ai.gate.clone().acquire_owned()).await
        else {
            tracing::warn!("file d'attente OpenAI : attente trop longue");
            return Err(AppError::UpstreamError);
        };
        let mut upstream = ai
            .http
            .post(&url)
            .bearer_auth(&ai.config.api_key)
            .json(body);
        if !stream {
            upstream = upstream.timeout(ai.config.timeout);
        }
        let response = upstream
            .send()
            .await
            .map_err(|error| upstream_error(&error))?;
        if response.status() != StatusCode::TOO_MANY_REQUESTS {
            return Ok((response, permit));
        }
        let wait = retry_after(response.headers()).unwrap_or(backoff);
        backoff = (backoff * 2).min(Duration::from_secs(8));
        drop(permit);
        if response
            .text()
            .await
            .unwrap_or_default()
            .contains("insufficient_quota")
        {
            tracing::error!("crédit OpenAI épuisé");
            return Err(AppError::UpstreamError);
        }
        if Instant::now() + wait > deadline {
            tracing::warn!(?wait, "limite de débit OpenAI : attente trop longue");
            return Err(AppError::UpstreamError);
        }
        tracing::warn!(?wait, "limite de débit OpenAI : nouvel essai");
        tokio::time::sleep(wait).await;
    }
}

/// Délai avant nouvel essai : `retry-after-ms`, `retry-after` (secondes), sinon remise à zéro de la limite
/// épuisée (`x-ratelimit-reset-requests` ou `-tokens`, ex. `1s`, `6m0s`, `250ms`).
fn retry_after(headers: &HeaderMap) -> Option<Duration> {
    let text = |name: &str| headers.get(name).and_then(|value| value.to_str().ok());
    let seconds = |value: &str| {
        value
            .trim()
            .parse::<f64>()
            .ok()
            .filter(|s| s.is_finite() && *s >= 0.0)
    };
    if let Some(ms) = text("retry-after-ms").and_then(seconds) {
        return Some(Duration::from_secs_f64(ms / 1000.0));
    }
    if let Some(s) = text("retry-after").and_then(seconds) {
        return Some(Duration::from_secs_f64(s));
    }
    ["requests", "tokens"]
        .iter()
        .filter(|limit| text(&format!("x-ratelimit-remaining-{limit}")) == Some("0"))
        .filter_map(|limit| text(&format!("x-ratelimit-reset-{limit}")).and_then(go_duration))
        .max()
}

/// Durée au format d'OpenAI : `1m30.5s`, `250ms`, `6m0s`.
fn go_duration(text: &str) -> Option<Duration> {
    let (mut total, mut number) = (0.0_f64, String::new());
    let mut chars = text.trim().chars().peekable();
    while let Some(c) = chars.next() {
        if c.is_ascii_digit() || c == '.' {
            number.push(c);
            continue;
        }
        let value: f64 = std::mem::take(&mut number).parse().ok()?;
        total += match c {
            'h' => value * 3600.0,
            'm' if chars.peek() == Some(&'s') => {
                chars.next();
                value / 1000.0
            }
            'm' => value * 60.0,
            's' => value,
            _ => return None,
        };
    }
    (number.is_empty() && total.is_finite()).then(|| Duration::from_secs_f64(total))
}

/// Requête OpenAI construite par le serveur (FR-2305, FR-2306), consignes du serveur (FR-2311).
fn upstream_body(
    config: &OpenAiConfig,
    instructions: &str,
    schema: &Value,
    request: &ProxyRequest,
) -> Value {
    let mut body = json!({
        "model": config.model,
        "instructions": instructions,
        "input": request.input,
        "store": false,
        "max_output_tokens": config.max_output_tokens,
        "text": { "format": {
            "type": "json_schema",
            "name": request.text.format.name,
            "strict": true,
            "schema": schema,
        } },
    });
    if config.model.starts_with("gpt-5") || config.model.starts_with("gpt-6") {
        body["reasoning"] = json!({ "effort": "low" });
    }
    if request.stream {
        body["stream"] = json!(true);
    }
    body
}

fn upstream_error(error: &reqwest::Error) -> AppError {
    tracing::warn!(timeout = error.is_timeout(), "OpenAI injoignable");
    if error.is_timeout() {
        AppError::UpstreamTimeout
    } else {
        AppError::UpstreamError
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn openai_delays_are_read() {
        assert_eq!(go_duration("250ms"), Some(Duration::from_millis(250)));
        assert_eq!(go_duration("6m0s"), Some(Duration::from_secs(360)));
        assert_eq!(go_duration("1m30.5s"), Some(Duration::from_millis(90_500)));
        assert_eq!(go_duration("abc"), None);
        assert_eq!(go_duration("12"), None);
        let mut headers = HeaderMap::new();
        headers.insert("x-ratelimit-remaining-tokens", "0".parse().unwrap());
        headers.insert("x-ratelimit-reset-tokens", "1.5s".parse().unwrap());
        headers.insert("x-ratelimit-reset-requests", "9s".parse().unwrap());
        assert_eq!(retry_after(&headers), Some(Duration::from_millis(1500)));
        headers.insert("retry-after", "2".parse().unwrap());
        assert_eq!(retry_after(&headers), Some(Duration::from_secs(2)));
        headers.insert("retry-after-ms", "120".parse().unwrap());
        assert_eq!(retry_after(&headers), Some(Duration::from_millis(120)));
    }
}
