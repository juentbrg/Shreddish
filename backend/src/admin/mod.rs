//! Back-office de l'auteur (spec 028 FR-2806) : pages rendues par le serveur (askama), interactions htmx.
//! Monté seulement si un mot de passe est configuré ; session par cookie, jeton anti-CSRF sur les écritures,
//! connexion limitée. Jamais d'accès avec un jeton d'installation.

mod ai;
mod charts;
mod invites;
mod pages;
mod stats;
mod views;

use std::net::SocketAddr;
use std::sync::Mutex;

use argon2::{Argon2, PasswordHash, PasswordVerifier};
use askama::Template;
use axum::Extension;
use axum::Router;
use axum::extract::{ConnectInfo, DefaultBodyLimit, Form, FromRequestParts, State};
use axum::http::header::{CACHE_CONTROL, CONTENT_TYPE, COOKIE, LOCATION, SET_COOKIE};
use axum::http::request::Parts;
use axum::http::{HeaderMap, HeaderValue, Method, StatusCode};
use axum::response::{Html, IntoResponse, Response};
use axum::routing::{get, post};
use chrono::{Duration, Utc};
use sea_orm::{ConnectionTrait, DbBackend, Statement, Value};
use serde::Deserialize;

use crate::AppState;
use crate::auth::{new_token, token_hash};
use crate::config::AdminConfig;
use crate::error::AppError;
use crate::security;

/// Préfixe `__Host-` : cookie lié à l'hôte exact, en HTTPS, sur tout le chemin (aucun sous-domaine ne peut le
/// poser ni le lire).
const COOKIE_NAME: &str = "__Host-shreddish_admin";
const SESSION_HOURS: i64 = 12;
/// Session fermée après 30 minutes sans activité.
const IDLE_MINUTES: i64 = 30;
/// Corps de requête du back-office (formulaires) : 16 Kio au plus.
const BODY_LIMIT: usize = 16 * 1024;

/// Configuration du back-office et dernier code TOTP accepté (un code ne sert qu'une fois).
pub struct Admin {
    pub config: AdminConfig,
    last_totp_step: Mutex<Option<u64>>,
}

impl Admin {
    pub fn new(config: AdminConfig) -> Self {
        Self {
            config,
            last_totp_step: Mutex::new(None),
        }
    }

    /// Argon2 coûte des dizaines de millisecondes de calcul : hors des fils d'exécution asynchrones.
    async fn password_matches(&self, password: &str) -> bool {
        let stored = self.config.password_hash.clone();
        let password = password.to_owned();
        tokio::task::spawn_blocking(move || {
            PasswordHash::new(&stored).is_ok_and(|hash| {
                Argon2::default()
                    .verify_password(password.as_bytes(), &hash)
                    .is_ok()
            })
        })
        .await
        .unwrap_or(false)
    }

    /// Code TOTP valide et jamais servi ; vrai sans secret configuré (développement).
    fn totp_matches(&self, code: &str) -> bool {
        let Some(secret) = self.config.totp_secret.as_deref() else {
            return true;
        };
        let now = Utc::now().timestamp().max(0) as u64;
        let Some(step) = crate::totp::verify(secret, code, now) else {
            return false;
        };
        let mut last = self
            .last_totp_step
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner());
        if last.is_some_and(|used| step <= used) {
            return false;
        }
        *last = Some(step);
        true
    }
}

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/admin", get(|| async { redirect("/admin/dashboard") }))
        .route("/admin/login", get(login_page).post(login))
        .route("/admin/logout", post(logout))
        .route("/admin/static/{file}", get(asset))
        .merge(pages::router())
        .merge(invites::router())
        .merge(ai::router())
        .merge(stats::router())
        .layer(DefaultBodyLimit::max(BODY_LIMIT))
}

/// Session admin valide et active (12 h au plus, 30 min d'inactivité) ; sans session : vers la connexion
/// (`HX-Redirect` pour htmx). Écriture : même origine et jeton CSRF (`X-CSRF-Token`) exigés.
pub struct AdminSession {
    pub csrf: String,
}

impl FromRequestParts<AppState> for AdminSession {
    type Rejection = Response;

    async fn from_request_parts(
        parts: &mut Parts,
        state: &AppState,
    ) -> Result<Self, Self::Rejection> {
        if state.admin.is_none() {
            return Err(AppError::NotFound.into_response());
        }
        if parts.method != Method::GET && !security::same_origin(&parts.headers) {
            return Err(security::forbidden_origin());
        }
        let token = session_cookie(&parts.headers).ok_or_else(|| to_login(&parts.headers))?;
        let row = state
            .db
            .query_one(sql(
                &format!(
                    "UPDATE admin_sessions SET last_seen_at = now()
                     WHERE token_hash = $1 AND expires_at > now()
                       AND last_seen_at > now() - interval '{IDLE_MINUTES} minutes'
                     RETURNING csrf"
                ),
                vec![token_hash(&token).into()],
            ))
            .await
            .map_err(|error| AppError::from(error).into_response())?
            .ok_or_else(|| to_login(&parts.headers))?;
        let csrf: String = row
            .try_get("", "csrf")
            .map_err(|error| AppError::from(error).into_response())?;
        if parts.method != Method::GET {
            let sent = parts
                .headers
                .get("x-csrf-token")
                .and_then(|value| value.to_str().ok())
                .unwrap_or_default();
            // Comparaison à temps constant.
            let equal = sent.len() == csrf.len()
                && sent
                    .bytes()
                    .zip(csrf.bytes())
                    .fold(0u8, |acc, (a, b)| acc | (a ^ b))
                    == 0;
            if !equal {
                return Err((
                    StatusCode::FORBIDDEN,
                    "Jeton anti-CSRF manquant ou invalide.",
                )
                    .into_response());
            }
        }
        Ok(Self { csrf })
    }
}

fn session_cookie(headers: &HeaderMap) -> Option<String> {
    headers
        .get_all(COOKIE)
        .iter()
        .filter_map(|value| value.to_str().ok())
        .flat_map(|value| value.split(';'))
        .filter_map(|pair| pair.trim().split_once('='))
        .find(|(name, _)| *name == COOKIE_NAME)
        .map(|(_, value)| value.to_owned())
        .filter(|value| !value.is_empty() && value.len() < 128)
}

fn to_login(headers: &HeaderMap) -> Response {
    if headers.contains_key("hx-request") {
        ([("hx-redirect", "/admin/login")], StatusCode::UNAUTHORIZED).into_response()
    } else {
        redirect("/admin/login")
    }
}

pub(crate) fn redirect(location: &'static str) -> Response {
    (StatusCode::SEE_OTHER, [(LOCATION, location)]).into_response()
}

pub(crate) fn sql(query: &str, values: Vec<Value>) -> Statement {
    Statement::from_sql_and_values(DbBackend::Postgres, query, values)
}

/// Page HTML rendue ; erreur de template : erreur interne.
pub(crate) fn render(template: &impl Template) -> Response {
    match template.render() {
        Ok(html) => ([(CACHE_CONTROL, "no-store")], Html(html)).into_response(),
        Err(error) => AppError::Internal(error.to_string()).into_response(),
    }
}

/// Journal d'audit (FR-2809).
pub(crate) async fn audit(
    db: &impl ConnectionTrait,
    action: &str,
    target: Option<String>,
) -> Result<(), AppError> {
    audit_from(db, action, target, None).await
}

/// Journal d'audit avec l'adresse du client (connexions).
async fn audit_from(
    db: &impl ConnectionTrait,
    action: &str,
    target: Option<String>,
    client: Option<String>,
) -> Result<(), AppError> {
    db.execute(sql(
        "INSERT INTO admin_audit (action, target, client) VALUES ($1, $2, $3)",
        vec![action.into(), target.into(), client.into()],
    ))
    .await?;
    Ok(())
}

async fn login_page(State(state): State<AppState>) -> Response {
    let Some(admin) = state.admin.as_ref() else {
        return AppError::NotFound.into_response();
    };
    render(&views::Login {
        error: None,
        totp: admin.config.totp_secret.is_some(),
    })
}

#[derive(Deserialize)]
struct LoginForm {
    password: String,
    #[serde(default)]
    code: String,
}

/// Connexion (FR-2811) : même origine, 5 essais par 15 min et par adresse, 30 toutes adresses confondues,
/// mot de passe (argon2) puis code TOTP. Échecs journalisés, sans dire lequel des deux était faux.
async fn login(
    State(state): State<AppState>,
    connect: Option<Extension<ConnectInfo<SocketAddr>>>,
    headers: HeaderMap,
    Form(form): Form<LoginForm>,
) -> Response {
    let Some(admin) = state.admin.as_ref() else {
        return AppError::NotFound.into_response();
    };
    let totp = admin.config.totp_secret.is_some();
    let page = |error: &str| views::Login {
        error: Some(error.into()),
        totp,
    };
    if !security::same_origin(&headers) {
        return security::forbidden_origin();
    }
    let ip = security::client_ip(
        state.trust_proxy,
        &headers,
        connect.map(|Extension(ConnectInfo(addr))| addr),
    );
    let client = ip.map_or_else(|| "local".into(), |ip| ip.to_string());
    // Plafond global (attaque distribuée) : les réseaux autorisés y échappent, l'auteur n'est jamais bloqué
    // par d'autres.
    let trusted = ip.is_some_and(|ip| admin.config.allowed_networks.iter().any(|n| n.contains(ip)));
    let limited = state
        .limiter
        .check(
            &format!("login:{}", security::bucket(ip)),
            state.rate_limits.login,
        )
        .and_then(|()| {
            if trusted {
                Ok(())
            } else {
                state
                    .limiter
                    .check("login-global", state.rate_limits.login_global)
            }
        });
    if limited.is_err() {
        // Journal : une ligne par adresse et par quart d'heure, 20 au plus toutes adresses confondues.
        let quarter = security::Rate {
            max: 1,
            window: std::time::Duration::from_secs(15 * 60),
        };
        let global = security::Rate {
            max: 20,
            window: std::time::Duration::from_secs(15 * 60),
        };
        if state
            .limiter
            .check(&format!("audit-block:{}", security::bucket(ip)), quarter)
            .is_ok()
            && state.limiter.check("audit-block", global).is_ok()
        {
            let _ = audit_from(
                &state.db,
                "connexion bloquée (trop d'essais)",
                None,
                Some(client),
            )
            .await;
        }
        return (
            StatusCode::TOO_MANY_REQUESTS,
            render(&page("Trop d'essais. Réessaie dans 15 minutes.")),
        )
            .into_response();
    }
    if form.password.len() > 1024
        || !admin.password_matches(&form.password).await
        || !admin.totp_matches(&form.code)
    {
        let _ = audit_from(&state.db, "connexion refusée", None, Some(client)).await;
        let message = if totp {
            "Mot de passe ou code incorrect."
        } else {
            "Mot de passe incorrect."
        };
        return (StatusCode::UNAUTHORIZED, render(&page(message))).into_response();
    }
    let token = new_token();
    let created = async {
        state
            .db
            .execute(sql(
                &format!(
                    "DELETE FROM admin_sessions WHERE expires_at < now()
                        OR last_seen_at < now() - interval '{IDLE_MINUTES} minutes'"
                ),
                vec![],
            ))
            .await?;
        // Journal gardé 25 mois.
        state
            .db
            .execute(sql(
                "DELETE FROM admin_audit WHERE at < now() - interval '25 months'",
                vec![],
            ))
            .await?;
        state
            .db
            .execute(sql(
                "INSERT INTO admin_sessions (token_hash, csrf, expires_at) VALUES ($1, $2, $3)",
                vec![
                    token_hash(&token).into(),
                    new_token().into(),
                    (Utc::now() + Duration::hours(SESSION_HOURS)).into(),
                ],
            ))
            .await?;
        audit_from(&state.db, "connexion", None, Some(client)).await
    }
    .await;
    if let Err(error) = created {
        return error.into_response();
    }
    let cookie = format!(
        "{COOKIE_NAME}={token}; Path=/; HttpOnly; Secure; SameSite=Strict; Max-Age={}",
        SESSION_HOURS * 3600
    );
    let mut response = redirect("/admin/dashboard");
    if let Ok(value) = HeaderValue::from_str(&cookie) {
        response.headers_mut().insert(SET_COOKIE, value);
    }
    response
}

async fn logout(
    State(state): State<AppState>,
    _session: AdminSession,
    headers: HeaderMap,
) -> Response {
    if let Some(token) = session_cookie(&headers) {
        let deleted = state
            .db
            .execute(sql(
                "DELETE FROM admin_sessions WHERE token_hash = $1",
                vec![token_hash(&token).into()],
            ))
            .await;
        if let Err(error) = deleted {
            return AppError::from(error).into_response();
        }
    }
    let mut response = ([("hx-redirect", "/admin/login")], StatusCode::OK).into_response();
    response.headers_mut().insert(
        SET_COOKIE,
        HeaderValue::from_static(
            "__Host-shreddish_admin=; Path=/; HttpOnly; Secure; SameSite=Strict; Max-Age=0",
        ),
    );
    response
}

/// Fichiers du back-office, embarqués dans le binaire (aucun CDN) : htmx, CSS, polices de l'app (OFL), icône.
async fn asset(axum::extract::Path(file): axum::extract::Path<String>) -> Response {
    let (content_type, body, max_age): (&str, &'static [u8], u32) = match file.as_str() {
        "htmx.min.js" => (
            "text/javascript; charset=utf-8",
            include_bytes!("../../static/htmx.min.js"),
            86_400,
        ),
        "admin.js" => (
            "text/javascript; charset=utf-8",
            include_bytes!("../../static/admin.js"),
            3_600,
        ),
        "admin.css" => (
            "text/css; charset=utf-8",
            include_bytes!("../../static/admin.css"),
            3_600,
        ),
        "DMSans.ttf" => (
            "font/ttf",
            include_bytes!("../../static/fonts/DMSans.ttf"),
            604_800,
        ),
        "BricolageGrotesque.ttf" => (
            "font/ttf",
            include_bytes!("../../static/fonts/BricolageGrotesque.ttf"),
            604_800,
        ),
        "icon-192.png" => (
            "image/png",
            include_bytes!("../../static/icon-192.png"),
            604_800,
        ),
        "icon-32.png" => (
            "image/png",
            include_bytes!("../../static/icon-32.png"),
            604_800,
        ),
        _ => return AppError::NotFound.into_response(),
    };
    let cache = format!("public, max-age={max_age}");
    let mut response = (StatusCode::OK, body).into_response();
    let headers = response.headers_mut();
    headers.insert(CONTENT_TYPE, HeaderValue::from_static(content_type));
    if let Ok(value) = HeaderValue::from_str(&cache) {
        headers.insert(CACHE_CONTROL, value);
    }
    response
}
