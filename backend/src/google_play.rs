//! Abonnements Google Play (spec 030) : jeton d'achat vérifié auprès de Google (API Android Publisher,
//! `purchases.subscriptionsv2`), accusé de réception, notifications temps réel (RTDN, Pub/Sub en push). Même
//! modèle d'abonnement que l'App Store : l'état vient toujours de Google, jamais de l'app.

use std::sync::Mutex;
use std::time::{Duration as StdDuration, Instant};

use async_trait::async_trait;
use chrono::{DateTime, Duration, Utc};
use serde::Deserialize;
use uuid::Uuid;

use crate::entitlement::{RenewalState, VerifiedTransaction};
use crate::error::AppError;

/// Préfixe des abonnements Google Play dans `subscriptions.original_transaction_id` : `gp:<purchaseToken>`.
pub const KEY_PREFIX: &str = "gp:";

/// Abonnement Google Play lu chez Google.
#[derive(Clone, Debug, PartialEq)]
pub struct PlaySubscription {
    pub transaction: VerifiedTransaction,
    pub renewal: RenewalState,
    /// Achat pas encore confirmé auprès de Google (remboursé automatiquement après 3 jours sinon).
    pub needs_acknowledgement: bool,
}

/// Lecture d'un abonnement par son jeton d'achat, et accusé de réception.
#[async_trait]
pub trait PlayVerifier: Send + Sync {
    async fn subscription(
        &self,
        purchase_token: &str,
        now: DateTime<Utc>,
    ) -> Result<PlaySubscription, AppError>;

    async fn acknowledge(&self, _product_id: &str, _purchase_token: &str) -> Result<(), AppError> {
        Ok(())
    }
}

/// Aucune vérification Google Play possible.
pub struct NoPlayVerifier;

#[async_trait]
impl PlayVerifier for NoPlayVerifier {
    async fn subscription(
        &self,
        _token: &str,
        _now: DateTime<Utc>,
    ) -> Result<PlaySubscription, AppError> {
        Err(AppError::InvalidRequest(
            "Vérification Google Play indisponible.".into(),
        ))
    }
}

/// Dev seulement : jeton `dev-play:<jours>[:<suffixe>]`, 1 à 366 jours ; même jeton, même abonnement.
pub struct DevPlayVerifier;

#[async_trait]
impl PlayVerifier for DevPlayVerifier {
    async fn subscription(
        &self,
        token: &str,
        now: DateTime<Utc>,
    ) -> Result<PlaySubscription, AppError> {
        let days = token
            .strip_prefix("dev-play:")
            .and_then(|rest| rest.split(':').next())
            .and_then(|days| days.parse::<i64>().ok())
            .filter(|days| (1..=366).contains(days))
            .ok_or_else(|| AppError::InvalidRequest("Jeton d'achat invalide.".into()))?;
        Ok(PlaySubscription {
            transaction: VerifiedTransaction {
                original_transaction_id: format!("{KEY_PREFIX}{token}"),
                transaction_id: format!("dev-{}", Uuid::new_v4()),
                product_id: "dev".into(),
                environment: "dev".into(),
                first_purchase_at: Some(now),
                purchase_at: Some(now),
                expires_at: Some(now + Duration::days(days)),
                revoked_at: None,
                offer_type: None,
                offer_identifier: None,
                price_milli: None,
                currency: None,
                app_account_token: None,
                signed_at: now,
                store: "google_play",
            },
            renewal: RenewalState {
                auto_renew: true,
                billing_retry: false,
                grace_expires_at: None,
            },
            needs_acknowledgement: false,
        })
    }
}

/// Clé de compte de service Google (fichier JSON téléchargé dans la console Google Cloud).
#[derive(Deserialize)]
pub struct ServiceAccount {
    pub client_email: String,
    pub private_key: String,
    #[serde(default = "default_token_uri")]
    pub token_uri: String,
}

fn default_token_uri() -> String {
    "https://oauth2.googleapis.com/token".into()
}

/// API Android Publisher, avec le compte de service invité dans la Play Console (droit « Gérer les commandes et
/// les abonnements »).
pub struct GooglePlayVerifier {
    package: String,
    account: ServiceAccount,
    key: jsonwebtoken::EncodingKey,
    http: reqwest::Client,
    /// Adresse de l'API (tests : serveur simulé).
    api_base: String,
    access: Mutex<Option<(String, Instant)>>,
}

const SCOPE: &str = "https://www.googleapis.com/auth/androidpublisher";

impl GooglePlayVerifier {
    pub fn new(
        package: String,
        account: ServiceAccount,
        api_base: Option<String>,
    ) -> Result<Self, String> {
        let key = jsonwebtoken::EncodingKey::from_rsa_pem(account.private_key.as_bytes())
            .map_err(|error| format!("clé du compte de service Google : {error}"))?;
        let http = reqwest::Client::builder()
            .timeout(StdDuration::from_secs(15))
            .build()
            .map_err(|error| error.to_string())?;
        Ok(Self {
            package,
            account,
            key,
            http,
            api_base: api_base.unwrap_or_else(|| "https://androidpublisher.googleapis.com".into()),
            access: Mutex::new(None),
        })
    }

    /// Jeton d'accès OAuth (assertion JWT signée par le compte de service), gardé jusqu'à 5 min de sa fin.
    async fn access_token(&self) -> Result<String, AppError> {
        if let Some((token, until)) = self.access.lock().expect("verrou").clone()
            && Instant::now() < until
        {
            return Ok(token);
        }
        #[derive(serde::Serialize)]
        struct Claims<'a> {
            iss: &'a str,
            scope: &'a str,
            aud: &'a str,
            iat: i64,
            exp: i64,
        }
        let now = Utc::now().timestamp();
        let assertion = jsonwebtoken::encode(
            &jsonwebtoken::Header::new(jsonwebtoken::Algorithm::RS256),
            &Claims {
                iss: &self.account.client_email,
                scope: SCOPE,
                aud: &self.account.token_uri,
                iat: now,
                exp: now + 3600,
            },
            &self.key,
        )
        .map_err(|error| AppError::Internal(format!("assertion Google : {error}")))?;
        #[derive(Deserialize)]
        struct Token {
            access_token: String,
            expires_in: u64,
        }
        let response = self
            .http
            .post(&self.account.token_uri)
            .form(&[
                ("grant_type", "urn:ietf:params:oauth:grant-type:jwt-bearer"),
                ("assertion", assertion.as_str()),
            ])
            .send()
            .await
            .map_err(|error| AppError::StoreUnavailable(format!("jeton Google : {error}")))?;
        if !response.status().is_success() {
            return Err(AppError::StoreUnavailable(format!(
                "jeton Google : {}",
                response.status()
            )));
        }
        let token: Token = response
            .json()
            .await
            .map_err(|error| AppError::StoreUnavailable(format!("jeton Google : {error}")))?;
        let until = Instant::now() + StdDuration::from_secs(token.expires_in.saturating_sub(300));
        *self.access.lock().expect("verrou") = Some((token.access_token.clone(), until));
        Ok(token.access_token)
    }
}

impl GooglePlayVerifier {
    /// Adresse d'un achat, chaque partie codée : « # » ou « ? » dans un jeton feraient valider un même achat sous
    /// plusieurs clés.
    fn address(&self, parts: &[&str]) -> Result<reqwest::Url, AppError> {
        let base = format!(
            "{}/androidpublisher/v3/applications/{}/purchases",
            self.api_base, self.package
        );
        let mut url = reqwest::Url::parse(&base)
            .map_err(|error| AppError::Internal(format!("adresse Google Play : {error}")))?;
        url.path_segments_mut()
            .map_err(|()| AppError::Internal("adresse Google Play".into()))?
            .extend(parts);
        Ok(url)
    }
}

#[async_trait]
impl PlayVerifier for GooglePlayVerifier {
    async fn subscription(
        &self,
        purchase_token: &str,
        now: DateTime<Utc>,
    ) -> Result<PlaySubscription, AppError> {
        let access = self.access_token().await?;
        let url = self.address(&["subscriptionsv2", "tokens", purchase_token])?;
        let response = self
            .http
            .get(url)
            .bearer_auth(access)
            .send()
            .await
            .map_err(|error| AppError::StoreUnavailable(format!("Google Play : {}", error.without_url())))?;
        match response.status().as_u16() {
            200 => {}
            400 | 404 | 410 => {
                return Err(AppError::InvalidRequest(
                    "Jeton d'achat Google Play inconnu.".into(),
                ));
            }
            status => {
                return Err(AppError::StoreUnavailable(format!(
                    "Google Play : {status}"
                )));
            }
        }
        let purchase: SubscriptionPurchaseV2 = response
            .json()
            .await
            .map_err(|error| AppError::StoreUnavailable(format!("Google Play : {}", error.without_url())))?;
        purchase.into_subscription(purchase_token, now)
    }

    async fn acknowledge(&self, product_id: &str, purchase_token: &str) -> Result<(), AppError> {
        let access = self.access_token().await?;
        let action = format!("{purchase_token}:acknowledge");
        let url = self.address(&["subscriptions", product_id, "tokens", &action])?;
        let response = self
            .http
            .post(url)
            .bearer_auth(access)
            .json(&serde_json::json!({}))
            .send()
            .await
            .map_err(|error| AppError::StoreUnavailable(format!("Google Play : {}", error.without_url())))?;
        if response.status().is_success() {
            Ok(())
        } else {
            Err(AppError::StoreUnavailable(format!(
                "accusé Google Play : {}",
                response.status()
            )))
        }
    }
}

/// Réponse `purchases.subscriptionsv2.get` (champs utiles seulement).
#[derive(Deserialize, Debug, Default)]
#[serde(rename_all = "camelCase", default)]
pub struct SubscriptionPurchaseV2 {
    pub subscription_state: String,
    pub start_time: Option<DateTime<Utc>>,
    pub latest_order_id: Option<String>,
    pub acknowledgement_state: Option<String>,
    pub region_code: Option<String>,
    /// Présent pour un achat de test (licence de test, test interne) : bac à sable.
    pub test_purchase: Option<serde_json::Value>,
    pub external_account_identifiers: Option<ExternalAccountIdentifiers>,
    pub line_items: Vec<LineItem>,
}

#[derive(Deserialize, Debug, Default)]
#[serde(rename_all = "camelCase", default)]
pub struct ExternalAccountIdentifiers {
    pub obfuscated_external_account_id: Option<String>,
}

#[derive(Deserialize, Debug, Default)]
#[serde(rename_all = "camelCase", default)]
pub struct LineItem {
    pub product_id: String,
    pub expiry_time: Option<DateTime<Utc>>,
    pub auto_renewing_plan: Option<AutoRenewingPlan>,
    pub offer_details: Option<OfferDetails>,
    pub offer_phase: Option<serde_json::Map<String, serde_json::Value>>,
}

#[derive(Deserialize, Debug, Default)]
#[serde(rename_all = "camelCase", default)]
pub struct AutoRenewingPlan {
    pub auto_renew_enabled: bool,
    pub recurring_price: Option<Money>,
}

#[derive(Deserialize, Debug, Default)]
#[serde(rename_all = "camelCase", default)]
pub struct Money {
    pub currency_code: String,
    /// Entier en chaîne (format JSON des `int64` Google).
    pub units: Option<String>,
    pub nanos: Option<i64>,
}

#[derive(Deserialize, Debug, Default)]
#[serde(rename_all = "camelCase", default)]
pub struct OfferDetails {
    pub base_plan_id: Option<String>,
    pub offer_id: Option<String>,
}

impl SubscriptionPurchaseV2 {
    /// État Google traduit dans le modèle commun. Délai de grâce : accès gardé jusqu'à `expiryTime` (prolongé
    /// par Google) ; suspendu (`ON_HOLD`) : plus d'accès. Offre d'essai ou prix de lancement : type 1 ; autre offre
    /// (code promo, partenaire) : type 3, identifiée par son `offerId`.
    pub fn into_subscription(
        self,
        purchase_token: &str,
        now: DateTime<Utc>,
    ) -> Result<PlaySubscription, AppError> {
        let item = self.line_items.into_iter().next().ok_or_else(|| {
            AppError::InvalidRequest("Abonnement Google Play sans produit.".into())
        })?;
        let state = self.subscription_state.as_str();
        let introductory = item.offer_phase.as_ref().is_some_and(|phase| {
            phase.contains_key("freeTrial") || phase.contains_key("introductoryPrice")
        });
        let offer_id = item
            .offer_details
            .as_ref()
            .and_then(|offer| offer.offer_id.clone());
        let offer_type = if introductory {
            Some(1)
        } else if offer_id.is_some() {
            Some(3)
        } else {
            None
        };
        let price = item
            .auto_renewing_plan
            .as_ref()
            .and_then(|plan| plan.recurring_price.as_ref());
        let price_milli = price.and_then(|money| {
            let units = money.units.as_deref().unwrap_or("0").parse::<i64>().ok()?;
            Some(units * 1000 + money.nanos.unwrap_or(0) / 1_000_000)
        });
        let in_grace = state == "SUBSCRIPTION_STATE_IN_GRACE_PERIOD";
        let expires_at = match state {
            "SUBSCRIPTION_STATE_ON_HOLD"
            | "SUBSCRIPTION_STATE_PENDING"
            | "SUBSCRIPTION_STATE_PAUSED" => item.expiry_time.map(|expiry| expiry.min(now)),
            _ => item.expiry_time,
        };
        let app_account_token = self
            .external_account_identifiers
            .and_then(|ids| ids.obfuscated_external_account_id)
            .and_then(|id| Uuid::parse_str(&id).ok());
        Ok(PlaySubscription {
            transaction: VerifiedTransaction {
                original_transaction_id: format!("{KEY_PREFIX}{purchase_token}"),
                transaction_id: self
                    .latest_order_id
                    .unwrap_or_else(|| purchase_token.chars().take(40).collect()),
                product_id: item.product_id,
                environment: if self.test_purchase.is_some() {
                    "sandbox"
                } else {
                    "production"
                }
                .into(),
                first_purchase_at: self.start_time,
                purchase_at: self.start_time,
                expires_at,
                revoked_at: None,
                offer_type,
                offer_identifier: offer_id,
                price_milli,
                currency: price
                    .map(|money| money.currency_code.clone())
                    .filter(|code| !code.is_empty()),
                app_account_token,
                signed_at: now,
                store: "google_play",
            },
            renewal: RenewalState {
                auto_renew: item
                    .auto_renewing_plan
                    .is_some_and(|plan| plan.auto_renew_enabled),
                billing_retry: in_grace || state == "SUBSCRIPTION_STATE_ON_HOLD",
                grace_expires_at: if in_grace { item.expiry_time } else { None },
            },
            needs_acknowledgement: self.acknowledgement_state.as_deref()
                == Some("ACKNOWLEDGEMENT_STATE_PENDING"),
        })
    }
}

/// Nom d'une notification d'abonnement Google Play (`subscriptionNotification.notificationType`).
pub fn notification_name(kind: i64) -> &'static str {
    match kind {
        1 => "SUBSCRIPTION_RECOVERED",
        2 => "SUBSCRIPTION_RENEWED",
        3 => "SUBSCRIPTION_CANCELED",
        4 => "SUBSCRIPTION_PURCHASED",
        5 => "SUBSCRIPTION_ON_HOLD",
        6 => "SUBSCRIPTION_IN_GRACE_PERIOD",
        7 => "SUBSCRIPTION_RESTARTED",
        8 => "SUBSCRIPTION_PRICE_CHANGE_CONFIRMED",
        9 => "SUBSCRIPTION_DEFERRED",
        10 => "SUBSCRIPTION_PAUSED",
        11 => "SUBSCRIPTION_PAUSE_SCHEDULE_CHANGED",
        12 => "SUBSCRIPTION_REVOKED",
        13 => "SUBSCRIPTION_EXPIRED",
        19 => "SUBSCRIPTION_PRICE_CHANGE_UPDATED",
        20 => "SUBSCRIPTION_PENDING_PURCHASE_CANCELED",
        _ => "SUBSCRIPTION_UNKNOWN",
    }
}

/// Notification révoquant l'accès tout de suite (remboursement).
pub const REVOKED: i64 = 12;
