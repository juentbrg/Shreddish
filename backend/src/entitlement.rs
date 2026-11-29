//! Droits d'accès par installation (spec 022 FR-2208 à FR-2210), vérification des achats App Store (spec 028).

use app_store_server_library::models::app_store_environment::Environment;
use app_store_server_library::models::auto_renew_status::AutoRenewStatus;
use app_store_server_library::models::jws_renewal_info_decoded_payload::JWSRenewalInfoDecodedPayload;
use app_store_server_library::models::jws_transaction_decoded_payload::JWSTransactionDecodedPayload;
use app_store_server_library::signed_data_verifier::SignedDataVerifier;
use async_trait::async_trait;
use chrono::{DateTime, Duration, Utc};
use serde::Serialize;
use uuid::Uuid;

use crate::error::AppError;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "snake_case")]
pub enum Entitlement {
    /// Aucun abonnement actif.
    None,
    /// Abonnement payant ou offre d'introduction d'une semaine (spec 017 FR-1715), non expiré.
    Subscribed,
}

impl Entitlement {
    /// Droit effectif à `now` : abonnement expiré traité comme `None`.
    pub fn effective(stored: &str, expires_at: Option<DateTime<Utc>>, now: DateTime<Utc>) -> Self {
        match stored {
            "subscribed" if expires_at.is_some_and(|expiry| expiry > now) => Self::Subscribed,
            _ => Self::None,
        }
    }
}

/// Transaction d'abonnement vérifiée (spec 028 FR-2801) : ce que le serveur garde, jamais d'identité.
#[derive(Clone, Debug, PartialEq)]
pub struct VerifiedTransaction {
    pub original_transaction_id: String,
    pub transaction_id: String,
    pub product_id: String,
    /// `sandbox`, `production` ou `dev`.
    pub environment: String,
    pub first_purchase_at: Option<DateTime<Utc>>,
    pub purchase_at: Option<DateTime<Utc>>,
    pub expires_at: Option<DateTime<Utc>>,
    /// Remboursement ou révocation.
    pub revoked_at: Option<DateTime<Utc>>,
    /// 1 : offre d'introduction, 2 : promotionnelle, 3 : code d'offre, 4 : reconquête.
    pub offer_type: Option<i64>,
    pub offer_identifier: Option<String>,
    /// Prix en millièmes de la devise.
    pub price_milli: Option<i64>,
    pub currency: Option<String>,
    /// Identifiant d'installation fixé par l'app à l'achat (spec 028 FR-2802 ; Google Play :
    /// `obfuscatedExternalAccountId`).
    pub app_account_token: Option<Uuid>,
    pub signed_at: DateTime<Utc>,
    /// `app_store` ou `google_play` (spec 030).
    pub store: &'static str,
}

/// État de renouvellement signé (notifications).
#[derive(Clone, Debug, PartialEq)]
pub struct RenewalState {
    pub auto_renew: bool,
    pub billing_retry: bool,
    pub grace_expires_at: Option<DateTime<Utc>>,
}

/// Notification App Store Server V2 vérifiée (spec 028 FR-2803).
#[derive(Clone, Debug, PartialEq)]
pub struct VerifiedNotification {
    pub uuid: String,
    pub notification_type: String,
    pub subtype: Option<String>,
    pub signed_at: DateTime<Utc>,
    pub transaction: Option<VerifiedTransaction>,
    pub renewal: Option<RenewalState>,
}

/// Vérifie une preuve d'achat ou une notification signée.
#[async_trait]
pub trait Verifier: Send + Sync {
    async fn verify(
        &self,
        proof: &str,
        now: DateTime<Utc>,
    ) -> Result<VerifiedTransaction, AppError>;

    async fn verify_notification(&self, _payload: &str) -> Result<VerifiedNotification, AppError> {
        Err(AppError::InvalidRequest(
            "Notifications non vérifiables.".into(),
        ))
    }
}

/// Dev seulement : preuve `dev-subscription:<jours>`, 1 à 366 jours (essai : 7). Un abonnement neuf par preuve.
pub struct DevVerifier;

#[async_trait]
impl Verifier for DevVerifier {
    async fn verify(
        &self,
        proof: &str,
        now: DateTime<Utc>,
    ) -> Result<VerifiedTransaction, AppError> {
        let days = proof
            .strip_prefix("dev-subscription:")
            .and_then(|days| days.parse::<i64>().ok())
            .filter(|days| (1..=366).contains(days))
            .ok_or_else(|| AppError::InvalidRequest("Preuve d'achat invalide.".into()))?;
        let id = format!("dev-{}", Uuid::new_v4());
        Ok(VerifiedTransaction {
            original_transaction_id: id.clone(),
            transaction_id: id,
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
            store: "app_store",
        })
    }
}

/// Aucune vérification possible.
pub struct NoVerifier;

#[async_trait]
impl Verifier for NoVerifier {
    async fn verify(
        &self,
        _proof: &str,
        _now: DateTime<Utc>,
    ) -> Result<VerifiedTransaction, AppError> {
        Err(AppError::InvalidRequest(
            "Vérification d'achat indisponible.".into(),
        ))
    }
}

/// Transactions et notifications signées par Apple (spec 028 FR-2801) : chaîne `x5c` jusqu'aux racines
/// configurées, OID Apple, bundle, environnement ; bibliothèque `app-store-server-library`. En production, repli
/// sur le bac à sable : les achats de la revue App Store y sont faits.
pub struct AppStoreVerifier {
    /// Vérificateurs essayés dans l'ordre, avec leur environnement.
    verifiers: Vec<(SignedDataVerifier, &'static str)>,
}

impl AppStoreVerifier {
    /// `roots` : certificats racine DER (Apple Root CA G3 en production). `app_apple_id` exigé en production.
    pub fn new(
        roots: Vec<Vec<u8>>,
        production: bool,
        bundle_id: String,
        app_apple_id: Option<i64>,
    ) -> Result<Self, String> {
        let build = |environment| {
            SignedDataVerifier::new(
                roots.clone(),
                environment,
                bundle_id.clone(),
                app_apple_id,
                false,
            )
            .map_err(|error| format!("vérificateur App Store : {error}"))
        };
        let mut verifiers = vec![];
        if production {
            verifiers.push((build(Environment::Production)?, "production"));
        }
        verifiers.push((build(Environment::Sandbox)?, "sandbox"));
        Ok(Self { verifiers })
    }

    fn transaction(
        environment: &str,
        payload: JWSTransactionDecodedPayload,
    ) -> Result<VerifiedTransaction, AppError> {
        let invalid = || AppError::InvalidRequest("Transaction incomplète.".into());
        Ok(VerifiedTransaction {
            original_transaction_id: payload.original_transaction_id.ok_or_else(invalid)?,
            transaction_id: payload.transaction_id.ok_or_else(invalid)?,
            product_id: payload.product_id.ok_or_else(invalid)?,
            environment: environment.into(),
            first_purchase_at: payload.original_purchase_date,
            purchase_at: payload.purchase_date,
            expires_at: payload.expires_date,
            revoked_at: payload.revocation_date,
            offer_type: payload.offer_type.map(i64::from),
            offer_identifier: payload.offer_identifier,
            price_milli: payload.price,
            currency: payload.currency,
            app_account_token: payload.app_account_token,
            signed_at: payload.signed_date.ok_or_else(invalid)?,
            store: "app_store",
        })
    }

    fn renewal(payload: JWSRenewalInfoDecodedPayload) -> RenewalState {
        RenewalState {
            auto_renew: payload.auto_renew_status != Some(AutoRenewStatus::Off),
            billing_retry: payload.is_in_billing_retry_period.unwrap_or(false),
            grace_expires_at: payload.grace_period_expires_date,
        }
    }
}

fn rejected(error: impl std::fmt::Display) -> AppError {
    tracing::warn!(%error, "signature App Store refusée");
    AppError::InvalidRequest("Signature App Store invalide.".into())
}

/// Nom Apple d'une valeur sérialisée (`"DID_RENEW"`).
fn apple_name(value: &impl Serialize) -> Option<String> {
    serde_json::to_value(value)
        .ok()?
        .as_str()
        .map(str::to_owned)
}

#[async_trait]
impl Verifier for AppStoreVerifier {
    async fn verify(
        &self,
        proof: &str,
        _now: DateTime<Utc>,
    ) -> Result<VerifiedTransaction, AppError> {
        let mut last = None;
        for (verifier, environment) in &self.verifiers {
            match verifier.verify_and_decode_signed_transaction(proof) {
                Ok(payload) => return Self::transaction(environment, payload),
                Err(error) => last = Some(error),
            }
        }
        Err(last
            .map(rejected)
            .unwrap_or_else(|| rejected("aucun vérificateur")))
    }

    async fn verify_notification(&self, payload: &str) -> Result<VerifiedNotification, AppError> {
        let mut found = None;
        let mut last = None;
        for (verifier, environment) in &self.verifiers {
            match verifier.verify_and_decode_notification(payload) {
                Ok(decoded) => {
                    found = Some((verifier, *environment, decoded));
                    break;
                }
                Err(error) => last = Some(error),
            }
        }
        let Some((verifier, environment, decoded)) = found else {
            return Err(last
                .map(rejected)
                .unwrap_or_else(|| rejected("aucun vérificateur")));
        };
        let invalid = || AppError::InvalidRequest("Notification incomplète.".into());
        let data = decoded.data.as_ref();
        let transaction = data
            .and_then(|data| data.signed_transaction_info.as_deref())
            .map(|signed| {
                verifier
                    .verify_and_decode_signed_transaction(signed)
                    .map_err(rejected)
            })
            .transpose()?
            .map(|payload| Self::transaction(environment, payload))
            .transpose()?;
        let renewal = data
            .and_then(|data| data.signed_renewal_info.as_deref())
            .map(|signed| {
                verifier
                    .verify_and_decode_renewal_info(signed)
                    .map_err(rejected)
            })
            .transpose()?
            .map(Self::renewal);
        Ok(VerifiedNotification {
            uuid: decoded.notification_uuid.clone().ok_or_else(invalid)?,
            notification_type: decoded
                .notification_type
                .as_ref()
                .and_then(apple_name)
                .ok_or_else(invalid)?,
            subtype: decoded.subtype.as_ref().and_then(apple_name),
            signed_at: decoded.signed_date.ok_or_else(invalid)?,
            transaction,
            renewal,
        })
    }
}
