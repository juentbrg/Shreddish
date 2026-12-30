//! Configuration lue dans l'environnement.

use std::env;
use std::net::SocketAddr;
use std::time::Duration;

use crate::quota::Kind;

/// Limites quotidiennes par type d'action IA (spec 022 FR-2204). Valeurs de production arrêtées le 2026-12-20
/// (spec 032 S-14).
#[derive(Clone, Copy, Debug)]
pub struct Limits {
    pub week: i32,
    pub meal: i32,
    pub day: i32,
    pub recipe: i32,
}

impl Default for Limits {
    fn default() -> Self {
        Self {
            week: 3,
            meal: 20,
            day: 10,
            // 3 semaines × 35 recettes, plus les recettes ouvertes à la main (spec 023 FR-2310).
            recipe: 120,
        }
    }
}

impl Limits {
    pub fn of(&self, kind: Kind) -> i32 {
        match kind {
            Kind::Week => self.week,
            Kind::Meal => self.meal,
            Kind::Day => self.day,
            Kind::Recipe => self.recipe,
        }
    }
}

/// Tickets d'appels IA (spec 023 FR-2302) : plafond d'appels par type d'action, durée de vie.
#[derive(Clone, Copy, Debug)]
pub struct TicketPolicy {
    pub calls: Limits,
    pub ttl: Duration,
}

impl Default for TicketPolicy {
    fn default() -> Self {
        Self {
            // Semaine : ≈ 6,4 appels en moyenne (jours régénérés, remplacements de variété, foodMatch), 6× de marge.
            calls: Limits {
                week: 40,
                // « Réduire le coût » : 3 tours de 6 repas proposés et d'un rapprochement d'aliments (spec 027).
                meal: 24,
                day: 10,
                recipe: 1,
            },
            ttl: Duration::from_secs(15 * 60),
        }
    }
}

/// Garde-fous de l'IA contre une app modifiée (spec 032 S-14) : plafonds par abonnement, coût estimé, signalement.
/// Valeurs de production par défaut ; jamais atteintes par un usage normal.
#[derive(Clone, Copy, Debug)]
pub struct AiPolicy {
    /// Actions par jour et par abonnement, toutes installations liées confondues (`QUOTA_SUBSCRIPTION_*`) : 2× le
    /// quota d'une installation, un foyer sur 2 ou 3 appareils reste à l'aise, 5 installations ne multiplient pas
    /// le coût.
    pub subscription: Limits,
    /// Prix du modèle en dollars par million de tokens (`OPENAI_PRICE_*_PER_MTOK`) : coût estimé.
    pub price_input: f64,
    pub price_cached_input: f64,
    pub price_output: f64,
    /// Coût estimé au plus par jour (UTC) et par abonnement, ou par installation sans abonnement lié
    /// (`AI_DAILY_COST_CAP_USD`).
    pub daily_cost_cap_usd: f64,
    /// Coût estimé au plus par jour pour tout le serveur (`AI_GLOBAL_DAILY_COST_CAP_USD`) : coupe-circuit, 503.
    pub global_daily_cost_cap_usd: f64,
    /// Minutes distinctes avec un refus (limite de débit IA, plafond de coût) en une heure avant signalement
    /// (`AI_ABUSE_STRIKES`).
    pub strikes: u32,
    /// IA refusée à une installation signalée pendant cette durée (`AI_ABUSE_COOLDOWN_HOURS`).
    pub cooldown: Duration,
}

impl Default for AiPolicy {
    fn default() -> Self {
        Self {
            subscription: Limits {
                week: 6,
                meal: 40,
                day: 20,
                recipe: 240,
            },
            // gpt-6-luna, grille publique relevée le 2026-12-20 (à confirmer sur la page des prix d'OpenAI).
            price_input: 0.10,
            price_cached_input: 0.01,
            price_output: 0.50,
            // Usage moyen ≈ 0,03 $ / semaine, pire usage normal (tous les quotas d'une installation) ≈ 0,17 $ / jour.
            daily_cost_cap_usd: 0.30,
            global_daily_cost_cap_usd: 20.0,
            strikes: 5,
            cooldown: Duration::from_secs(24 * 3600),
        }
    }
}

impl AiPolicy {
    pub fn from_env() -> Result<Self, String> {
        let d = Self::default();
        let usd = |name: &str, default: f64| -> Result<f64, String> {
            match env::var(name) {
                Err(_) => Ok(default),
                Ok(value) => value
                    .trim()
                    .parse::<f64>()
                    .ok()
                    .filter(|v| v.is_finite() && *v >= 0.0)
                    .ok_or(format!("{name} invalide : {value}")),
            }
        };
        Ok(Self {
            subscription: Limits {
                week: limit("QUOTA_SUBSCRIPTION_WEEK", d.subscription.week)?,
                meal: limit("QUOTA_SUBSCRIPTION_MEAL", d.subscription.meal)?,
                day: limit("QUOTA_SUBSCRIPTION_DAY", d.subscription.day)?,
                recipe: limit("QUOTA_SUBSCRIPTION_RECIPE", d.subscription.recipe)?,
            },
            price_input: usd("OPENAI_PRICE_INPUT_PER_MTOK", d.price_input)?,
            price_cached_input: usd("OPENAI_PRICE_CACHED_INPUT_PER_MTOK", d.price_cached_input)?,
            price_output: usd("OPENAI_PRICE_OUTPUT_PER_MTOK", d.price_output)?,
            daily_cost_cap_usd: usd("AI_DAILY_COST_CAP_USD", d.daily_cost_cap_usd)?,
            global_daily_cost_cap_usd: usd(
                "AI_GLOBAL_DAILY_COST_CAP_USD",
                d.global_daily_cost_cap_usd,
            )?,
            strikes: match limit("AI_ABUSE_STRIKES", d.strikes as i32)? {
                0 => return Err("AI_ABUSE_STRIKES invalide : 0".into()),
                n => n as u32,
            },
            cooldown: Duration::from_secs(
                3600 * limit(
                    "AI_ABUSE_COOLDOWN_HOURS",
                    (d.cooldown.as_secs() / 3600) as i32,
                )? as u64,
            ),
        })
    }

    /// Coût estimé en micro-dollars : prix par million de tokens = micro-dollars par token.
    pub fn cost_micro_usd(&self, input: i64, cached: i64, output: i64) -> f64 {
        let cached = cached.clamp(0, input.max(0));
        (input.max(0) - cached) as f64 * self.price_input
            + cached as f64 * self.price_cached_input
            + output.max(0) as f64 * self.price_output
    }
}

/// Appels OpenAI côté serveur (spec 023). Absente : service IA coupé (FR-2308).
#[derive(Clone, Debug)]
pub struct OpenAiConfig {
    pub api_key: String,
    pub base_url: String,
    pub model: String,
    pub max_output_tokens: i32,
    pub timeout: Duration,
    /// Appels OpenAI simultanés au plus (`OPENAI_MAX_CONCURRENT`) : au-delà, attente de son tour (FR-2313).
    pub max_concurrent: usize,
    /// Attente cumulée au plus avant l'appel, tour et limites de débit d'OpenAI compris
    /// (`OPENAI_RATE_LIMIT_WAIT_SECONDS`) ; au-delà : `upstream_error`.
    pub rate_limit_wait: Duration,
}

impl OpenAiConfig {
    /// Valeurs par défaut, clé et URL fournies (tests).
    pub fn new(api_key: impl Into<String>, base_url: impl Into<String>) -> Self {
        Self {
            api_key: api_key.into(),
            base_url: base_url.into(),
            model: "gpt-6-luna".into(),
            max_output_tokens: 16_000,
            timeout: Duration::from_secs(120),
            max_concurrent: 64,
            rate_limit_wait: Duration::from_secs(20),
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum VerifierKind {
    /// Preuve de test acceptée (spec 022 FR-2210). Interdit en production.
    Dev,
    /// Aucune vérification d'achat possible.
    None,
    /// Transactions signées par Apple (spec 028 FR-2801).
    AppStore(AppStoreConfig),
}

/// Vérification App Store (spec 028 FR-2801).
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct AppStoreConfig {
    pub bundle_id: String,
    pub production: bool,
    /// Identifiant Apple de l'app, exigé en production.
    pub app_apple_id: Option<i64>,
    /// Fichiers des certificats racine (DER), Apple Root CA G3 en production.
    pub root_certs: Vec<String>,
}

/// Vérification Google Play (spec 030).
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum PlayVerifierKind {
    /// Jeton de test `dev-play:<jours>` accepté. Interdit en production.
    Dev,
    /// Aucune vérification Google Play possible.
    None,
    /// API Android Publisher avec un compte de service.
    Google {
        /// Fichier JSON de la clé du compte de service.
        service_account_file: String,
    },
}

/// Google Play : vérification, paquet, secret des notifications.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct PlayConfig {
    pub verifier: PlayVerifierKind,
    /// Nom du paquet Android (`GOOGLE_PLAY_PACKAGE`), exigé avec `google`.
    pub package: Option<String>,
    /// Secret de l'adresse des notifications (`GOOGLE_PLAY_PUSH_TOKEN`), 24 caractères au moins ; repli.
    pub push_token: Option<String>,
    /// Jeton OIDC des notifications (`GOOGLE_PLAY_PUSH_AUDIENCE`, `GOOGLE_PLAY_PUSH_SERVICE_ACCOUNT`).
    pub push_oidc: Option<crate::google_oidc::PushOidcConfig>,
}

/// Back-office (spec 028 FR-2806). Absent : `/admin` non monté.
#[derive(Clone, Debug)]
pub struct AdminConfig {
    /// Empreinte argon2 (PHC) du mot de passe.
    pub password_hash: String,
    /// Commission Apple pour le revenu net (FR-2807).
    pub apple_commission: f64,
    /// Secret TOTP (double authentification) ; exigé en production.
    pub totp_secret: Option<Vec<u8>>,
    /// Réseaux autorisés (`ADMIN_ALLOWED_IPS`) ; vide : toutes adresses.
    pub allowed_networks: Vec<crate::security::Network>,
    /// Clé AES-256 des codes d'invitation (`INVITE_CODE_KEY`, 32 octets en base64) : code réaffichable tant
    /// qu'il n'est pas activé. Absente : code montré une seule fois.
    pub invite_key: Option<[u8; 32]>,
    /// Environnement des abonnés affichés : `production` ou `sandbox` (`APPSTORE_ENVIRONMENT`).
    pub environment: String,
}

pub struct Config {
    pub database_url: String,
    /// Connexions Postgres au plus (`DATABASE_MAX_CONNECTIONS`, 20 par défaut). Aucune n'est gardée pendant un
    /// appel OpenAI : quelques-unes suffisent à beaucoup d'appels IA simultanés.
    pub db_max_connections: u32,
    pub bind_addr: SocketAddr,
    pub limits: Limits,
    pub tickets: TicketPolicy,
    pub ai_policy: AiPolicy,
    pub openai: Option<OpenAiConfig>,
    pub verifier: VerifierKind,
    pub play: PlayConfig,
    pub admin: Option<AdminConfig>,
    /// Adresse du client lue dans `X-Real-IP` (derrière le proxy du VPS) : limites de débit, adresses autorisées.
    pub trust_proxy: bool,
    pub site: SiteConfig,
    /// App Attest exigé des apps iOS (spec 038) ; absent : contrôle coupé.
    pub attest: Option<AttestConfig>,
}

/// `APP_ATTEST_APP_ID` (« équipe.bundle »), `APP_ATTEST_ENVIRONMENT` (`production` par défaut, ou `development`).
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct AttestConfig {
    pub app_id: String,
    pub development: bool,
}

impl AttestConfig {
    fn from_env() -> Result<Option<Self>, String> {
        let app_id = var_or("APP_ATTEST_APP_ID", "");
        if app_id.is_empty() {
            return Ok(None);
        }
        // Équipe Apple : 10 caractères. Une faute ferait refuser toutes les apps.
        let valid = app_id
            .split_once('.')
            .is_some_and(|(team, bundle)| team.len() == 10 && !bundle.is_empty());
        if !valid {
            return Err("APP_ATTEST_APP_ID invalide (équipe.bundle)".into());
        }
        let development = match var_or("APP_ATTEST_ENVIRONMENT", "production").as_str() {
            "production" => false,
            "development" => true,
            other => return Err(format!("APP_ATTEST_ENVIRONMENT inconnu : {other}")),
        };
        Ok(Some(Self { app_id, development }))
    }
}

/// Site public (spec 029) : adresse canonique, contact, lien App Store, mentions légales, médiateur. Identité de l'éditeur
/// et de l'hébergeur en configuration, jamais dans le dépôt.
#[derive(Clone, Debug, Default)]
pub struct SiteConfig {
    /// Adresse publique sans barre finale (`https://shreddish.app`) : liens canoniques, plan du site.
    pub url: String,
    pub contact_email: Option<String>,
    pub app_store_url: Option<String>,
    /// Fiche Google Play (`SITE_PLAY_STORE_URL`) ; absente : « Bientôt sur Google Play ».
    pub play_store_url: Option<String>,
    /// Éditeur : nom, statut, adresse, une information par ligne (`\n` accepté dans la variable).
    pub publisher: Option<String>,
    /// Directeur de la publication.
    pub director: Option<String>,
    /// Hébergeur : nom, adresse, téléphone.
    pub host: Option<String>,
    /// Médiateur de la consommation (Code de la consommation, L612-1, L616-1) : nom, adresse si besoin.
    pub mediator_name: Option<String>,
    /// Site du médiateur, où le saisir.
    pub mediator_url: Option<String>,
}

/// Typographie des mentions : espace fine insécable dans les nombres (SIREN ; code postal intact) et
/// devant `?`, `!`, `;`, `:`, pour qu'aucun retour à la ligne ne les coupe.
fn unbreakable(text: &str) -> String {
    let chars: Vec<char> = text.chars().collect();
    let mut out = String::with_capacity(text.len());
    for (i, &c) in chars.iter().enumerate() {
        let next = chars.get(i + 1).copied();
        let digits_after = chars
            .get(i + 1..i + 4)
            .is_some_and(|d| d.iter().all(char::is_ascii_digit))
            && !chars.get(i + 4).is_some_and(char::is_ascii_digit);
        let thousands = i > 0 && chars[i - 1].is_ascii_digit() && digits_after;
        let before_punct = matches!(next, Some('?' | '!' | ';' | ':'));
        out.push(if c == ' ' && (thousands || before_punct) {
            '\u{202F}'
        } else {
            c
        });
    }
    out
}

impl SiteConfig {
    pub fn from_env() -> Self {
        let read = |name: &str| {
            env::var(name)
                .ok()
                .map(|v| v.replace("\\n", "\n").trim().to_owned())
                .filter(|v| !v.is_empty())
        };
        Self {
            url: read("SITE_URL")
                .unwrap_or_else(|| "http://localhost:8080".into())
                .trim_end_matches('/')
                .to_owned(),
            contact_email: read("SITE_CONTACT_EMAIL"),
            app_store_url: read("SITE_APP_STORE_URL"),
            play_store_url: read("SITE_PLAY_STORE_URL"),
            publisher: read("SITE_PUBLISHER").map(|v| unbreakable(&v)),
            director: read("SITE_DIRECTOR"),
            host: read("SITE_HOST").map(|v| unbreakable(&v)),
            mediator_name: read("SITE_MEDIATOR_NAME").map(|v| unbreakable(&v)),
            mediator_url: read("SITE_MEDIATOR_URL"),
        }
    }

    /// Mentions légales incomplètes : alerte au démarrage en production.
    pub fn missing(&self) -> Vec<&'static str> {
        [
            ("SITE_CONTACT_EMAIL", self.contact_email.is_none()),
            ("SITE_PUBLISHER", self.publisher.is_none()),
            ("SITE_DIRECTOR", self.director.is_none()),
            ("SITE_HOST", self.host.is_none()),
            ("SITE_MEDIATOR_NAME", self.mediator_name.is_none()),
            ("SITE_MEDIATOR_URL", self.mediator_url.is_none()),
        ]
        .into_iter()
        .filter_map(|(name, missing)| missing.then_some(name))
        .collect()
    }
}

impl Config {
    pub fn from_env() -> Result<Self, String> {
        let database_url =
            env::var("DATABASE_URL").map_err(|_| "DATABASE_URL manquant".to_string())?;
        let db_max_connections = match limit("DATABASE_MAX_CONNECTIONS", 20)? {
            n @ 2..=500 => n as u32,
            n => return Err(format!("DATABASE_MAX_CONNECTIONS invalide : {n} (2 à 500)")),
        };
        let bind_addr = var_or("BIND_ADDR", "127.0.0.1:8080")
            .parse()
            .map_err(|e| format!("BIND_ADDR invalide : {e}"))?;
        let defaults = Limits::default();
        let limits = Limits {
            week: limit("QUOTA_WEEK", defaults.week)?,
            meal: limit("QUOTA_MEAL", defaults.meal)?,
            day: limit("QUOTA_DAY", defaults.day)?,
            recipe: limit("QUOTA_RECIPE", defaults.recipe)?,
        };
        let ticket_defaults = TicketPolicy::default();
        let tickets = TicketPolicy {
            calls: Limits {
                week: limit("TICKET_CALLS_WEEK", ticket_defaults.calls.week)?,
                meal: limit("TICKET_CALLS_MEAL", ticket_defaults.calls.meal)?,
                day: limit("TICKET_CALLS_DAY", ticket_defaults.calls.day)?,
                recipe: limit("TICKET_CALLS_RECIPE", ticket_defaults.calls.recipe)?,
            },
            ttl: Duration::from_secs(60 * limit("TICKET_TTL_MINUTES", 15)? as u64),
        };
        let openai = match env::var("OPENAI_API_KEY")
            .ok()
            .filter(|key| !key.is_empty())
        {
            None => None,
            Some(key) => {
                let defaults =
                    OpenAiConfig::new(key, var_or("OPENAI_BASE_URL", "https://api.openai.com/v1"));
                Some(OpenAiConfig {
                    model: var_or("OPENAI_MODEL", &defaults.model),
                    max_output_tokens: limit(
                        "OPENAI_MAX_OUTPUT_TOKENS",
                        defaults.max_output_tokens,
                    )?,
                    timeout: Duration::from_secs(limit("OPENAI_TIMEOUT_SECONDS", 120)? as u64),
                    max_concurrent: match limit("OPENAI_MAX_CONCURRENT", 64)? {
                        0 => return Err("OPENAI_MAX_CONCURRENT invalide : 0".into()),
                        n => n as usize,
                    },
                    rate_limit_wait: Duration::from_secs(limit(
                        "OPENAI_RATE_LIMIT_WAIT_SECONDS",
                        20,
                    )? as u64),
                    ..defaults
                })
            }
        };
        let verifier = match var_or("ENTITLEMENT_VERIFIER", "none").as_str() {
            "dev" => VerifierKind::Dev,
            "none" => VerifierKind::None,
            "appstore" => VerifierKind::AppStore(AppStoreConfig {
                bundle_id: env::var("APPSTORE_BUNDLE_ID")
                    .ok()
                    .filter(|id| !id.is_empty())
                    .ok_or("APPSTORE_BUNDLE_ID manquant")?,
                production: match var_or("APPSTORE_ENVIRONMENT", "sandbox").as_str() {
                    "production" => true,
                    "sandbox" => false,
                    other => return Err(format!("APPSTORE_ENVIRONMENT inconnu : {other}")),
                },
                app_apple_id: env::var("APPSTORE_APP_APPLE_ID")
                    .ok()
                    .filter(|id| !id.is_empty())
                    .map(|id| {
                        id.parse()
                            .map_err(|e| format!("APPSTORE_APP_APPLE_ID invalide : {e}"))
                    })
                    .transpose()?,
                root_certs: var_or("APPSTORE_ROOT_CERTS", "")
                    .split(',')
                    .map(str::trim)
                    .filter(|path| !path.is_empty())
                    .map(str::to_owned)
                    .collect(),
            }),
            other => return Err(format!("ENTITLEMENT_VERIFIER inconnu : {other}")),
        };
        if verifier == VerifierKind::Dev && var_or("APP_ENV", "development") == "production" {
            return Err("ENTITLEMENT_VERIFIER=dev interdit en production".into());
        }
        let package = env::var("GOOGLE_PLAY_PACKAGE")
            .ok()
            .filter(|p| !p.is_empty());
        let play = PlayConfig {
            verifier: match var_or("PLAY_VERIFIER", "none").as_str() {
                "dev" => PlayVerifierKind::Dev,
                "none" => PlayVerifierKind::None,
                "google" => {
                    if package.is_none() {
                        return Err("GOOGLE_PLAY_PACKAGE manquant".into());
                    }
                    PlayVerifierKind::Google {
                        service_account_file: env::var("GOOGLE_PLAY_SERVICE_ACCOUNT")
                            .map_err(|_| "GOOGLE_PLAY_SERVICE_ACCOUNT manquant".to_string())?,
                    }
                }
                other => return Err(format!("PLAY_VERIFIER inconnu : {other}")),
            },
            package,
            push_token: match env::var("GOOGLE_PLAY_PUSH_TOKEN")
                .ok()
                .filter(|t| !t.is_empty())
            {
                Some(token) if token.len() < 24 => {
                    return Err("GOOGLE_PLAY_PUSH_TOKEN trop court (24 caractères au moins)".into());
                }
                token => token,
            },
            push_oidc: match (
                env::var("GOOGLE_PLAY_PUSH_AUDIENCE")
                    .ok()
                    .filter(|v| !v.is_empty()),
                env::var("GOOGLE_PLAY_PUSH_SERVICE_ACCOUNT")
                    .ok()
                    .filter(|v| !v.is_empty()),
            ) {
                (Some(audience), Some(service_account_email)) => {
                    Some(crate::google_oidc::PushOidcConfig {
                        audience,
                        service_account_email,
                    })
                }
                (None, None) => None,
                _ => {
                    return Err("GOOGLE_PLAY_PUSH_AUDIENCE et GOOGLE_PLAY_PUSH_SERVICE_ACCOUNT vont ensemble".into());
                }
            },
        };
        if play.verifier == PlayVerifierKind::Dev
            && var_or("APP_ENV", "development") == "production"
        {
            return Err("PLAY_VERIFIER=dev interdit en production".into());
        }
        let admin = match env::var("ADMIN_PASSWORD_HASH")
            .ok()
            .filter(|hash| !hash.is_empty())
        {
            None => None,
            Some(password_hash) => Some(AdminConfig {
                password_hash,
                apple_commission: var_or("APPLE_COMMISSION", "0.15")
                    .parse::<f64>()
                    .ok()
                    .filter(|rate| (0.0..1.0).contains(rate))
                    .ok_or("APPLE_COMMISSION invalide (0 à 1)")?,
                totp_secret: match env::var("ADMIN_TOTP_SECRET").ok().filter(|s| !s.is_empty()) {
                    None => None,
                    Some(secret) => Some(
                        crate::totp::decode_base32(&secret)
                            .filter(|bytes| bytes.len() >= 16)
                            .ok_or("ADMIN_TOTP_SECRET invalide (base32, 128 bits au moins)")?,
                    ),
                },
                allowed_networks: var_or("ADMIN_ALLOWED_IPS", "")
                    .split(',')
                    .map(str::trim)
                    .filter(|network| !network.is_empty())
                    .map(|network| {
                        crate::security::Network::parse(network)
                            .ok_or_else(|| format!("ADMIN_ALLOWED_IPS : réseau invalide {network}"))
                    })
                    .collect::<Result<_, _>>()?,
                invite_key: match env::var("INVITE_CODE_KEY").ok().filter(|s| !s.is_empty()) {
                    None => None,
                    Some(key) => Some(
                        base64::Engine::decode(&base64::engine::general_purpose::STANDARD, key.trim())
                            .ok()
                            .and_then(|bytes| <[u8; 32]>::try_from(bytes).ok())
                            .ok_or("INVITE_CODE_KEY invalide (32 octets en base64 : openssl rand -base64 32)")?,
                    ),
                },
                environment: match var_or("APPSTORE_ENVIRONMENT", "sandbox").as_str() {
                    "production" => "production".into(),
                    _ => "sandbox".into(),
                },
            }),
        };
        if let Some(admin) = &admin {
            // Empreinte invalide (souvent les `$` substitués dans un .env sans apostrophes) : refus au démarrage.
            argon2::PasswordHash::new(&admin.password_hash).map_err(|_| {
                "ADMIN_PASSWORD_HASH invalide (empreinte argon2 ; dans un .env, entre apostrophes)".to_string()
            })?;
            // Double authentification obligatoire, sauf dérogation explicite en développement.
            let allow_no_totp = var_or("ADMIN_ALLOW_NO_TOTP", "false") == "true"
                && var_or("APP_ENV", "development") != "production";
            if admin.totp_secret.is_none() && !allow_no_totp {
                return Err("ADMIN_TOTP_SECRET exigé (double authentification du back-office) ; en développement \
                     seulement : ADMIN_ALLOW_NO_TOTP=true"
                    .into());
            }
        }
        let trust_proxy = var_or("TRUST_PROXY", &var_or("ADMIN_TRUST_PROXY", "false")) == "true";
        Ok(Self {
            database_url,
            db_max_connections,
            bind_addr,
            limits,
            tickets,
            ai_policy: AiPolicy::from_env()?,
            openai,
            verifier,
            play,
            admin,
            trust_proxy,
            site: SiteConfig::from_env(),
            attest: AttestConfig::from_env()?,
        })
    }
}

fn var_or(name: &str, default: &str) -> String {
    env::var(name).unwrap_or_else(|_| default.into())
}

fn limit(name: &str, default: i32) -> Result<i32, String> {
    match env::var(name) {
        Err(_) => Ok(default),
        Ok(value) => value
            .parse::<i32>()
            .ok()
            .filter(|v| *v >= 0)
            .ok_or(format!("{name} invalide : {value}")),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn legal_text_keeps_numbers_and_punctuation_together() {
        assert_eq!(
            super::unbreakable("SIREN 882 257 124, 31000 Toulouse : ok"),
            "SIREN 882\u{202F}257\u{202F}124, 31000 Toulouse\u{202F}: ok"
        );
    }

    /// Une seule fonction : variables d'environnement partagées par tout le processus.
    #[test]
    fn reads_limits_and_refuses_dev_verifier_in_production() {
        // SAFETY : seul test du binaire qui touche l'environnement.
        unsafe {
            env::set_var("DATABASE_URL", "postgres://x");
            env::set_var("QUOTA_WEEK", "5");
            env::set_var("ENTITLEMENT_VERIFIER", "dev");
            env::set_var("APP_ENV", "development");
        }
        let config = Config::from_env().unwrap();
        assert_eq!((config.limits.week, config.limits.meal), (5, 20));
        assert_eq!(config.tickets.calls.week, 40);
        assert_eq!(config.ai_policy.subscription.week, 6);
        assert_eq!(config.ai_policy.daily_cost_cap_usd, 0.30);

        unsafe { env::set_var("AI_DAILY_COST_CAP_USD", "0.5") };
        assert_eq!(
            Config::from_env().unwrap().ai_policy.daily_cost_cap_usd,
            0.5
        );
        unsafe { env::set_var("AI_DAILY_COST_CAP_USD", "-1") };
        assert!(Config::from_env().is_err());
        unsafe { env::remove_var("AI_DAILY_COST_CAP_USD") };
        assert_eq!(config.verifier, VerifierKind::Dev);

        unsafe { env::set_var("APP_ENV", "production") };
        assert!(Config::from_env().is_err());

        unsafe {
            env::set_var("APP_ENV", "development");
            env::set_var("QUOTA_WEEK", "-1");
        }
        assert!(Config::from_env().is_err());
    }
}
