//! Pages du back-office (spec 028 US3, US4) : tableau de bord, abonnés, accès offerts, partenaires, rapport,
//! journal d'audit.

use axum::Router;
use axum::extract::{Form, Path, Query, State};
use axum::http::HeaderMap;
use axum::response::Response;
use axum::routing::{delete, get};
use chrono::{DateTime, Datelike, Duration, NaiveDate, TimeZone, Utc};
use sea_orm::{ConnectionTrait, QueryResult, TransactionTrait};
use serde::Deserialize;
use uuid::Uuid;

use super::views::{
    Audit, AuditRow, Dashboard, EventRow, GrantRow, GrantTable, Grants, InstallRow, Money,
    PartnerRow, PartnerTable, Partners, PlatformRow, Report, ReportRow, Subscriber, SubscriberRow,
    SubscriberRows, Subscribers,
};
use super::{AdminSession, audit, render, sql};
use crate::AppState;
use crate::error::AppError;
use crate::subscriptions;

const PAGE_SIZE: i64 = 50;
/// Abonnement donnant accès : non révoqué, expiration ou délai de grâce à venir.
const ACTIVE: &str = "s.revoked_at IS NULL AND GREATEST(s.expires_at, s.grace_expires_at) > now()";
const STATUS: &str = "CASE
    WHEN s.revoked_at IS NOT NULL THEN 'revoked'
    WHEN GREATEST(s.expires_at, s.grace_expires_at) IS NULL OR GREATEST(s.expires_at, s.grace_expires_at) <= now()
        THEN 'expired'
    WHEN s.expires_at <= now() OR s.billing_retry THEN 'grace'
    WHEN s.offer_type = 1 THEN 'trial'
    ELSE 'active' END";

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/admin/dashboard", get(dashboard))
        .route("/admin/subscribers", get(subscribers))
        .route("/admin/subscribers/{id}", get(subscriber))
        .route("/admin/grants", get(grants).post(create_grant))
        .route("/admin/grants/{install}", delete(delete_grant))
        .route("/admin/partners", get(partners).post(save_partner))
        .route("/admin/partners/{id}", delete(delete_partner))
        .route("/admin/report", get(report))
        .route("/admin/audit", get(audit_page))
}

type PageResult = Result<Response, AppError>;

/// Environnement affiché (FR-2805) : celui de `APPSTORE_ENVIRONMENT`, valeur contrôlée (jamais saisie).
fn environment(state: &AppState) -> &'static str {
    match state
        .admin
        .as_ref()
        .map(|admin| admin.config.environment.as_str())
    {
        Some("production") => "production",
        _ => "sandbox",
    }
}

fn date(value: Option<DateTime<Utc>>) -> String {
    value
        .map(|d| d.format("%d/%m/%Y %H:%M").to_string())
        .unwrap_or_else(|| "–".into())
}

fn short_date(value: Option<DateTime<Utc>>) -> String {
    value
        .map(|d| d.format("%d/%m/%Y").to_string())
        .unwrap_or_else(|| "–".into())
}

fn amount(milli: i64, currency: &str) -> String {
    format!("{:.2} {currency}", milli as f64 / 1000.0)
}

fn percent(rate: f64) -> String {
    format!("{:.0} %", rate * 100.0)
}

fn offer_label(offer_type: Option<i32>, identifier: Option<String>) -> String {
    let kind = match offer_type {
        Some(1) => "Essai",
        Some(2) => "Promo",
        Some(3) => "Code",
        Some(4) => "Reconquête",
        _ => return identifier.unwrap_or_default(),
    };
    identifier
        .map(|id| format!("{kind} · {id}"))
        .unwrap_or_else(|| kind.into())
}

fn status_label(status: &str) -> &'static str {
    match status {
        "revoked" => "Remboursé",
        "expired" => "Expiré",
        "grace" => "Paiement en échec",
        "trial" => "Essai",
        _ => "Actif",
    }
}

fn col<T: sea_orm::TryGetable>(row: &QueryResult, column: &str) -> Result<T, AppError> {
    row.try_get("", column).map_err(AppError::from)
}

async fn count(db: &impl ConnectionTrait, env: &str, condition: &str) -> Result<i64, AppError> {
    let row = db
        .query_one(sql(
            &format!("SELECT count(*) AS n FROM subscriptions s WHERE s.environment = '{env}' AND {condition}"),
            vec![],
        ))
        .await?
        .ok_or_else(|| AppError::Internal("count".into()))?;
    col(&row, "n")
}

/// Mois `AAAA-MM` (défaut : mois en cours) et ses bornes.
fn month_bounds(month: Option<&str>) -> (String, DateTime<Utc>, DateTime<Utc>) {
    let today = Utc::now().date_naive();
    let first = month
        .and_then(|m| NaiveDate::parse_from_str(&format!("{m}-01"), "%Y-%m-%d").ok())
        .unwrap_or_else(|| {
            NaiveDate::from_ymd_opt(today.year(), today.month(), 1).unwrap_or(today)
        });
    let next = if first.month() == 12 {
        NaiveDate::from_ymd_opt(first.year() + 1, 1, 1)
    } else {
        NaiveDate::from_ymd_opt(first.year(), first.month() + 1, 1)
    }
    .unwrap_or(first);
    let start = Utc.from_utc_datetime(&first.and_hms_opt(0, 0, 0).unwrap_or_default());
    let end = Utc.from_utc_datetime(&next.and_hms_opt(0, 0, 0).unwrap_or_default());
    (first.format("%Y-%m").to_string(), start, end)
}

/// Abonnés pris en compte dans un revenu.
enum Scope<'a> {
    All,
    /// Acquis par une des offres du partenaire.
    Partner(&'a [String]),
    /// Acquis sans offre de partenaire.
    Direct(&'a [String]),
}

/// Revenu du mois par devise (FR-2807) : paiements (abonnement, renouvellement, code), une fois par
/// transaction, moins les remboursements ; net de commission Apple, commission partenaire sur le net.
async fn revenue(
    db: &impl ConnectionTrait,
    env: &str,
    start: DateTime<Utc>,
    end: DateTime<Utc>,
    scope: Scope<'_>,
    apple_commission: f64,
    partner_rate: f64,
) -> Result<Vec<Money>, AppError> {
    let (mode, ids): (i32, Vec<String>) = match scope {
        Scope::All => (0, vec![]),
        Scope::Partner(ids) => (1, ids.to_vec()),
        Scope::Direct(ids) => (2, ids.to_vec()),
    };
    let rows = db
        .query_all(sql(
            &format!("WITH charges AS (
                -- Paiements et remboursements dédoublonnés séparément : un paiement remboursé le même mois fait 0.
                (SELECT DISTINCT ON (e.transaction_id) e.transaction_id, e.original_transaction_id, e.price_milli,
                    e.currency, 'CHARGE' AS notification_type
                FROM subscription_events e
                WHERE e.notification_type IN ('SUBSCRIBED', 'DID_RENEW', 'OFFER_REDEEMED')
                  AND e.price_milli IS NOT NULL AND e.currency IS NOT NULL AND e.transaction_id IS NOT NULL
                  AND e.signed_at >= $1 AND e.signed_at < $2
                ORDER BY e.transaction_id, e.signed_at)
                UNION ALL
                (SELECT DISTINCT ON (e.transaction_id) e.transaction_id, e.original_transaction_id, e.price_milli,
                    e.currency, 'REFUND' AS notification_type
                FROM subscription_events e
                WHERE e.notification_type = 'REFUND'
                  AND e.price_milli IS NOT NULL AND e.currency IS NOT NULL AND e.transaction_id IS NOT NULL
                  AND e.signed_at >= $1 AND e.signed_at < $2
                ORDER BY e.transaction_id, e.signed_at)
             )
             SELECT c.currency,
                sum(CASE WHEN c.notification_type = 'REFUND' THEN -c.price_milli ELSE c.price_milli END)::bigint AS milli,
                count(*) FILTER (WHERE c.notification_type <> 'REFUND' AND c.price_milli > 0) AS charges
             FROM charges c
             JOIN subscriptions s ON s.original_transaction_id = c.original_transaction_id
             WHERE s.environment = '{env}' AND CASE $3
                WHEN 0 THEN true
                WHEN 1 THEN s.acquisition_offer = ANY($4)
                ELSE s.acquisition_offer IS NULL OR NOT (s.acquisition_offer = ANY($4)) END
             GROUP BY c.currency ORDER BY c.currency"),
            vec![start.into(), end.into(), mode.into(), ids.into()],
        ))
        .await?;
    rows.iter()
        .map(|row| {
            let currency: String = col(row, "currency")?;
            let milli: i64 = col(row, "milli")?;
            let net = (milli as f64 * (1.0 - apple_commission)).round() as i64;
            Ok(Money {
                gross: amount(milli, &currency),
                net: amount(net, &currency),
                commission: amount((net as f64 * partner_rate).round() as i64, &currency),
                charges: col(row, "charges")?,
                currency,
            })
        })
        .collect()
}

fn event_row(row: &QueryResult) -> Result<EventRow, AppError> {
    let price: Option<i64> = col(row, "price_milli")?;
    let currency: Option<String> = col(row, "currency")?;
    Ok(EventRow {
        at: date(col(row, "signed_at")?),
        kind: col(row, "notification_type")?,
        subtype: col::<Option<String>>(row, "subtype")?.unwrap_or_default(),
        subscription: col::<Option<String>>(row, "original_transaction_id")?.unwrap_or_default(),
        offer: offer_label(col(row, "offer_type")?, col(row, "offer_identifier")?),
        price: price
            .zip(currency)
            .map(|(p, c)| amount(p, &c))
            .unwrap_or_default(),
    })
}

async fn dashboard(State(state): State<AppState>, session: AdminSession) -> PageResult {
    let db = &state.db;
    let env = environment(&state);
    let commission = state
        .admin
        .as_ref()
        .map_or(0.15, |admin| admin.config.apple_commission);
    let (month, start, end) = month_bounds(None);
    let events = db
        .query_all(sql(
            "SELECT * FROM subscription_events ORDER BY signed_at DESC LIMIT 10",
            vec![],
        ))
        .await?
        .iter()
        .map(event_row)
        .collect::<Result<_, _>>()?;
    Ok(render(&Dashboard {
        csrf: session.csrf,
        environment: if env == "production" { "Production".into() } else { "Bac à sable".into() },
        active: count(db, env, ACTIVE).await?,
        trial: count(db, env, &format!("{ACTIVE} AND s.offer_type = 1 AND s.expires_at > now()")).await?,
        grace: count(db, env, &format!("{ACTIVE} AND (s.expires_at <= now() OR s.billing_retry)")).await?,
        auto_renew_off: count(db, env, &format!("{ACTIVE} AND NOT s.auto_renew")).await?,
        new_30d: count(db, env, "s.first_purchase_at > now() - interval '30 days'").await?,
        lost_30d: count(db, env,
            "(s.revoked_at > now() - interval '30 days') OR (s.revoked_at IS NULL
                AND GREATEST(s.expires_at, s.grace_expires_at) BETWEEN now() - interval '30 days' AND now())",
        )
        .await?,
        platforms: platform_rows(db, env).await?,
        month,
        revenue: revenue(db, env, start, end, Scope::All, commission, 0.0).await?,
        commission_rate: percent(commission),
        events,
    }))
}

/// Boutique lisible.
fn store_label(store: &str) -> &'static str {
    if store == "google_play" {
        "Google Play"
    } else {
        "App Store"
    }
}

/// Installations et abonnés actifs par plateforme (spec 030) : iOS = App Store, Android = Google Play.
async fn platform_rows(db: &impl ConnectionTrait, env: &str) -> Result<Vec<PlatformRow>, AppError> {
    let mut rows = vec![];
    for (platform, store, label) in [
        ("ios", "app_store", "iOS"),
        ("android", "google_play", "Android"),
    ] {
        let installs = db
            .query_one(sql(
                "SELECT count(*) AS n, count(*) FILTER (WHERE created_at > now() - interval '30 days') AS recent
                 FROM installs WHERE platform = $1 AND revoked_at IS NULL",
                vec![platform.into()],
            ))
            .await?
            .ok_or(AppError::NotFound)?;
        rows.push(PlatformRow {
            label: label.into(),
            class: platform.into(),
            installs: col(&installs, "n")?,
            installs_30d: col(&installs, "recent")?,
            active: count(db, env, &format!("{ACTIVE} AND s.store = '{store}'")).await?,
        });
    }
    Ok(rows)
}

#[derive(Deserialize, Default)]
struct SubscriberFilter {
    #[serde(default)]
    status: String,
    #[serde(default)]
    store: String,
    #[serde(default)]
    q: String,
    #[serde(default)]
    page: i64,
}

fn subscriber_row(row: &QueryResult) -> Result<SubscriberRow, AppError> {
    let status: String = col(row, "status")?;
    let store: String = col(row, "store")?;
    Ok(SubscriberRow {
        id: col(row, "original_transaction_id")?,
        store: store_label(&store).into(),
        store_class: if store == "google_play" {
            "android"
        } else {
            "ios"
        }
        .into(),
        product: col(row, "product_id")?,
        status: status_label(&status).into(),
        status_class: status,
        offer: offer_label(col(row, "offer_type")?, col(row, "offer_identifier")?),
        until: short_date(col(row, "until")?),
        auto_renew: col(row, "auto_renew")?,
        installs: col(row, "installs")?,
        since: short_date(col(row, "first_purchase_at")?),
    })
}

const SUBSCRIBER_COLUMNS: &str = "s.*, GREATEST(s.expires_at, s.grace_expires_at) AS until,
    (SELECT count(*) FROM install_subscriptions l WHERE l.original_transaction_id = s.original_transaction_id)
        AS installs";

async fn subscribers(
    State(state): State<AppState>,
    session: AdminSession,
    headers: HeaderMap,
    Query(filter): Query<SubscriberFilter>,
) -> PageResult {
    let env = environment(&state);
    let condition = match filter.status.as_str() {
        "active" => ACTIVE.to_string(),
        "trial" => format!("{ACTIVE} AND s.offer_type = 1 AND s.expires_at > now()"),
        "grace" => format!("{ACTIVE} AND (s.expires_at <= now() OR s.billing_retry)"),
        "expired" => {
            "s.revoked_at IS NULL AND NOT (GREATEST(s.expires_at, s.grace_expires_at) > now())"
                .into()
        }
        "revoked" => "s.revoked_at IS NOT NULL".into(),
        _ => "true".into(),
    };
    let store = match filter.store.as_str() {
        "app_store" => "s.store = 'app_store'",
        "google_play" => "s.store = 'google_play'",
        _ => "true",
    };
    let condition = format!("({condition}) AND {store}");
    let page = filter.page.max(0);
    let rows = state
        .db
        .query_all(sql(
            &format!(
                "SELECT {SUBSCRIBER_COLUMNS}, {STATUS} AS status FROM subscriptions s
                 WHERE s.environment = '{env}' AND ({condition}) AND ($1 = '' OR s.original_transaction_id ILIKE '%' || $1 || '%')
                 ORDER BY s.updated_at DESC LIMIT $2 OFFSET $3"
            ),
            vec![filter.q.trim().into(), (PAGE_SIZE + 1).into(), (page * PAGE_SIZE).into()],
        ))
        .await?;
    let next_page = (rows.len() as i64 > PAGE_SIZE).then_some(page + 1);
    let rows = rows
        .iter()
        .take(PAGE_SIZE as usize)
        .map(subscriber_row)
        .collect::<Result<Vec<_>, _>>()?;
    if headers.contains_key("hx-request") {
        return Ok(render(&SubscriberRows { rows, next_page }));
    }
    Ok(render(&Subscribers {
        csrf: session.csrf,
        status: filter.status,
        store: filter.store,
        q: filter.q,
        rows,
        next_page,
    }))
}

async fn subscriber(
    State(state): State<AppState>,
    session: AdminSession,
    Path(id): Path<String>,
) -> PageResult {
    let db = &state.db;
    let row = db
        .query_one(sql(
            &format!("SELECT {SUBSCRIBER_COLUMNS}, {STATUS} AS status FROM subscriptions s WHERE s.original_transaction_id = $1"),
            vec![id.clone().into()],
        ))
        .await?
        .ok_or(AppError::NotFound)?;
    let installs = db
        .query_all(sql(
            "SELECT l.install_id, l.linked_at, i.entitlement, i.subscription_expires_at, i.platform,
                g.expires_at AS grant_until
             FROM install_subscriptions l JOIN installs i ON i.id = l.install_id
             LEFT JOIN install_grants g ON g.install_id = l.install_id
             WHERE l.original_transaction_id = $1 ORDER BY l.linked_at DESC",
            vec![id.clone().into()],
        ))
        .await?
        .iter()
        .map(|row| {
            let access: String = col(row, "entitlement")?;
            let until: Option<DateTime<Utc>> = col(row, "subscription_expires_at")?;
            let platform: String = col(row, "platform")?;
            Ok(InstallRow {
                id: col::<Uuid>(row, "install_id")?.to_string(),
                platform: if platform == "android" { "Android" } else { "iOS" }.into(),
                platform_class: platform,
                linked: date(col(row, "linked_at")?),
                access: if access == "subscribed" { format!("Jusqu'au {}", short_date(until)) } else { "Aucun".into() },
                grant: col::<Option<DateTime<Utc>>>(row, "grant_until")?
                    .map(|d| format!("Offert jusqu'au {}", short_date(Some(d))))
                    .unwrap_or_default(),
            })
        })
        .collect::<Result<_, AppError>>()?;
    let events = db
        .query_all(sql(
            "SELECT * FROM subscription_events WHERE original_transaction_id = $1 ORDER BY signed_at DESC LIMIT 200",
            vec![id.into()],
        ))
        .await?
        .iter()
        .map(event_row)
        .collect::<Result<_, _>>()?;
    let price: Option<i64> = col(&row, "price_milli")?;
    let currency: Option<String> = col(&row, "currency")?;
    Ok(render(&Subscriber {
        csrf: session.csrf,
        environment: col(&row, "environment")?,
        first_purchase: date(col(&row, "first_purchase_at")?),
        price: price
            .zip(currency)
            .map(|(p, c)| amount(p, &c))
            .unwrap_or_else(|| "–".into()),
        acquisition: col::<Option<String>>(&row, "acquisition_offer")?
            .unwrap_or_else(|| "Direct".into()),
        row: subscriber_row(&row)?,
        installs,
        events,
    }))
}

async fn grant_table(
    db: &impl ConnectionTrait,
    message: Option<String>,
) -> Result<GrantTable, AppError> {
    let rows = db
        .query_all(sql(
            "SELECT install_id, expires_at, reason FROM install_grants WHERE expires_at > now() ORDER BY expires_at",
            vec![],
        ))
        .await?
        .iter()
        .map(|row| {
            Ok(GrantRow {
                install: col::<Uuid>(row, "install_id")?.to_string(),
                until: short_date(col(row, "expires_at")?),
                reason: col(row, "reason")?,
            })
        })
        .collect::<Result<_, AppError>>()?;
    Ok(GrantTable { rows, message })
}

async fn grants(State(state): State<AppState>, session: AdminSession) -> PageResult {
    Ok(render(&Grants {
        csrf: session.csrf,
        table: grant_table(&state.db, None).await?,
    }))
}

#[derive(Deserialize)]
struct GrantForm {
    install: String,
    days: i64,
    reason: String,
}

async fn grant_error(state: &AppState, message: &str) -> PageResult {
    Ok(render(
        &grant_table(&state.db, Some(message.to_owned())).await?,
    ))
}

/// Accès offert (US3) : installation existante, 1 à 366 jours, droits recalculés, audit.
async fn create_grant(
    State(state): State<AppState>,
    _session: AdminSession,
    Form(form): Form<GrantForm>,
) -> PageResult {
    let Ok(install) = form.install.trim().parse::<Uuid>() else {
        return grant_error(&state, "Identifiant d'installation invalide.").await;
    };
    if !(1..=366).contains(&form.days) || form.reason.trim().is_empty() {
        return grant_error(&state, "Durée de 1 à 366 jours et raison obligatoires.").await;
    }
    let txn = state.db.begin().await?;
    let inserted = txn
        .execute(sql(
            "INSERT INTO install_grants (install_id, expires_at, reason)
             SELECT id, $2, $3 FROM installs WHERE id = $1
             ON CONFLICT (install_id) DO UPDATE SET expires_at = EXCLUDED.expires_at, reason = EXCLUDED.reason",
            vec![install.into(), (Utc::now() + Duration::days(form.days)).into(), form.reason.trim().into()],
        ))
        .await?
        .rows_affected();
    if inserted == 0 {
        txn.rollback().await?;
        return grant_error(&state, "Installation inconnue.").await;
    }
    subscriptions::refresh(&txn, &[install]).await?;
    audit(
        &txn,
        "accès offert",
        Some(format!(
            "{install} · {} j · {}",
            form.days,
            form.reason.trim()
        )),
    )
    .await?;
    txn.commit().await?;
    Ok(render(
        &grant_table(&state.db, Some("Accès offert.".into())).await?,
    ))
}

async fn delete_grant(
    State(state): State<AppState>,
    _session: AdminSession,
    Path(install): Path<Uuid>,
) -> PageResult {
    let txn = state.db.begin().await?;
    txn.execute(sql(
        "DELETE FROM install_grants WHERE install_id = $1",
        vec![install.into()],
    ))
    .await?;
    subscriptions::refresh(&txn, &[install]).await?;
    audit(&txn, "accès retiré", Some(install.to_string())).await?;
    txn.commit().await?;
    Ok(render(
        &grant_table(&state.db, Some("Accès retiré.".into())).await?,
    ))
}

struct PartnerRecord {
    id: Uuid,
    name: String,
    offers: Vec<String>,
    rate: f64,
}

async fn partner_records(db: &impl ConnectionTrait) -> Result<Vec<PartnerRecord>, AppError> {
    db.query_all(sql(
        "SELECT id, name, offer_identifiers, commission_rate FROM partners ORDER BY name",
        vec![],
    ))
    .await?
    .iter()
    .map(|row| {
        Ok(PartnerRecord {
            id: col(row, "id")?,
            name: col(row, "name")?,
            offers: col(row, "offer_identifiers")?,
            rate: col(row, "commission_rate")?,
        })
    })
    .collect()
}

async fn partner_table(
    db: &impl ConnectionTrait,
    message: Option<String>,
) -> Result<PartnerTable, AppError> {
    let rows = partner_records(db)
        .await?
        .into_iter()
        .map(|p| PartnerRow {
            id: p.id.to_string(),
            name: p.name,
            offers: p.offers.join(", "),
            rate: format!("{}", p.rate * 100.0),
        })
        .collect();
    Ok(PartnerTable { rows, message })
}

async fn partners(State(state): State<AppState>, session: AdminSession) -> PageResult {
    Ok(render(&Partners {
        csrf: session.csrf,
        table: partner_table(&state.db, None).await?,
    }))
}

#[derive(Deserialize)]
struct PartnerForm {
    #[serde(default)]
    id: String,
    name: String,
    offers: String,
    /// Pourcentage, 0 à 100.
    rate: f64,
}

/// Partenaire créé ou modifié (FR-2808) : nom, identifiants d'offre séparés par des virgules, taux en %.
async fn save_partner(
    State(state): State<AppState>,
    _session: AdminSession,
    Form(form): Form<PartnerForm>,
) -> PageResult {
    let offers: Vec<String> = form
        .offers
        .split(',')
        .map(str::trim)
        .filter(|o| !o.is_empty())
        .map(str::to_owned)
        .collect();
    let name = form.name.trim().to_owned();
    if name.is_empty() || offers.is_empty() || !(0.0..=100.0).contains(&form.rate) {
        return Ok(render(
            &partner_table(
                &state.db,
                Some("Nom, au moins une offre et taux de 0 à 100 % obligatoires.".into()),
            )
            .await?,
        ));
    }
    let id = form.id.trim().parse::<Uuid>().ok();
    let txn = state.db.begin().await?;
    let result = txn
        .execute(sql(
            "INSERT INTO partners (id, name, offer_identifiers, commission_rate) VALUES ($1, $2, $3, $4)
             ON CONFLICT (id) DO UPDATE SET name = EXCLUDED.name, offer_identifiers = EXCLUDED.offer_identifiers,
                commission_rate = EXCLUDED.commission_rate",
            vec![id.unwrap_or_else(Uuid::new_v4).into(), name.clone().into(), offers.clone().into(), (form.rate / 100.0).into()],
        ))
        .await;
    if result.is_err() {
        txn.rollback().await?;
        return Ok(render(
            &partner_table(&state.db, Some(format!("« {name} » existe déjà."))).await?,
        ));
    }
    let action = if id.is_some() {
        "partenaire modifié"
    } else {
        "partenaire créé"
    };
    audit(
        &txn,
        action,
        Some(format!("{name} · {} · {} %", offers.join(", "), form.rate)),
    )
    .await?;
    txn.commit().await?;
    Ok(render(
        &partner_table(&state.db, Some(format!("« {name} » enregistré."))).await?,
    ))
}

async fn delete_partner(
    State(state): State<AppState>,
    _session: AdminSession,
    Path(id): Path<Uuid>,
) -> PageResult {
    let txn = state.db.begin().await?;
    let row = txn
        .query_one(sql(
            "DELETE FROM partners WHERE id = $1 RETURNING name",
            vec![id.into()],
        ))
        .await?;
    if let Some(row) = row {
        audit(
            &txn,
            "partenaire supprimé",
            Some(col::<String>(&row, "name")?),
        )
        .await?;
    }
    txn.commit().await?;
    Ok(render(
        &partner_table(&state.db, Some("Partenaire supprimé.".into())).await?,
    ))
}

#[derive(Deserialize)]
struct MonthQuery {
    month: Option<String>,
}

/// Rapport mensuel par partenaire et « direct » (US4).
async fn report(
    State(state): State<AppState>,
    session: AdminSession,
    Query(query): Query<MonthQuery>,
) -> PageResult {
    let db = &state.db;
    let env = environment(&state);
    let commission = state
        .admin
        .as_ref()
        .map_or(0.15, |admin| admin.config.apple_commission);
    let (month, start, end) = month_bounds(query.month.as_deref());
    let partners = partner_records(db).await?;
    let all_offers: Vec<String> = partners.iter().flat_map(|p| p.offers.clone()).collect();
    let mut rows = vec![];
    for partner in &partners {
        let redemptions = db
            .query_one(sql(
                &format!("SELECT count(DISTINCT e.original_transaction_id) AS n FROM subscription_events e
                 JOIN subscriptions s ON s.original_transaction_id = e.original_transaction_id
                 WHERE s.environment = '{env}' AND e.notification_type IN ('SUBSCRIBED', 'OFFER_REDEEMED')
                   AND e.offer_type = 3 AND e.offer_identifier = ANY($1) AND e.signed_at >= $2 AND e.signed_at < $3"),
                vec![partner.offers.clone().into(), start.into(), end.into()],
            ))
            .await?
            .map(|row| col::<i64>(&row, "n"))
            .transpose()?
            .unwrap_or(0);
        let active = db
            .query_one(sql(
                &format!("SELECT count(*) AS n FROM subscriptions s WHERE s.environment = '{env}' AND s.acquisition_offer = ANY($1) AND {ACTIVE}"),
                vec![partner.offers.clone().into()],
            ))
            .await?
            .map(|row| col::<i64>(&row, "n"))
            .transpose()?
            .unwrap_or(0);
        rows.push(ReportRow {
            name: partner.name.clone(),
            offers: partner.offers.join(", "),
            rate: percent(partner.rate),
            redemptions,
            active,
            money: revenue(
                db,
                env,
                start,
                end,
                Scope::Partner(&partner.offers),
                commission,
                partner.rate,
            )
            .await?,
        });
    }
    let direct_active = db
        .query_one(sql(
            &format!(
                "SELECT count(*) AS n FROM subscriptions s WHERE s.environment = '{env}'
                 AND (s.acquisition_offer IS NULL OR NOT (s.acquisition_offer = ANY($1))) AND {ACTIVE}"
            ),
            vec![all_offers.clone().into()],
        ))
        .await?
        .map(|row| col::<i64>(&row, "n"))
        .transpose()?
        .unwrap_or(0);
    rows.push(ReportRow {
        name: "Direct".into(),
        offers: "–".into(),
        rate: "–".into(),
        redemptions: 0,
        active: direct_active,
        money: revenue(
            db,
            env,
            start,
            end,
            Scope::Direct(&all_offers),
            commission,
            0.0,
        )
        .await?,
    });
    Ok(render(&Report {
        csrf: session.csrf,
        month,
        rows,
        commission_rate: percent(commission),
    }))
}

#[derive(Deserialize)]
struct AuditQuery {
    vue: Option<String>,
}

/// Journal (FR-2809) : actions d'un côté, échecs de connexion de l'autre (un afflux d'échecs ne cache rien).
async fn audit_page(
    State(state): State<AppState>,
    session: AdminSession,
    Query(query): Query<AuditQuery>,
) -> PageResult {
    let failures = query.vue.as_deref() == Some("echecs");
    let rows = state
        .db
        .query_all(sql(
            &format!(
                "SELECT at, action, target, client FROM admin_audit
                 WHERE {}(action LIKE 'connexion refusée%' OR action LIKE 'connexion bloquée%')
                 ORDER BY at DESC LIMIT 200",
                if failures { "" } else { "NOT " }
            ),
            vec![],
        ))
        .await?
        .iter()
        .map(|row| {
            Ok(AuditRow {
                at: date(col(row, "at")?),
                action: col(row, "action")?,
                target: col::<Option<String>>(row, "target")?.unwrap_or_default(),
                client: col::<Option<String>>(row, "client")?.unwrap_or_default(),
            })
        })
        .collect::<Result<_, AppError>>()?;
    Ok(render(&Audit {
        csrf: session.csrf,
        rows,
        failures,
    }))
}
