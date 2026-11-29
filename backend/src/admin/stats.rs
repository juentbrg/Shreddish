//! Page Statistiques (spec 028) : MRR, ARR, abonnés payants, churn, remboursements, conversion des essais,
//! sur 12 mois. Estimations à partir des événements App Store : chaque paiement couvre sa période (déduite de
//! la durée de l'abonnement), un paiement remboursé ne couvre rien.

use askama::Template;
use axum::Router;
use axum::extract::State;
use axum::routing::get;
use chrono::{DateTime, Datelike, Utc};
use sea_orm::{ConnectionTrait, QueryResult};

use super::charts::{self, Series};
use super::{AdminSession, render, sql};
use crate::AppState;
use crate::error::AppError;

pub fn router() -> Router<AppState> {
    Router::new().route("/admin/stats", get(stats))
}

const MONTHS: [&str; 12] = [
    "janv.", "févr.", "mars", "avr.", "mai", "juin", "juil.", "août", "sept.", "oct.", "nov.",
    "déc.",
];

/// Abonnements et périodes couvertes par chaque paiement (en mois : 0,25 semaine, 1, 3, 12), essai gratuit
/// d'introduction : 7 jours.
const COVER: &str = "subs AS (
        SELECT original_transaction_id AS id, first_purchase_at, product_id, acquisition_offer,
            CASE WHEN expires_at - purchase_at > interval '300 days' THEN 12.0
                 WHEN expires_at - purchase_at > interval '80 days' THEN 3.0
                 WHEN expires_at - purchase_at > interval '20 days' THEN 1.0
                 ELSE 0.25 END AS period
        FROM subscriptions WHERE environment = '{env}'),
    refunded AS (
        SELECT DISTINCT transaction_id FROM subscription_events
        WHERE notification_type = 'REFUND' AND transaction_id IS NOT NULL),
    cover AS (
        SELECT DISTINCT ON (e.transaction_id) e.original_transaction_id AS id, e.signed_at AS start,
            CASE WHEN e.offer_type = 1 AND COALESCE(e.price_milli, 0) = 0 THEN e.signed_at + interval '7 days'
                 ELSE e.signed_at + make_interval(days => (s.period * 30.44)::int) END AS stop,
            COALESCE(e.price_milli, 0) AS price, e.currency, s.period, e.offer_type
        FROM subscription_events e JOIN subs s ON s.id = e.original_transaction_id
        WHERE e.notification_type IN ('SUBSCRIBED', 'DID_RENEW', 'OFFER_REDEEMED') AND e.transaction_id IS NOT NULL
          AND e.transaction_id NOT IN (SELECT transaction_id FROM refunded)
        ORDER BY e.transaction_id, e.signed_at)";

struct Month {
    label: String,
    mrr: i64,
    active: i64,
    paying: i64,
    start_active: i64,
    lost: i64,
    new: i64,
    refunds: i64,
    charges: i64,
    trials: i64,
    converted: i64,
}

impl Month {
    fn churn(&self) -> f64 {
        if self.start_active > 0 {
            self.lost as f64 / self.start_active as f64
        } else {
            0.0
        }
    }

    fn refund_rate(&self) -> f64 {
        if self.charges > 0 {
            self.refunds as f64 / self.charges as f64
        } else {
            0.0
        }
    }
}

pub struct Tile {
    pub label: &'static str,
    pub value: String,
    pub hint: String,
    pub icon: &'static str,
    pub class: &'static str,
}

pub struct MonthRow {
    pub label: String,
    pub mrr: String,
    pub paying: i64,
    pub new: i64,
    pub lost: i64,
    pub churn: String,
    pub refunds: String,
    pub trials: String,
}

pub struct Breakdown {
    pub name: String,
    pub subscribers: i64,
    pub share: String,
    pub mrr: String,
}

#[derive(Template)]
#[template(path = "admin/stats.html")]
pub struct Stats {
    pub csrf: String,
    pub environment: String,
    pub currency: String,
    pub tiles: Vec<Tile>,
    pub mrr_chart: String,
    pub flow_chart: String,
    pub rates_chart: String,
    pub trials_chart: String,
    pub months: Vec<MonthRow>,
    pub products: Vec<Breakdown>,
    pub sources: Vec<Breakdown>,
    pub signals: Vec<Tile>,
}

fn col<T: sea_orm::TryGetable>(row: &QueryResult, column: &str) -> Result<T, AppError> {
    row.try_get("", column).map_err(AppError::from)
}

fn symbol(currency: &str) -> &str {
    match currency {
        "EUR" => "€",
        "USD" => "$",
        "GBP" => "£",
        other => other,
    }
}

/// Montant lisible : « 4,61 € », « 359 € », « 4,3 k€ ».
fn money(milli: f64, currency: &str) -> String {
    let value = milli / 1000.0;
    let text = if value >= 1000.0 {
        format!("{:.1} k", value / 1000.0)
    } else if value >= 100.0 {
        format!("{value:.0} ")
    } else {
        format!("{value:.2} ")
    };
    format!("{}{}", text.replace('.', ","), symbol(currency))
}

/// Graduation d'axe : entier, sans décimales.
fn money_axis(milli: f64, currency: &str) -> String {
    let value = milli / 1000.0;
    if value >= 1000.0 {
        format!(
            "{} k{}",
            format!("{:.1}", value / 1000.0)
                .replace(".0", "")
                .replace('.', ","),
            symbol(currency)
        )
    } else {
        format!("{value:.0} {}", symbol(currency))
    }
}

fn percent(rate: f64) -> String {
    format!("{:.1} %", rate * 100.0).replace('.', ",")
}

async fn main_currency(db: &impl ConnectionTrait, env: &str) -> Result<String, AppError> {
    let row = db
        .query_one(sql(
            &format!(
                "WITH {} SELECT currency FROM cover WHERE price > 0 AND currency IS NOT NULL
                      GROUP BY currency ORDER BY count(*) DESC LIMIT 1",
                COVER.replace("{env}", env)
            ),
            vec![],
        ))
        .await?;
    Ok(row
        .map(|row| col::<String>(&row, "currency"))
        .transpose()?
        .unwrap_or_else(|| "EUR".into()))
}

async fn months(
    db: &impl ConnectionTrait,
    env: &str,
    currency: &str,
) -> Result<Vec<Month>, AppError> {
    let rows = db
        .query_all(sql(
            &format!(
                "WITH {},
                 months AS (
                    SELECT m, LEAST(m + interval '1 month', now()) AS point
                    FROM generate_series(date_trunc('month', now()) - interval '11 months', date_trunc('month', now()),
                        interval '1 month') AS m)
                 SELECT m,
                    (SELECT count(DISTINCT id) FROM cover c WHERE c.start <= point AND point < c.stop) AS active,
                    (SELECT count(DISTINCT id) FROM cover c WHERE c.price > 0 AND c.start <= point AND point < c.stop)
                        AS paying,
                    (SELECT COALESCE(sum(c.price / c.period), 0)::bigint FROM cover c
                        WHERE c.price > 0 AND c.currency = $1 AND c.start <= point AND point < c.stop) AS mrr,
                    (SELECT count(DISTINCT id) FROM cover c WHERE c.start <= m AND m < c.stop) AS start_active,
                    (SELECT count(DISTINCT a.id) FROM cover a WHERE a.start <= m AND m < a.stop
                        AND NOT EXISTS (SELECT 1 FROM cover b WHERE b.id = a.id AND b.start <= point AND point < b.stop))
                        AS lost,
                    (SELECT count(*) FROM subs WHERE first_purchase_at >= m AND first_purchase_at < m + interval '1 month')
                        AS new,
                    (SELECT count(*) FROM subscription_events e JOIN subs s ON s.id = e.original_transaction_id
                        WHERE e.notification_type = 'REFUND' AND e.signed_at >= m AND e.signed_at < point) AS refunds,
                    (SELECT count(*) FROM cover c WHERE c.price > 0 AND c.start >= m AND c.start < point) AS charges,
                    (SELECT count(*) FROM cover c WHERE c.offer_type = 1 AND c.price = 0 AND c.start >= m AND c.start < point)
                        AS trials,
                    (SELECT count(*) FROM cover c WHERE c.offer_type = 1 AND c.price = 0 AND c.start >= m AND c.start < point
                        AND EXISTS (SELECT 1 FROM cover d WHERE d.id = c.id AND d.price > 0 AND d.start > c.start))
                        AS converted
                 FROM months ORDER BY m",
                COVER.replace("{env}", env)
            ),
            vec![currency.into()],
        ))
        .await?;
    rows.iter()
        .map(|row| {
            let m: DateTime<Utc> = col(row, "m")?;
            let label = format!("{} {}", MONTHS[m.month0() as usize], m.format("%y"));
            Ok(Month {
                label,
                mrr: col(row, "mrr")?,
                active: col(row, "active")?,
                paying: col(row, "paying")?,
                start_active: col(row, "start_active")?,
                lost: col(row, "lost")?,
                new: col(row, "new")?,
                refunds: col(row, "refunds")?,
                charges: col(row, "charges")?,
                trials: col(row, "trials")?,
                converted: col(row, "converted")?,
            })
        })
        .collect()
}

/// Répartition des abonnés payants actifs : par produit, par source d'acquisition (partenaire ou direct).
async fn breakdowns(
    db: &impl ConnectionTrait,
    env: &str,
    currency: &str,
) -> Result<(Vec<Breakdown>, Vec<Breakdown>), AppError> {
    let query = |group: &str| {
        format!(
            "WITH {}, live AS (
                SELECT DISTINCT ON (c.id) c.id, c.price, c.period, c.currency FROM cover c
                WHERE c.price > 0 AND c.start <= now() AND now() < c.stop ORDER BY c.id, c.start DESC)
             SELECT {group} AS name, count(*) AS n,
                COALESCE(sum(l.price / l.period) FILTER (WHERE l.currency = $1), 0)::bigint AS mrr
             FROM live l JOIN subs s ON s.id = l.id
             LEFT JOIN partners p ON s.acquisition_offer = ANY(p.offer_identifiers)
             GROUP BY 1 ORDER BY n DESC",
            COVER.replace("{env}", env)
        )
    };
    let mut result = vec![];
    for group in [
        "s.product_id",
        "COALESCE(p.name, CASE WHEN s.acquisition_offer IS NULL THEN 'Direct' ELSE 'Offre ' || s.acquisition_offer END)",
    ] {
        let rows = db
            .query_all(sql(&query(group), vec![currency.into()]))
            .await?;
        let total: i64 = rows
            .iter()
            .map(|row| col::<i64>(row, "n"))
            .sum::<Result<i64, _>>()?;
        result.push(
            rows.iter()
                .map(|row| {
                    let n: i64 = col(row, "n")?;
                    Ok(Breakdown {
                        name: col(row, "name")?,
                        subscribers: n,
                        share: percent(if total > 0 {
                            n as f64 / total as f64
                        } else {
                            0.0
                        }),
                        mrr: money(col::<i64>(row, "mrr")? as f64, currency),
                    })
                })
                .collect::<Result<Vec<_>, AppError>>()?,
        );
    }
    let sources = result.pop().unwrap_or_default();
    let products = result.pop().unwrap_or_default();
    Ok((products, sources))
}

async fn count(db: &impl ConnectionTrait, env: &str, condition: &str) -> Result<i64, AppError> {
    let row = db
        .query_one(sql(
            &format!(
                "SELECT count(*) AS n FROM subscriptions s WHERE s.environment = '{env}'
                 AND s.revoked_at IS NULL AND GREATEST(s.expires_at, s.grace_expires_at) > now() AND {condition}"
            ),
            vec![],
        ))
        .await?;
    Ok(row
        .map(|row| col::<i64>(&row, "n"))
        .transpose()?
        .unwrap_or(0))
}

async fn stats(
    State(state): State<AppState>,
    session: AdminSession,
) -> Result<axum::response::Response, AppError> {
    let db = &state.db;
    let env = match state
        .admin
        .as_ref()
        .map(|admin| admin.config.environment.as_str())
    {
        Some("production") => "production",
        _ => "sandbox",
    };
    let currency = main_currency(db, env).await?;
    let months = months(db, env, &currency).await?;
    let labels: Vec<String> = months.iter().map(|m| m.label.clone()).collect();
    let current = months.last();
    // Dernier mois complet pour les taux (le mois en cours est partiel).
    let full = months.len().checked_sub(2).and_then(|i| months.get(i));
    let mrr = current.map_or(0, |m| m.mrr) as f64;
    let paying = current.map_or(0, |m| m.paying);
    let churn = full.map_or(0.0, Month::churn);
    let arpu = if paying > 0 { mrr / paying as f64 } else { 0.0 };
    let quarter = &months[months.len().saturating_sub(3)..];
    let trials: i64 = quarter.iter().map(|m| m.trials).sum();
    let converted: i64 = quarter.iter().map(|m| m.converted).sum();
    let refunds: i64 = quarter.iter().map(|m| m.refunds).sum();
    let charges: i64 = quarter.iter().map(|m| m.charges).sum();
    let previous_mrr = full.map_or(0, |m| m.mrr) as f64;
    let growth = if previous_mrr > 0.0 {
        format!(
            "{:+.1} % sur un mois",
            (mrr - previous_mrr) / previous_mrr * 100.0
        )
    } else {
        "–".into()
    };
    let cur = currency.as_str();

    let tiles = vec![
        Tile {
            label: "MRR",
            value: money(mrr, cur),
            hint: growth,
            icon: "receipt",
            class: "active",
        },
        Tile {
            label: "ARR",
            value: money(mrr * 12.0, cur),
            hint: "MRR × 12".into(),
            icon: "up",
            class: "new",
        },
        Tile {
            label: "Abonnés payants",
            value: paying.to_string(),
            hint: format!("{} avec les essais", current.map_or(0, |m| m.active)),
            icon: "users",
            class: "renew",
        },
        Tile {
            label: "Revenu moyen",
            value: money(arpu, cur),
            hint: "par abonné payant et par mois".into(),
            icon: "user",
            class: "trial",
        },
        Tile {
            label: "Churn mensuel",
            value: percent(churn),
            hint: full.map_or_else(
                || "–".into(),
                |m| format!("{} perdus sur {} en {}", m.lost, m.start_active, m.label),
            ),
            icon: "down",
            class: "lost",
        },
        Tile {
            label: "Remboursements",
            value: percent(if charges > 0 {
                refunds as f64 / charges as f64
            } else {
                0.0
            }),
            hint: format!("{refunds} sur {charges} paiements (3 mois)"),
            icon: "alert",
            class: "grace",
        },
        Tile {
            label: "Conversion des essais",
            value: if trials > 0 {
                percent(converted as f64 / trials as f64)
            } else {
                "–".into()
            },
            hint: format!("{converted} sur {trials} essais (3 mois)"),
            icon: "gift",
            class: "trial",
        },
        Tile {
            label: "Valeur vie estimée",
            value: if churn > 0.0 {
                money(arpu / churn, cur)
            } else {
                "–".into()
            },
            hint: "revenu moyen ÷ churn".into(),
            icon: "check",
            class: "active",
        },
    ];

    let money_axis = |v: f64| money_axis(v, cur);
    let count_axis = |v: f64| format!("{v:.0}");
    let percent_axis = |v: f64| format!("{:.0} %", v * 100.0);
    let mrr_chart = charts::line(
        &labels,
        &[Series {
            name: "MRR",
            class: "s-b",
            values: months.iter().map(|m| m.mrr as f64).collect(),
        }],
        &money_axis,
        "MRR par mois",
    );
    let flow_chart = charts::bars(
        &labels,
        &[
            Series {
                name: "Nouveaux",
                class: "s-a",
                values: months.iter().map(|m| m.new as f64).collect(),
            },
            Series {
                name: "Perdus",
                class: "s-b",
                values: months.iter().map(|m| m.lost as f64).collect(),
            },
        ],
        &count_axis,
        "Nouveaux et perdus par mois",
    );
    let rates_chart = charts::line(
        &labels,
        &[
            Series {
                name: "Churn",
                class: "s-a",
                values: months.iter().map(Month::churn).collect(),
            },
            Series {
                name: "Remboursements",
                class: "s-b",
                values: months.iter().map(Month::refund_rate).collect(),
            },
        ],
        &percent_axis,
        "Churn et remboursements par mois",
    );
    let trials_chart = charts::bars(
        &labels,
        &[
            Series {
                name: "Essais",
                class: "s-a",
                values: months.iter().map(|m| m.trials as f64).collect(),
            },
            Series {
                name: "Convertis",
                class: "s-b",
                values: months.iter().map(|m| m.converted as f64).collect(),
            },
        ],
        &count_axis,
        "Essais et conversions par mois",
    );
    let rows = months
        .iter()
        .rev()
        .map(|m| MonthRow {
            label: m.label.clone(),
            mrr: money(m.mrr as f64, cur),
            paying: m.paying,
            new: m.new,
            lost: m.lost,
            churn: percent(m.churn()),
            refunds: format!("{} ({})", m.refunds, percent(m.refund_rate())),
            trials: format!("{} / {}", m.converted, m.trials),
        })
        .collect();
    let (products, sources) = breakdowns(db, env, cur).await?;
    let renew_off = count(db, env, "NOT s.auto_renew").await?;
    let failing = count(db, env, "(s.expires_at <= now() OR s.billing_retry)").await?;
    let active_all = count(db, env, "true").await?;
    let share = |n: i64| {
        if active_all > 0 {
            percent(n as f64 / active_all as f64)
        } else {
            "–".into()
        }
    };
    let signals = vec![
        Tile {
            label: "Renouvellement coupé",
            value: share(renew_off),
            hint: format!(
                "{renew_off} abonnés actifs partiront à l'échéance : bon moment pour une offre de reconquête"
            ),
            icon: "pause",
            class: "renew",
        },
        Tile {
            label: "Paiement en échec",
            value: failing.to_string(),
            hint: "Apple réessaie pendant le délai de grâce ; accès gardé".into(),
            icon: "alert",
            class: "grace",
        },
    ];
    Ok(render(&Stats {
        csrf: session.csrf,
        environment: if env == "production" {
            "Production".into()
        } else {
            "Bac à sable".into()
        },
        currency,
        tiles,
        mrr_chart,
        flow_chart,
        rates_chart,
        trials_chart,
        months: rows,
        products,
        sources,
        signals,
    }))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn amounts_are_short_and_french() {
        assert_eq!(money(4_610.0, "EUR"), "4,61 €");
        assert_eq!(money(359_380.0, "EUR"), "359 €");
        assert_eq!(money(4_312_000.0, "EUR"), "4,3 k€");
        assert_eq!(money_axis(400_000.0, "EUR"), "400 €");
        assert_eq!(money_axis(2_000_000.0, "CHF"), "2 kCHF");
        assert_eq!(percent(0.105), "10,5 %");
    }
}
