//! Durées de conservation (spec 028 FR-2815, politique de confidentialité du site) : purge quotidienne dans le
//! serveur, pas de file de tâches (un seul travail, idempotent, sans état). Relançable à la main :
//! `shreddish-api purge`.

use std::time::Duration;

use sea_orm::{ConnectionTrait, DatabaseConnection, DbErr, Statement};

/// Transactions gardées après la fin de l'abonnement (comptabilité, remboursements).
pub const SUBSCRIPTION_MONTHS: i32 = 25;
/// Compteurs quotidiens d'IA : seul le jour courant sert au quota, marge pour enquêter sur un abus.
pub const USAGE_DAYS: i32 = 90;

/// Lignes supprimées par table.
#[derive(Debug, Default, PartialEq, Eq)]
pub struct Purged {
    pub subscriptions: u64,
    pub events: u64,
    pub usage: u64,
    pub tickets: u64,
    pub sessions: u64,
}

impl Purged {
    pub fn total(&self) -> u64 {
        self.subscriptions + self.events + self.usage + self.tickets + self.sessions
    }
}

/// Un abonnement est terminé à la plus tardive de ses dates de fin (expiration, délai de grâce, révocation) ;
/// sans date de fin, jamais purgé. Ses événements partent avec lui (liaisons aux installations : cascade).
pub async fn purge(db: &DatabaseConnection) -> Result<Purged, DbErr> {
    let months = format!("{SUBSCRIPTION_MONTHS} months");
    let run = |sql: &str, values: Vec<sea_orm::Value>| {
        db.execute(Statement::from_sql_and_values(
            db.get_database_backend(),
            sql,
            values,
        ))
    };
    let events = run(
        "DELETE FROM subscription_events e
          WHERE (e.original_transaction_id IS NULL AND e.received_at < now() - $1::interval)
             OR e.original_transaction_id IN (
                SELECT original_transaction_id FROM subscriptions
                 WHERE GREATEST(expires_at, grace_expires_at, revoked_at) < now() - $1::interval)",
        vec![months.clone().into()],
    )
    .await?
    .rows_affected();
    let subscriptions = run(
        "DELETE FROM subscriptions WHERE GREATEST(expires_at, grace_expires_at, revoked_at) < now() - $1::interval",
        vec![months.into()],
    )
    .await?
    .rows_affected();
    let usage = run(
        "DELETE FROM ai_usage WHERE day < current_date - $1::integer",
        vec![USAGE_DAYS.into()],
    )
    .await?
    .rows_affected();
    let tickets = run(
        "DELETE FROM ai_tickets WHERE expires_at < now() - interval '1 day'",
        vec![],
    )
    .await?
    .rows_affected();
    let sessions = run(
        "DELETE FROM admin_sessions WHERE expires_at < now()",
        vec![],
    )
    .await?
    .rows_affected();
    Ok(Purged {
        subscriptions,
        events,
        usage,
        tickets,
        sessions,
    })
}

/// Purge au démarrage puis toutes les 24 h ; une erreur est tracée, la suivante réessaie.
pub fn spawn(db: DatabaseConnection) {
    tokio::spawn(async move {
        let mut every = tokio::time::interval(Duration::from_secs(24 * 3600));
        every.set_missed_tick_behavior(tokio::time::MissedTickBehavior::Delay);
        loop {
            every.tick().await;
            match purge(&db).await {
                Ok(purged) if purged.total() > 0 => {
                    tracing::info!(?purged, "purge des données échues")
                }
                Ok(_) => tracing::debug!("purge : rien d'échu"),
                Err(error) => tracing::error!(%error, "purge des données échues"),
            }
        }
    });
}
