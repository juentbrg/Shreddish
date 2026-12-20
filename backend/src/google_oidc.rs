//! Jeton OIDC des notifications Google Play (Pub/Sub en push authentifié, spec 032 S-21) : `Authorization:
//! Bearer <jwt>` signé par Google (RS256). Vérifiés : signature (clés publiques de Google, gardées le temps
//! indiqué par `Cache-Control: max-age`), émetteur, audience, expiration, adresse du compte de service et
//! `email_verified`.

use std::collections::HashMap;
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

use async_trait::async_trait;
use jsonwebtoken::{Algorithm, DecodingKey, Validation};
use serde::Deserialize;

use crate::error::AppError;

pub const GOOGLE_CERTS_URL: &str = "https://www.googleapis.com/oauth2/v3/certs";
const ISSUERS: [&str; 2] = ["accounts.google.com", "https://accounts.google.com"];
/// Sans `max-age` : clés gardées une heure.
const DEFAULT_MAX_AGE: Duration = Duration::from_secs(3600);
/// Clé inconnue (rotation) : nouvelle lecture au plus une fois par minute.
const REFRESH_FLOOR: Duration = Duration::from_secs(60);

/// Audience et compte de service attendus (`GOOGLE_PLAY_PUSH_AUDIENCE`, `GOOGLE_PLAY_PUSH_SERVICE_ACCOUNT`).
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct PushOidcConfig {
    pub audience: String,
    pub service_account_email: String,
}

/// Source des clés publiques (JWKS) : Google en service, fichier fixe dans les tests.
#[async_trait]
pub trait KeySource: Send + Sync {
    /// Corps JWKS et durée de validité annoncée.
    async fn fetch(&self) -> Result<(String, Option<Duration>), String>;
}

/// Clés publiques de Google (`GOOGLE_CERTS_URL`).
pub struct GoogleCerts {
    http: reqwest::Client,
    url: String,
}

impl GoogleCerts {
    pub fn new() -> Result<Self, String> {
        Ok(Self {
            http: reqwest::Client::builder()
                .timeout(Duration::from_secs(10))
                .build()
                .map_err(|error| error.to_string())?,
            url: GOOGLE_CERTS_URL.into(),
        })
    }
}

#[async_trait]
impl KeySource for GoogleCerts {
    async fn fetch(&self) -> Result<(String, Option<Duration>), String> {
        let response = self
            .http
            .get(&self.url)
            .send()
            .await
            .map_err(|error| error.to_string())?;
        if !response.status().is_success() {
            return Err(format!("statut {}", response.status()));
        }
        let max_age = response
            .headers()
            .get(reqwest::header::CACHE_CONTROL)
            .and_then(|value| value.to_str().ok())
            .and_then(max_age);
        let body = response.text().await.map_err(|error| error.to_string())?;
        Ok((body, max_age))
    }
}

/// JWKS fixe (tests, ou clés posées à la main).
pub struct StaticKeys(pub String);

#[async_trait]
impl KeySource for StaticKeys {
    async fn fetch(&self) -> Result<(String, Option<Duration>), String> {
        Ok((self.0.clone(), None))
    }
}

/// `max-age=<secondes>` d'un en-tête `Cache-Control`.
pub fn max_age(header: &str) -> Option<Duration> {
    header.split(',').find_map(|part| {
        let (name, value) = part.trim().split_once('=')?;
        name.eq_ignore_ascii_case("max-age")
            .then(|| value.trim().parse().ok().map(Duration::from_secs))
            .flatten()
    })
}

#[derive(Deserialize)]
struct Jwks {
    keys: Vec<Jwk>,
}

#[derive(Deserialize)]
struct Jwk {
    kid: String,
    kty: String,
    n: Option<String>,
    e: Option<String>,
}

fn parse_jwks(body: &str) -> Result<HashMap<String, DecodingKey>, String> {
    let jwks: Jwks = serde_json::from_str(body).map_err(|error| error.to_string())?;
    let keys: HashMap<_, _> = jwks
        .keys
        .into_iter()
        .filter(|key| key.kty == "RSA")
        .filter_map(|key| {
            let decoding =
                DecodingKey::from_rsa_components(key.n.as_deref()?, key.e.as_deref()?).ok()?;
            Some((key.kid, decoding))
        })
        .collect();
    if keys.is_empty() {
        return Err("aucune clé RSA".into());
    }
    Ok(keys)
}

struct Cached {
    keys: HashMap<String, DecodingKey>,
    fetched: Instant,
    until: Instant,
}

#[derive(Deserialize)]
struct Claims {
    email: Option<String>,
    email_verified: Option<bool>,
}

/// Vérificateur des jetons OIDC de Pub/Sub.
pub struct PushOidc {
    config: PushOidcConfig,
    source: Arc<dyn KeySource>,
    cache: Mutex<Option<Cached>>,
}

impl PushOidc {
    pub fn new(config: PushOidcConfig, source: Arc<dyn KeySource>) -> Self {
        Self {
            config,
            source,
            cache: Mutex::new(None),
        }
    }

    /// Clé `kid` : du cache s'il est frais, sinon relue (aussi pour une clé inconnue, au plus une fois par minute).
    async fn key(&self, kid: &str) -> Result<DecodingKey, AppError> {
        let stale = {
            let cache = self.cache.lock().expect("verrou");
            match cache.as_ref() {
                Some(cached) if Instant::now() < cached.until => match cached.keys.get(kid) {
                    Some(key) => return Ok(key.clone()),
                    None => cached.fetched.elapsed() >= REFRESH_FLOOR,
                },
                _ => true,
            }
        };
        if !stale {
            return Err(AppError::Unauthenticated);
        }
        let (body, max_age) =
            self.source.fetch().await.map_err(|error| {
                AppError::StoreUnavailable(format!("clés OIDC Google : {error}"))
            })?;
        let keys = parse_jwks(&body)
            .map_err(|error| AppError::StoreUnavailable(format!("clés OIDC Google : {error}")))?;
        let key = keys.get(kid).cloned();
        let now = Instant::now();
        *self.cache.lock().expect("verrou") = Some(Cached {
            keys,
            fetched: now,
            until: now + max_age.unwrap_or(DEFAULT_MAX_AGE),
        });
        key.ok_or(AppError::Unauthenticated)
    }

    /// Jeton valide : `Ok`. Jeton faux, périmé ou d'un autre compte : `Unauthenticated` ; clés de Google
    /// illisibles : `StoreUnavailable` (Pub/Sub renvoie plus tard).
    pub async fn verify(&self, token: &str) -> Result<(), AppError> {
        let header = jsonwebtoken::decode_header(token).map_err(|_| AppError::Unauthenticated)?;
        if header.alg != Algorithm::RS256 {
            return Err(AppError::Unauthenticated);
        }
        let kid = header.kid.ok_or(AppError::Unauthenticated)?;
        let key = self.key(&kid).await?;
        let mut validation = Validation::new(Algorithm::RS256);
        validation.set_issuer(&ISSUERS);
        validation.set_audience(&[&self.config.audience]);
        validation.set_required_spec_claims(&["exp", "iss", "aud"]);
        let claims = jsonwebtoken::decode::<Claims>(token, &key, &validation)
            .map_err(|_| AppError::Unauthenticated)?
            .claims;
        if claims.email_verified != Some(true)
            || claims.email.as_deref() != Some(self.config.service_account_email.as_str())
        {
            return Err(AppError::Unauthenticated);
        }
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn reads_max_age() {
        assert_eq!(
            max_age("public, max-age=23090, must-revalidate, no-transform"),
            Some(Duration::from_secs(23090))
        );
        assert_eq!(max_age("no-cache"), None);
        assert_eq!(max_age("Max-Age=5"), Some(Duration::from_secs(5)));
    }
}
