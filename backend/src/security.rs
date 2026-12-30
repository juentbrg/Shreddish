//! Protections transverses (spec 028 FR-2811) : limites de débit, adresse du client derrière le proxy,
//! adresses autorisées pour le back-office, en-têtes de sécurité.
//!
//! Règle d'or : jamais de gêne pour un client légitime. Requêtes de l'app authentifiées : limite par
//! installation (jamais partagée, même derrière le NAT d'un opérateur) ; adresse seulement pour le
//! back-office, les requêtes anonymes et les enregistrements ; adresse inconnue derrière le proxy : aucune
//! limite par adresse plutôt qu'un seau commun à tous.

use std::collections::HashMap;
use std::net::{IpAddr, SocketAddr};
use std::sync::Mutex;
use std::time::{Duration, Instant};

use axum::Extension;
use axum::extract::{ConnectInfo, Request, State};
use axum::http::header::{
    CACHE_CONTROL, CONTENT_SECURITY_POLICY, REFERRER_POLICY, STRICT_TRANSPORT_SECURITY,
    X_CONTENT_TYPE_OPTIONS, X_FRAME_OPTIONS,
};
use axum::http::{HeaderMap, HeaderName, HeaderValue, StatusCode};
use axum::middleware::Next;
use axum::response::{IntoResponse, Response};

use crate::AppState;
use crate::error::AppError;

/// Règle de débit : `max` requêtes par fenêtre `window`.
#[derive(Clone, Copy, Debug)]
pub struct Rate {
    pub max: u32,
    pub window: Duration,
}

impl Rate {
    pub const fn per_minute(max: u32) -> Self {
        Self {
            max,
            window: Duration::from_secs(60),
        }
    }

    pub const fn per_hour(max: u32) -> Self {
        Self {
            max,
            window: Duration::from_secs(3600),
        }
    }
}

/// Limites de débit par adresse (FR-2811). Valeurs de production par défaut ; les tests les relâchent.
#[derive(Clone, Copy, Debug)]
pub struct RateLimits {
    /// Toutes les pages et actions du back-office.
    pub admin: Rate,
    /// Essais de connexion au back-office, par adresse.
    pub login: Rate,
    /// Essais de connexion au back-office, toutes adresses confondues (attaque distribuée).
    pub login_global: Rate,
    /// Enregistrements d'installation (`POST /v1/installs`), par adresse.
    pub installs: Rate,
    /// Notifications App Store (signature vérifiée : coûteuse), hors réseau d'Apple.
    pub notifications: Rate,
    /// Requêtes de l'app authentifiées, par installation.
    pub app: Rate,
    /// Requêtes de l'app, par adresse : sinon des jetons inventés, un par requête, échapperaient à toute limite.
    pub app_address: Rate,
    /// Requêtes anonymes du reste de l'API, par adresse.
    pub api: Rate,
    /// Essais d'activation d'un code d'invitation, par installation (spec 031 FR-3107).
    pub invites: Rate,
    /// Appels du proxy IA par installation, en plus de `app` (spec 032 S-14) : rafale par minute, puis par heure.
    pub ai_minute: Rate,
    pub ai_hour: Rate,
    /// Contenus de l'IA signalés, par installation.
    pub reports: Rate,
}

impl Default for RateLimits {
    fn default() -> Self {
        Self {
            admin: Rate::per_minute(240),
            login: Rate {
                max: 5,
                window: Duration::from_secs(15 * 60),
            },
            login_global: Rate {
                max: 30,
                window: Duration::from_secs(15 * 60),
            },
            // Très large : des milliers d'abonnés partagent parfois une adresse (NAT d'opérateur mobile).
            installs: Rate::per_hour(1000),
            notifications: Rate::per_minute(120),
            // Un humain dans l'app ne dépasse jamais quelques requêtes par minute : 20× de marge.
            app: Rate::per_minute(300),
            // Très large, comme `installs` : adresse partagée d'un opérateur mobile.
            app_address: Rate::per_minute(6000),
            api: Rate::per_minute(600),
            invites: Rate::per_hour(10),
            // Pic normal : semaine générée puis ses 28 à 35 recettes, 4 en parallèle (≈ 30 s, spec 010) : ≈ 50
            // appels par minute. Heure chargée : 2 semaines refaites, leurs recettes, des remplacements ≈ 110.
            ai_minute: Rate::per_minute(120),
            ai_hour: Rate::per_hour(300),
            reports: Rate::per_hour(20),
        }
    }
}

impl RateLimits {
    /// Valeurs par défaut, remplacées par `RATE_ADMIN_PER_MINUTE`, `RATE_INSTALLS_PER_HOUR`,
    /// `RATE_NOTIFICATIONS_PER_MINUTE`, `RATE_APP_PER_MINUTE`, `RATE_API_PER_MINUTE`,
    /// `RATE_LOGIN_GLOBAL_PER_15MIN`, `RATE_AI_PER_MINUTE`, `RATE_AI_PER_HOUR`.
    pub fn from_env() -> Result<Self, String> {
        let read = |name: &str, default: u32| -> Result<u32, String> {
            match std::env::var(name) {
                Err(_) => Ok(default),
                Ok(value) => value
                    .parse::<u32>()
                    .ok()
                    .filter(|v| *v > 0)
                    .ok_or(format!("{name} invalide")),
            }
        };
        let defaults = Self::default();
        Ok(Self {
            admin: Rate::per_minute(read("RATE_ADMIN_PER_MINUTE", defaults.admin.max)?),
            installs: Rate::per_hour(read("RATE_INSTALLS_PER_HOUR", defaults.installs.max)?),
            notifications: Rate::per_minute(read(
                "RATE_NOTIFICATIONS_PER_MINUTE",
                defaults.notifications.max,
            )?),
            app: Rate::per_minute(read("RATE_APP_PER_MINUTE", defaults.app.max)?),
            app_address: Rate::per_minute(read(
                "RATE_APP_ADDRESS_PER_MINUTE",
                defaults.app_address.max,
            )?),
            api: Rate::per_minute(read("RATE_API_PER_MINUTE", defaults.api.max)?),
            login_global: Rate {
                max: read("RATE_LOGIN_GLOBAL_PER_15MIN", defaults.login_global.max)?,
                window: Duration::from_secs(15 * 60),
            },
            ai_minute: Rate::per_minute(read("RATE_AI_PER_MINUTE", defaults.ai_minute.max)?),
            ai_hour: Rate::per_hour(read("RATE_AI_PER_HOUR", defaults.ai_hour.max)?),
            ..defaults
        })
    }
}

/// Fenêtres fixes en mémoire, par clé (`règle:adresse` ou `règle:installation`). Fenêtres échues balayées
/// au plus une fois par minute (coût constant, quel que soit le nombre de clients).
pub struct RateLimiter {
    state: Mutex<LimiterState>,
}

struct LimiterState {
    /// Début, durée et compte de chaque fenêtre.
    windows: HashMap<String, (Instant, Duration, u32)>,
    last_sweep: Instant,
}

impl Default for RateLimiter {
    fn default() -> Self {
        Self {
            state: Mutex::new(LimiterState {
                windows: HashMap::new(),
                last_sweep: Instant::now(),
            }),
        }
    }
}

impl RateLimiter {
    /// Compte la requête ; `Err(délai avant la fenêtre suivante)` si la limite est atteinte.
    pub fn check(&self, key: &str, rate: Rate) -> Result<(), Duration> {
        let now = Instant::now();
        let mut state = self
            .state
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner());
        if now.duration_since(state.last_sweep) >= Duration::from_secs(60) {
            state
                .windows
                .retain(|_, (start, window, _)| now.duration_since(*start) < *window);
            state.last_sweep = now;
        }
        let entry = state
            .windows
            .entry(key.to_owned())
            .or_insert((now, rate.window, 0));
        if now.duration_since(entry.0) >= rate.window {
            *entry = (now, rate.window, 0);
        }
        if entry.2 >= rate.max {
            return Err(rate.window.saturating_sub(now.duration_since(entry.0)));
        }
        entry.2 += 1;
        Ok(())
    }
}

/// Adresse du client : `X-Real-IP` posé par le proxy du VPS si `trust_proxy`, sinon la connexion TCP.
pub fn client_ip(
    trust_proxy: bool,
    headers: &HeaderMap,
    connect: Option<SocketAddr>,
) -> Option<IpAddr> {
    if trust_proxy
        && let Some(ip) = headers
            .get("x-real-ip")
            .and_then(|v| v.to_str().ok())
            .and_then(|v| v.trim().parse().ok())
    {
        return Some(ip);
    }
    connect.map(|addr| addr.ip())
}

/// Réseau autorisé (`203.0.113.4`, `10.0.0.0/8`, `2001:db8::/32`).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Network {
    address: IpAddr,
    prefix: u8,
}

impl Network {
    pub fn parse(text: &str) -> Option<Self> {
        let (address, prefix) = match text.trim().split_once('/') {
            Some((address, prefix)) => {
                (address.parse::<IpAddr>().ok()?, prefix.parse::<u8>().ok()?)
            }
            None => {
                let address = text.trim().parse::<IpAddr>().ok()?;
                (address, if address.is_ipv4() { 32 } else { 128 })
            }
        };
        let max = if address.is_ipv4() { 32 } else { 128 };
        (prefix <= max).then_some(Self { address, prefix })
    }

    pub fn contains(&self, ip: IpAddr) -> bool {
        let (network, candidate, bits) = match (self.address, ip) {
            (IpAddr::V4(n), IpAddr::V4(c)) => {
                (u128::from(u32::from(n)), u128::from(u32::from(c)), 32)
            }
            (IpAddr::V6(n), IpAddr::V6(c)) => (u128::from(n), u128::from(c), 128),
            (IpAddr::V6(n), IpAddr::V4(c)) => match n.to_ipv4_mapped() {
                Some(n) => (u128::from(u32::from(n)), u128::from(u32::from(c)), 32),
                None => return false,
            },
            (IpAddr::V4(n), IpAddr::V6(c)) => match c.to_ipv4_mapped() {
                Some(c) => (u128::from(u32::from(n)), u128::from(u32::from(c)), 32),
                None => return false,
            },
        };
        if self.prefix == 0 {
            return true;
        }
        let shift = bits - u32::from(self.prefix.min(bits as u8));
        (network >> shift) == (candidate >> shift)
    }
}

/// Réseau d'Apple (notifications App Store Server).
const APPLE_NETWORK: Network = Network {
    address: IpAddr::V4(std::net::Ipv4Addr::new(17, 0, 0, 0)),
    prefix: 8,
};

/// Clé de débit d'une adresse : IPv6 regroupée par /64 (un abonné en a souvent des milliers).
pub fn bucket(ip: Option<IpAddr>) -> String {
    match ip {
        None => "local".into(),
        Some(IpAddr::V4(v4)) => v4.to_string(),
        Some(IpAddr::V6(v6)) => match v6.to_ipv4_mapped() {
            Some(v4) => v4.to_string(),
            None => {
                let s = v6.segments();
                format!("{:x}:{:x}:{:x}:{:x}::/64", s[0], s[1], s[2], s[3])
            }
        },
    }
}

pub fn too_many(retry: Duration) -> Response {
    let mut response = AppError::RateLimited.into_response();
    if let Ok(value) = HeaderValue::from_str(&retry.as_secs().max(1).to_string()) {
        response.headers_mut().insert("retry-after", value);
    }
    response
}

/// Clé d'installation pour le débit : empreinte du jeton porteur (jamais le jeton lui-même en mémoire).
fn install_bucket(headers: &HeaderMap) -> Option<String> {
    use sha2::{Digest, Sha256};
    let token = headers
        .get(axum::http::header::AUTHORIZATION)?
        .to_str()
        .ok()?
        .strip_prefix("Bearer ")
        .filter(|token| !token.is_empty())?;
    let digest = Sha256::digest(token.as_bytes());
    Some(digest[..16].iter().map(|b| format!("{b:02x}")).collect())
}

/// Limites de débit de toute l'API (FR-2811), par famille de routes.
pub async fn rate_limit(
    State(state): State<AppState>,
    connect: Option<Extension<ConnectInfo<SocketAddr>>>,
    request: Request,
    next: Next,
) -> Response {
    let path = request.uri().path();
    let limits = &state.rate_limits;
    if path == "/health" {
        return next.run(request).await;
    }
    // App authentifiée : seau propre à l'installation, jamais partagé avec d'autres clients.
    if !path.starts_with("/admin")
        && path != "/v1/installs"
        && path != "/v1/appstore/notifications"
        && let Some(install) = install_bucket(request.headers())
    {
        if let Err(retry) = state.limiter.check(&format!("app:{install}"), limits.app) {
            tracing::warn!(rule = "app", "limite de débit atteinte");
            return too_many(retry);
        }
        let ip = client_ip(
            state.trust_proxy,
            request.headers(),
            connect.map(|Extension(ConnectInfo(addr))| addr),
        );
        if (!state.trust_proxy || request.headers().contains_key("x-real-ip"))
            && let Err(retry) = state
                .limiter
                .check(&format!("app-address:{}", bucket(ip)), limits.app_address)
        {
            tracing::warn!(rule = "app-address", "limite de débit atteinte");
            return too_many(retry);
        }
        if path == "/v1/invites/redeem"
            && let Err(retry) = state
                .limiter
                .check(&format!("invite:{install}"), limits.invites)
        {
            tracing::warn!(rule = "invites", "limite de débit atteinte");
            return too_many(retry);
        }
        return next.run(request).await;
    }
    let (rule, rate) = if path.starts_with("/admin") {
        ("admin", limits.admin)
    } else if path == "/v1/installs" {
        ("installs", limits.installs)
    } else if path == "/v1/appstore/notifications" {
        ("notifications", limits.notifications)
    } else {
        ("api", limits.api)
    };
    // Derrière le proxy sans `X-Real-IP` (proxy mal réglé) : toutes les requêtes viendraient de 127.0.0.1 ;
    // pas de seau commun qui bloquerait tout le monde, on laisse passer (le back-office garde ses propres
    // protections : liste d'adresses, limite globale de connexion, double authentification).
    if state.trust_proxy && !request.headers().contains_key("x-real-ip") && rule != "admin" {
        tracing::warn!("X-Real-IP absent derrière le proxy : limite par adresse ignorée");
        return next.run(request).await;
    }
    let ip = client_ip(
        state.trust_proxy,
        request.headers(),
        connect.map(|Extension(ConnectInfo(addr))| addr),
    );
    // Notifications d'Apple : envoyées depuis son réseau 17.0.0.0/8, jamais freinées.
    if rule == "notifications" && ip.is_some_and(|ip| APPLE_NETWORK.contains(ip)) {
        return next.run(request).await;
    }
    let key = format!("{rule}:{}", bucket(ip));
    if let Err(retry) = state.limiter.check(&key, rate) {
        tracing::warn!(rule, "limite de débit atteinte");
        return too_many(retry);
    }
    next.run(request).await
}

/// Back-office : adresses autorisées (sinon 404, rien ne trahit son existence) et en-têtes de sécurité stricts.
pub async fn admin_guard(
    State(state): State<AppState>,
    connect: Option<Extension<ConnectInfo<SocketAddr>>>,
    request: Request,
    next: Next,
) -> Response {
    if let Some(admin) = state.admin.as_ref()
        && !admin.config.allowed_networks.is_empty()
    {
        let ip = client_ip(
            state.trust_proxy,
            request.headers(),
            connect.map(|Extension(ConnectInfo(addr))| addr),
        );
        if !ip.is_some_and(|ip| {
            admin
                .config
                .allowed_networks
                .iter()
                .any(|network| network.contains(ip))
        }) {
            return AppError::NotFound.into_response();
        }
    }
    let mut response = next.run(request).await;
    let headers = response.headers_mut();
    let set = |headers: &mut HeaderMap, name: HeaderName, value: &'static str| {
        headers.insert(name, HeaderValue::from_static(value));
    };
    // Rien d'extérieur ni d'inline : scripts, styles, polices et images servis par le binaire.
    set(
        headers,
        CONTENT_SECURITY_POLICY,
        "default-src 'none'; script-src 'self'; style-src 'self'; img-src 'self'; font-src 'self'; \
         connect-src 'self'; form-action 'self'; frame-ancestors 'none'; base-uri 'none'",
    );
    set(headers, X_FRAME_OPTIONS, "DENY");
    set(headers, X_CONTENT_TYPE_OPTIONS, "nosniff");
    set(headers, REFERRER_POLICY, "no-referrer");
    set(
        headers,
        STRICT_TRANSPORT_SECURITY,
        "max-age=63072000; includeSubDomains",
    );
    set(
        headers,
        HeaderName::from_static("cross-origin-opener-policy"),
        "same-origin",
    );
    set(
        headers,
        HeaderName::from_static("cross-origin-resource-policy"),
        "same-origin",
    );
    set(
        headers,
        HeaderName::from_static("permissions-policy"),
        "camera=(), microphone=(), geolocation=(), payment=(), usb=(), interest-cohort=()",
    );
    set(
        headers,
        HeaderName::from_static("x-robots-tag"),
        "noindex, nofollow",
    );
    if !headers.contains_key(CACHE_CONTROL) {
        set(headers, CACHE_CONTROL, "no-store");
    }
    response
}

/// Écriture venue d'un autre site : refusée. `Sec-Fetch-Site` (navigateurs récents), sinon `Origin` comparé à
/// `Host`.
pub fn same_origin(headers: &HeaderMap) -> bool {
    if let Some(site) = headers.get("sec-fetch-site").and_then(|v| v.to_str().ok()) {
        return site == "same-origin";
    }
    let Some(origin) = headers.get("origin").and_then(|v| v.to_str().ok()) else {
        // Ni l'un ni l'autre : client non navigateur, sans cookie de session tiers possible.
        return true;
    };
    let host = headers
        .get("host")
        .and_then(|v| v.to_str().ok())
        .unwrap_or_default();
    origin
        .split_once("://")
        .is_some_and(|(_, rest)| rest == host)
}

pub fn forbidden_origin() -> Response {
    (StatusCode::FORBIDDEN, "Requête d'un autre site refusée.").into_response()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn networks_match() {
        let lan = Network::parse("10.0.0.0/8").unwrap();
        assert!(lan.contains("10.4.5.6".parse().unwrap()));
        assert!(!lan.contains("11.0.0.1".parse().unwrap()));
        let host = Network::parse("203.0.113.4").unwrap();
        assert!(host.contains("203.0.113.4".parse().unwrap()));
        assert!(!host.contains("203.0.113.5".parse().unwrap()));
        let v6 = Network::parse("2001:db8::/32").unwrap();
        assert!(v6.contains("2001:db8:1::1".parse().unwrap()));
        assert!(!v6.contains("2001:db9::1".parse().unwrap()));
        assert!(Network::parse("10.0.0.0/33").is_none());
        assert!(Network::parse("pas une adresse").is_none());
    }

    #[test]
    fn limiter_counts_per_window() {
        let limiter = RateLimiter::default();
        let rate = Rate {
            max: 2,
            window: Duration::from_secs(60),
        };
        assert!(limiter.check("a", rate).is_ok());
        assert!(limiter.check("a", rate).is_ok());
        assert!(limiter.check("a", rate).is_err());
        assert!(limiter.check("b", rate).is_ok());
    }

    #[test]
    fn cross_site_writes_are_detected() {
        let mut headers = HeaderMap::new();
        headers.insert("sec-fetch-site", HeaderValue::from_static("cross-site"));
        assert!(!same_origin(&headers));
        let mut headers = HeaderMap::new();
        headers.insert("origin", HeaderValue::from_static("https://evil.example"));
        headers.insert("host", HeaderValue::from_static("api.shreddish.app"));
        assert!(!same_origin(&headers));
        headers.insert(
            "origin",
            HeaderValue::from_static("https://api.shreddish.app"),
        );
        assert!(same_origin(&headers));
    }
}
