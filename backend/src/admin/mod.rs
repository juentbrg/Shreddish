//! Back-office de l'auteur (spec 028 FR-2806) : pages rendues par le serveur (askama), interactions htmx.
//! Monté seulement si un mot de passe est configuré ; session par cookie, jeton anti-CSRF sur les écritures,
//! connexion limitée. Jamais d'accès avec un jeton d'installation.

mod charts;
mod pages;
mod stats;
mod views;

use std::collections::HashMap;
use std::net::SocketAddr;
use std::sync::Mutex;
use std::time::{Duration as StdDuration, Instant};

use argon2::{Argon2, PasswordHash, PasswordVerifier};
use askama::Template;
use axum::Extension;
use axum::Router;
use axum::extract::{ConnectInfo, Form, FromRequestParts, State};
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

const COOKIE_NAME: &str = "shreddish_admin";
const SESSION_HOURS: i64 = 12;
const LOGIN_ATTEMPTS: usize = 5;
const LOGIN_WINDOW: StdDuration = StdDuration::from_secs(15 * 60);

/// Configuration et limite de connexion du back-office.
pub struct Admin {
    pub config: AdminConfig,
    attempts: Mutex<HashMap<String, Vec<Instant>>>,
}

impl Admin {
    pub fn new(config: AdminConfig) -> Self {
        Self {
            config,
            attempts: Mutex::new(HashMap::new()),
        }
    }

    /// Vrai si l'adresse a encore droit à un essai ; l'essai est compté.
    fn allow_attempt(&self, client: &str) -> bool {
        let now = Instant::now();
        let mut attempts = self
            .attempts
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner());
        let recent = attempts.entry(client.to_owned()).or_default();
        recent.retain(|at| now.duration_since(*at) < LOGIN_WINDOW);
        if recent.len() >= LOGIN_ATTEMPTS {
            return false;
        }
        recent.push(now);
        true
    }

    fn password_matches(&self, password: &str) -> bool {
        PasswordHash::new(&self.config.password_hash).is_ok_and(|hash| {
            Argon2::default()
                .verify_password(password.as_bytes(), &hash)
                .is_ok()
        })
    }
}

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/admin", get(|| async { redirect("/admin/dashboard") }))
        .route("/admin/login", get(login_page).post(login))
        .route("/admin/logout", post(logout))
        .route("/admin/static/{file}", get(asset))
        .merge(pages::router())
        .merge(stats::router())
}

/// Session admin valide ; sans session : vers la connexion (`HX-Redirect` pour htmx). Écriture : jeton CSRF
/// exigé (`X-CSRF-Token`).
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
        let token = session_cookie(&parts.headers).ok_or_else(|| to_login(&parts.headers))?;
        let row = state
            .db
            .query_one(sql(
                "SELECT csrf FROM admin_sessions WHERE token_hash = $1 AND expires_at > now()",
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
                .and_then(|value| value.to_str().ok());
            if sent != Some(csrf.as_str()) {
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
        .filter(|value| !value.is_empty())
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
    db.execute(sql(
        "INSERT INTO admin_audit (action, target) VALUES ($1, $2)",
        vec![action.into(), target.into()],
    ))
    .await?;
    Ok(())
}

fn client_address(admin: &Admin, headers: &HeaderMap, connect: Option<SocketAddr>) -> String {
    if admin.config.trust_proxy
        && let Some(real) = headers
            .get("x-real-ip")
            .and_then(|value| value.to_str().ok())
    {
        return real.to_owned();
    }
    connect
        .map(|addr| addr.ip().to_string())
        .unwrap_or_else(|| "local".into())
}

async fn login_page(State(state): State<AppState>) -> Response {
    if state.admin.is_none() {
        return AppError::NotFound.into_response();
    }
    render(&views::Login { error: None })
}

#[derive(Deserialize)]
struct LoginForm {
    password: String,
}

async fn login(
    State(state): State<AppState>,
    connect: Option<Extension<ConnectInfo<SocketAddr>>>,
    headers: HeaderMap,
    Form(form): Form<LoginForm>,
) -> Response {
    let Some(admin) = state.admin.as_ref() else {
        return AppError::NotFound.into_response();
    };
    let client = client_address(
        admin,
        &headers,
        connect.map(|Extension(ConnectInfo(addr))| addr),
    );
    if !admin.allow_attempt(&client) {
        let page = views::Login {
            error: Some("Trop d'essais. Réessaie dans 15 minutes.".into()),
        };
        return (StatusCode::TOO_MANY_REQUESTS, render(&page)).into_response();
    }
    if !admin.password_matches(&form.password) {
        let page = views::Login {
            error: Some("Mot de passe incorrect.".into()),
        };
        return (StatusCode::UNAUTHORIZED, render(&page)).into_response();
    }
    let token = new_token();
    let created = state
        .db
        .execute(sql(
            "INSERT INTO admin_sessions (token_hash, csrf, expires_at) VALUES ($1, $2, $3)",
            vec![
                token_hash(&token).into(),
                new_token().into(),
                (Utc::now() + Duration::hours(SESSION_HOURS)).into(),
            ],
        ))
        .await;
    if let Err(error) = created {
        return AppError::from(error).into_response();
    }
    if let Err(error) = audit(&state.db, "connexion", None).await {
        return error.into_response();
    }
    let cookie = format!(
        "{COOKIE_NAME}={token}; Path=/admin; HttpOnly; Secure; SameSite=Strict; Max-Age={}",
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
            "shreddish_admin=; Path=/admin; HttpOnly; Secure; SameSite=Strict; Max-Age=0",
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
