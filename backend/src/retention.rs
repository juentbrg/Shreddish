//! Durées de conservation (spec 028 FR-2815, politique de confidentialité du site) : purge quotidienne dans le
//! serveur, pas de file de tâches (un seul travail, idempotent, sans état). Relançable à la main :
//! `shreddish-api purge`.

use std::time::Duration;

use sea_orm::{ConnectionTrait, DatabaseConnection, DbErr, Statement};

/// Transactions gardées après la fin de l'abonnement (comptabilité, remboursements).
pub const SUBSCRIPTION_MONTHS: i32 = 25;
/// Compteurs quotidiens d'IA : seul le jour courant sert au quota, marge pour enquêter sur un abus.
pub const USAGE_DAYS: i32 = 90;
/// Installation sans requête authentifiée depuis ce délai : supprimée si rien de conservé n'en dépend.
pub const INSTALL_INACTIVE_MONTHS: i32 = 24;
/// Code d'invitation gardé après sa fin (révocation, fin de l'accès, ou fin du délai d'activation).
pub const INVITE_MONTHS: i32 = 25;
/// Journal du back-office (aussi purgé à chaque connexion).
pub const AUDIT_MONTHS: i32 = 25;
/// Contenu de l'IA signalé (spec 032).
pub const REPORT_MONTHS: i32 = 12;

/// Lignes supprimées par table.
#[derive(Debug, Default, PartialEq, Eq)]
pub struct Purged {
    pub subscriptions: u64,
    pub events: u64,
    pub usage: u64,
    pub tickets: u64,
    pub sessions: u64,
    pub invites: u64,
    pub installs: u64,
    pub audit: u64,
    pub reports: u64,
}

impl Purged {
    pub fn total(&self) -> u64 {
        self.subscriptions
            + self.events
            + self.usage
            + self.tickets
            + self.sessions
            + self.invites
            + self.installs
            + self.audit
            + self.reports
    }
}

/// Un abonnement est terminé à la plus tardive de ses dates de fin (expiration, délai de grâce, révocation) ;
/// sans date de fin, jamais purgé. Ses événements partent avec lui (liaisons aux installations : cascade).
///
/// Code d'invitation : fin = révocation, sinon fin de l'accès accordé, sinon (jamais activé) fin du délai
/// d'activation, toujours renseignée (30 jours après la création). Installation : dernière requête authentifiée
/// plus ancienne que 24 mois, aucun abonnement lié (encore conservé : la purge des abonnements passe avant),
/// aucun code d'invitation actif (ni révoqué ni échu), aucun accès offert en cours ; ses compteurs, tickets et
/// liaisons partent avec elle (cascade), un code échu qui la désignait est gardé sans elle.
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
    let mut usage = 0;
    // Compteurs par installation, par abonnement (spec 032 S-14) et tokens consommés.
    for table in ["ai_usage", "ai_subscription_usage", "ai_spend"] {
        usage += run(
            &format!("DELETE FROM {table} WHERE day < current_date - $1::integer"),
            vec![USAGE_DAYS.into()],
        )
        .await?
        .rows_affected();
    }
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
    let invites = run(
        "DELETE FROM invites WHERE COALESCE(revoked_at, access_until, activate_before) < now() - $1::interval",
        vec![format!("{INVITE_MONTHS} months").into()],
    )
    .await?
    .rows_affected();
    let installs = run(
        "DELETE FROM installs i
          WHERE i.last_seen_at < now() - $1::interval
            AND NOT EXISTS (SELECT 1 FROM install_subscriptions l WHERE l.install_id = i.id)
            AND NOT EXISTS (SELECT 1 FROM invites v WHERE v.install_id = i.id
                             AND v.revoked_at IS NULL AND v.access_until > now())
            AND NOT EXISTS (SELECT 1 FROM install_grants g WHERE g.install_id = i.id AND g.expires_at > now())",
        vec![format!("{INSTALL_INACTIVE_MONTHS} months").into()],
    )
    .await?
    .rows_affected();
    let audit = run(
        "DELETE FROM admin_audit WHERE at < now() - $1::interval",
        vec![format!("{AUDIT_MONTHS} months").into()],
    )
    .await?
    .rows_affected();
    let reports = run(
        "DELETE FROM ai_reports WHERE created_at < now() - $1::interval",
        vec![format!("{REPORT_MONTHS} months").into()],
    )
    .await?
    .rows_affected();
    Ok(Purged {
        subscriptions,
        events,
        usage,
        tickets,
        sessions,
        invites,
        installs,
        audit,
        reports,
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
