//! Erreurs de l'API : corps JSON uniforme `{"error": {"code", "message"}}` (spec 022 FR-2211).

use axum::Json;
use axum::extract::rejection::JsonRejection;
use axum::http::StatusCode;
use axum::response::{IntoResponse, Response};
use chrono::{DateTime, Utc};
use sea_orm::DbErr;
use serde_json::{Value, json};

use crate::quota::Kind;

#[derive(Debug, thiserror::Error)]
pub enum AppError {
    #[error("Jeton absent ou invalide.")]
    Unauthenticated,
    #[error("{0}")]
    InvalidRequest(String),
    #[error("Abonnement requis.")]
    SubscriptionRequired,
    #[error("Quota du jour atteint.")]
    QuotaExceeded {
        kind: Kind,
        limit: i32,
        used: i32,
        resets_at: DateTime<Utc>,
    },
    /// Plafond de l'IA atteint (coût du jour, installation signalée, spec 032 S-14) : même code que le quota pour
    /// les apps, `details.scope` dit lequel (`cost`, `flagged`).
    #[error("Limite du jour atteinte.")]
    AiCapReached {
        scope: &'static str,
        resets_at: DateTime<Utc>,
    },
    /// Clé App Attest absente ou signature refusée (spec 038) : l'app atteste une clé neuve et recommence une fois.
    #[error("Vérification de l'app requise.")]
    AttestationRequired,
    #[error("Ressource introuvable.")]
    NotFound,
    #[error("Trop de requêtes. Réessaie plus tard.")]
    RateLimited,
    /// Code inconnu, déjà utilisé, révoqué ou périmé : jamais lequel (spec 031 FR-3103).
    #[error("Code d'invitation invalide ou déjà utilisé.")]
    InviteInvalid,
    #[error("Ticket d'appels inconnu.")]
    TicketInvalid,
    #[error("Ticket d'appels expiré.")]
    TicketExpired,
    #[error("Ticket d'appels épuisé.")]
    TicketExhausted,
    #[error("Service IA indisponible.")]
    AiUnavailable,
    #[error("Le service IA a renvoyé une erreur.")]
    UpstreamError,
    #[error("Le service IA n'a pas répondu à temps.")]
    UpstreamTimeout,
    /// Boutique (Google Play) injoignable ou en erreur ; détail journalisé, jamais renvoyé au client.
    #[error("Boutique injoignable. Réessaie plus tard.")]
    StoreUnavailable(String),
    /// Détail journalisé, jamais renvoyé au client.
    #[error("Erreur interne.")]
    Internal(String),
}

impl AppError {
    pub fn code(&self) -> &'static str {
        match self {
            Self::Unauthenticated => "unauthenticated",
            Self::InvalidRequest(_) => "invalid_request",
            Self::SubscriptionRequired => "subscription_required",
            Self::QuotaExceeded { .. } | Self::AiCapReached { .. } => "quota_exceeded",
            Self::AttestationRequired => "attestation_required",
            Self::NotFound => "not_found",
            Self::RateLimited => "rate_limited",
            Self::InviteInvalid => "invite_invalid",
            Self::TicketInvalid => "ticket_invalid",
            Self::TicketExpired => "ticket_expired",
            Self::TicketExhausted => "ticket_exhausted",
            Self::AiUnavailable => "ai_unavailable",
            Self::UpstreamError => "upstream_error",
            Self::UpstreamTimeout => "upstream_timeout",
            Self::StoreUnavailable(_) => "store_unavailable",
            Self::Internal(_) => "internal",
        }
    }

    fn status(&self) -> StatusCode {
        match self {
            Self::Unauthenticated => StatusCode::UNAUTHORIZED,
            Self::InvalidRequest(_) => StatusCode::BAD_REQUEST,
            Self::SubscriptionRequired => StatusCode::PAYMENT_REQUIRED,
            Self::QuotaExceeded { .. } | Self::AiCapReached { .. } => StatusCode::TOO_MANY_REQUESTS,
            Self::AttestationRequired => StatusCode::FORBIDDEN,
            Self::NotFound => StatusCode::NOT_FOUND,
            Self::RateLimited => StatusCode::TOO_MANY_REQUESTS,
            Self::InviteInvalid => StatusCode::BAD_REQUEST,
            Self::TicketInvalid => StatusCode::FORBIDDEN,
            Self::TicketExpired => StatusCode::GONE,
            Self::TicketExhausted => StatusCode::TOO_MANY_REQUESTS,
            Self::AiUnavailable => StatusCode::SERVICE_UNAVAILABLE,
            Self::UpstreamError => StatusCode::BAD_GATEWAY,
            Self::UpstreamTimeout => StatusCode::GATEWAY_TIMEOUT,
            Self::StoreUnavailable(_) => StatusCode::SERVICE_UNAVAILABLE,
            Self::Internal(_) => StatusCode::INTERNAL_SERVER_ERROR,
        }
    }
}

impl IntoResponse for AppError {
    fn into_response(self) -> Response {
        if let Self::Internal(detail) = &self {
            tracing::error!(%detail, "erreur interne");
        }
        if let Self::StoreUnavailable(detail) = &self {
            tracing::warn!(%detail, "boutique injoignable");
        }
        let mut error = json!({ "code": self.code(), "message": self.to_string() });
        if let Self::QuotaExceeded {
            kind,
            limit,
            used,
            resets_at,
        } = &self
        {
            error["details"] =
                json!({ "kind": kind, "limit": limit, "used": used, "resets_at": resets_at });
        }
        if let Self::AiCapReached { scope, resets_at } = &self {
            error["details"] = json!({ "scope": scope, "resets_at": resets_at });
        }
        (self.status(), Json(json!({ "error": error }))).into_response()
    }
}

impl From<DbErr> for AppError {
    fn from(error: DbErr) -> Self {
        Self::Internal(error.to_string())
    }
}

impl From<JsonRejection> for AppError {
    fn from(rejection: JsonRejection) -> Self {
        Self::InvalidRequest(rejection.body_text())
    }
}

/// Corps JSON dont le rejet passe par [`AppError`].
#[derive(axum::extract::FromRequest)]
#[from_request(via(axum::Json), rejection(AppError))]
pub struct ApiJson<T>(pub T);

pub type ApiResult<T = Value> = Result<T, AppError>;
