//! Protections transverses (spec 028 FR-2811) : limites de débit par adresse, adresse du client derrière le
//! proxy, adresses autorisées pour le back-office, en-têtes de sécurité.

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
    /// Enregistrements d'installation (`POST /v1/installs`).
    pub installs: Rate,
    /// Notifications App Store (signature vérifiée : coûteuse).
    pub notifications: Rate,
    /// Reste de l'API.
    pub api: Rate,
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
            // Assez large pour les abonnés derrière le NAT d'un opérateur mobile.
            installs: Rate::per_hour(30),
            notifications: Rate::per_minute(120),
            api: Rate::per_minute(600),
        }
    }
}

impl RateLimits {
    /// Valeurs par défaut, remplacées par `RATE_ADMIN_PER_MINUTE`, `RATE_INSTALLS_PER_HOUR`,
    /// `RATE_NOTIFICATIONS_PER_MINUTE`, `RATE_API_PER_MINUTE`, `RATE_LOGIN_GLOBAL_PER_15MIN`.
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
            api: Rate::per_minute(read("RATE_API_PER_MINUTE", defaults.api.max)?),
            login_global: Rate {
                max: read("RATE_LOGIN_GLOBAL_PER_15MIN", defaults.login_global.max)?,
                window: Duration::from_secs(15 * 60),
            },
            ..defaults
        })
    }
}

/// Fenêtres fixes en mémoire, par clé (`règle:adresse`). Nettoyées au-delà de 10 000 clés.
#[derive(Default)]
pub struct RateLimiter {
    windows: Mutex<HashMap<String, (Instant, u32)>>,
}

impl RateLimiter {
    /// Compte la requête ; faux si la limite est atteinte. Renvoie aussi le délai avant la fenêtre suivante.
    pub fn check(&self, key: &str, rate: Rate) -> Result<(), Duration> {
        let now = Instant::now();
        let mut windows = self
            .windows
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner());
        if windows.len() > 10_000 {
            windows.retain(|_, (start, _)| now.duration_since(*start) < Duration::from_secs(3600));
        }
        let entry = windows.entry(key.to_owned()).or_insert((now, 0));
        if now.duration_since(entry.0) >= rate.window {
            *entry = (now, 0);
        }
        if entry.1 >= rate.max {
            return Err(rate.window.saturating_sub(now.duration_since(entry.0)));
        }
        entry.1 += 1;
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

fn too_many(retry: Duration) -> Response {
    let mut response = AppError::RateLimited.into_response();
    if let Ok(value) = HeaderValue::from_str(&retry.as_secs().max(1).to_string()) {
        response.headers_mut().insert("retry-after", value);
    }
    response
}

/// Limites de débit de toute l'API (FR-2811), par adresse et par famille de routes.
pub async fn rate_limit(
    State(state): State<AppState>,
    connect: Option<Extension<ConnectInfo<SocketAddr>>>,
    request: Request,
    next: Next,
) -> Response {
    let path = request.uri().path();
    let limits = &state.rate_limits;
    let (rule, rate) = if path.starts_with("/admin") {
        ("admin", limits.admin)
    } else if path == "/v1/installs" {
        ("installs", limits.installs)
    } else if path == "/v1/appstore/notifications" {
        ("notifications", limits.notifications)
    } else if path == "/health" {
        return next.run(request).await;
    } else {
        ("api", limits.api)
    };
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
