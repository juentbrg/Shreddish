//! Abonnements App Store et Google Play (spec 028, 030) : enregistrement ordonné par date signée, liaisons aux installations,
//! reflet des droits dans `installs` (FR-2804), notifications idempotentes (FR-2803).

use chrono::{DateTime, Utc};
use sea_orm::{ConnectionTrait, DatabaseConnection, DbBackend, Statement, TransactionTrait, Value};
use uuid::Uuid;

use crate::entitlement::{RenewalState, VerifiedNotification, VerifiedTransaction};
use crate::error::AppError;

/// Installations au plus par abonnement (appareils d'un foyer, FR-2802).
pub const MAX_INSTALLS: i64 = 5;
/// Événements gardés (FR-2805).
pub const EVENT_RETENTION: &str = "25 months";

fn statement(sql: &str, values: Vec<Value>) -> Statement {
    Statement::from_sql_and_values(DbBackend::Postgres, sql, values)
}

/// Écrit l'état de l'abonnement s'il est plus récent que celui enregistré ; `renewal` absent : état de
/// renouvellement inchangé. Renvoie vrai si l'état a été écrit.
pub async fn upsert(
    db: &impl ConnectionTrait,
    tx: &VerifiedTransaction,
    renewal: Option<&RenewalState>,
) -> Result<bool, AppError> {
    let result = db
        .execute(statement(
            "INSERT INTO subscriptions (original_transaction_id, environment, product_id, last_transaction_id,
                first_purchase_at, purchase_at, expires_at, grace_expires_at, revoked_at, billing_retry, auto_renew,
                offer_type, offer_identifier, price_milli, currency, last_signed_at, acquisition_offer, store)
             VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, COALESCE($10, false), COALESCE($11, true), $12, $13, $14,
                $15, $16, $13, $18)
             ON CONFLICT (original_transaction_id) DO UPDATE SET
                -- Champs de la transaction : seulement si elle n'est pas plus ancienne que celle enregistrée
                -- (remboursement d'une période passée signé après un renouvellement).
                product_id = CASE WHEN (subscriptions.purchase_at IS NULL OR EXCLUDED.purchase_at IS NULL OR EXCLUDED.purchase_at >= subscriptions.purchase_at) THEN EXCLUDED.product_id ELSE subscriptions.product_id END,
                last_transaction_id = CASE WHEN (subscriptions.purchase_at IS NULL OR EXCLUDED.purchase_at IS NULL OR EXCLUDED.purchase_at >= subscriptions.purchase_at) THEN EXCLUDED.last_transaction_id
                    ELSE subscriptions.last_transaction_id END,
                first_purchase_at = COALESCE(subscriptions.first_purchase_at, EXCLUDED.first_purchase_at),
                purchase_at = CASE WHEN (subscriptions.purchase_at IS NULL OR EXCLUDED.purchase_at IS NULL OR EXCLUDED.purchase_at >= subscriptions.purchase_at) THEN EXCLUDED.purchase_at ELSE subscriptions.purchase_at END,
                expires_at = CASE WHEN (subscriptions.purchase_at IS NULL OR EXCLUDED.purchase_at IS NULL OR EXCLUDED.purchase_at >= subscriptions.purchase_at) THEN EXCLUDED.expires_at ELSE subscriptions.expires_at END,
                revoked_at = CASE WHEN (subscriptions.purchase_at IS NULL OR EXCLUDED.purchase_at IS NULL OR EXCLUDED.purchase_at >= subscriptions.purchase_at) THEN EXCLUDED.revoked_at ELSE subscriptions.revoked_at END,
                offer_type = CASE WHEN (subscriptions.purchase_at IS NULL OR EXCLUDED.purchase_at IS NULL OR EXCLUDED.purchase_at >= subscriptions.purchase_at) THEN EXCLUDED.offer_type ELSE subscriptions.offer_type END,
                offer_identifier = CASE WHEN (subscriptions.purchase_at IS NULL OR EXCLUDED.purchase_at IS NULL OR EXCLUDED.purchase_at >= subscriptions.purchase_at) THEN EXCLUDED.offer_identifier
                    ELSE subscriptions.offer_identifier END,
                price_milli = CASE WHEN (subscriptions.purchase_at IS NULL OR EXCLUDED.purchase_at IS NULL OR EXCLUDED.purchase_at >= subscriptions.purchase_at) THEN EXCLUDED.price_milli ELSE subscriptions.price_milli END,
                currency = CASE WHEN (subscriptions.purchase_at IS NULL OR EXCLUDED.purchase_at IS NULL OR EXCLUDED.purchase_at >= subscriptions.purchase_at) THEN EXCLUDED.currency ELSE subscriptions.currency END,
                acquisition_offer = COALESCE(subscriptions.acquisition_offer, EXCLUDED.offer_identifier),
                grace_expires_at = CASE WHEN $17 THEN EXCLUDED.grace_expires_at ELSE subscriptions.grace_expires_at END,
                billing_retry = COALESCE($10, subscriptions.billing_retry),
                auto_renew = COALESCE($11, subscriptions.auto_renew),
                last_signed_at = EXCLUDED.last_signed_at,
                updated_at = now()
             WHERE subscriptions.last_signed_at < EXCLUDED.last_signed_at",
            vec![
                tx.original_transaction_id.clone().into(),
                tx.environment.clone().into(),
                tx.product_id.clone().into(),
                tx.transaction_id.clone().into(),
                tx.first_purchase_at.into(),
                tx.purchase_at.into(),
                tx.expires_at.into(),
                renewal.and_then(|r| r.grace_expires_at).into(),
                tx.revoked_at.into(),
                renewal.map(|r| r.billing_retry).into(),
                renewal.map(|r| r.auto_renew).into(),
                tx.offer_type.map(|t| t as i32).into(),
                tx.offer_identifier.clone().into(),
                tx.price_milli.into(),
                tx.currency.clone().into(),
                tx.signed_at.into(),
                renewal.is_some().into(),
                tx.store.into(),
            ],
        ))
        .await?;
    Ok(result.rows_affected() > 0)
}

/// Lie l'installation à l'abonnement (elle quitte l'ancien) ; au-delà de [`MAX_INSTALLS`], les liaisons les
/// plus anciennes sont retirées. Renvoie les installations dont le droit est à recalculer.
pub async fn link(
    db: &impl ConnectionTrait,
    install_id: Uuid,
    original_transaction_id: &str,
) -> Result<Vec<Uuid>, AppError> {
    db.execute(statement(
        "INSERT INTO install_subscriptions (install_id, original_transaction_id) VALUES ($1, $2)
         ON CONFLICT (install_id) DO UPDATE SET original_transaction_id = EXCLUDED.original_transaction_id,
            linked_at = now()",
        vec![install_id.into(), original_transaction_id.into()],
    ))
    .await?;
    let removed = db
        .query_all(statement(
            "DELETE FROM install_subscriptions WHERE install_id IN (
                SELECT install_id FROM install_subscriptions WHERE original_transaction_id = $1
                ORDER BY linked_at DESC, install_id OFFSET $2)
             RETURNING install_id",
            vec![original_transaction_id.into(), MAX_INSTALLS.into()],
        ))
        .await?;
    let mut ids = vec![install_id];
    for row in removed {
        ids.push(row.try_get("", "install_id")?);
    }
    Ok(ids)
}

/// Recalcule le reflet des droits (FR-2804) : abonné jusqu'à la plus tardive des dates entre l'expiration de
/// l'abonnement lié (délai de grâce compris, sauf révocation) et l'accès offert.
pub async fn refresh(db: &impl ConnectionTrait, installs: &[Uuid]) -> Result<(), AppError> {
    if installs.is_empty() {
        return Ok(());
    }
    db.execute(statement(
        "UPDATE installs i SET
            entitlement = CASE WHEN e.until > now() THEN 'subscribed' ELSE 'none' END,
            subscription_expires_at = e.until
         FROM (
            SELECT i2.id, GREATEST(
                CASE WHEN s.revoked_at IS NULL THEN GREATEST(s.expires_at, s.grace_expires_at) END,
                g.expires_at) AS until
            FROM installs i2
            LEFT JOIN install_subscriptions l ON l.install_id = i2.id
            LEFT JOIN subscriptions s ON s.original_transaction_id = l.original_transaction_id
            LEFT JOIN install_grants g ON g.install_id = i2.id
            WHERE i2.id = ANY($1)
         ) e
         WHERE i.id = e.id",
        vec![installs.to_vec().into()],
    ))
    .await?;
    Ok(())
}

/// Installations liées à un abonnement.
pub async fn linked_installs(
    db: &impl ConnectionTrait,
    original_transaction_id: &str,
) -> Result<Vec<Uuid>, AppError> {
    let rows = db
        .query_all(statement(
            "SELECT install_id FROM install_subscriptions WHERE original_transaction_id = $1",
            vec![original_transaction_id.into()],
        ))
        .await?;
    rows.iter()
        .map(|row| row.try_get("", "install_id").map_err(AppError::from))
        .collect()
}

/// Preuve d'achat d'une installation (FR-2802) : abonnement enregistré, installation liée, droits recalculés.
/// Renvoie l'expiration effective de l'installation.
pub async fn apply_proof(
    db: &DatabaseConnection,
    install_id: Uuid,
    tx: &VerifiedTransaction,
    renewal: Option<&RenewalState>,
) -> Result<Option<DateTime<Utc>>, AppError> {
    // `appAccountToken` (installation de l'achat) n'est pas comparé : Apple le garde pour les renouvellements et
    // les restaurations, un autre appareil du foyer en présente donc un différent. Le plafond limite le partage.
    let txn = db.begin().await?;
    upsert(&txn, tx, renewal).await?;
    let touched = link(&txn, install_id, &tx.original_transaction_id).await?;
    refresh(&txn, &touched).await?;
    let row = txn
        .query_one(statement(
            "SELECT entitlement, subscription_expires_at FROM installs WHERE id = $1",
            vec![install_id.into()],
        ))
        .await?
        .ok_or(AppError::Unauthenticated)?;
    txn.commit().await?;
    let subscribed = row.try_get::<String>("", "entitlement")? == "subscribed";
    Ok(if subscribed {
        row.try_get("", "subscription_expires_at")?
    } else {
        None
    })
}

/// Notification App Store (FR-2803) : enregistrée une seule fois ; état appliqué au premier enregistrement,
/// s'il est plus récent. Renvoie vrai si la notification était nouvelle.
pub async fn record_notification(
    db: &DatabaseConnection,
    notification: &VerifiedNotification,
) -> Result<bool, AppError> {
    let txn = db.begin().await?;
    let tx = notification.transaction.as_ref();
    let inserted = txn
        .execute(statement(
            "INSERT INTO subscription_events (notification_uuid, original_transaction_id, notification_type, subtype,
                signed_at, transaction_id, offer_type, offer_identifier, price_milli, currency)
             VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10)
             ON CONFLICT (notification_uuid) DO NOTHING",
            vec![
                notification.uuid.clone().into(),
                tx.map(|t| t.original_transaction_id.clone()).into(),
                notification.notification_type.clone().into(),
                notification.subtype.clone().into(),
                notification.signed_at.into(),
                tx.map(|t| t.transaction_id.clone()).into(),
                tx.and_then(|t| t.offer_type).map(|t| t as i32).into(),
                tx.and_then(|t| t.offer_identifier.clone()).into(),
                tx.and_then(|t| t.price_milli).into(),
                tx.and_then(|t| t.currency.clone()).into(),
            ],
        ))
        .await?
        .rows_affected()
        > 0;
    if inserted && let Some(tx) = tx {
        // Date de l'état : celle de la notification, plus récente que la transaction qu'elle porte.
        let mut state = tx.clone();
        state.signed_at = notification.signed_at.max(tx.signed_at);
        if upsert(&txn, &state, notification.renewal.as_ref()).await? {
            let installs = linked_installs(&txn, &tx.original_transaction_id).await?;
            refresh(&txn, &installs).await?;
        }
    }
    txn.execute(statement(
        &format!("DELETE FROM subscription_events WHERE received_at < now() - interval '{EVENT_RETENTION}'"),
        vec![],
    ))
    .await?;
    txn.commit().await?;
    Ok(inserted)
}
