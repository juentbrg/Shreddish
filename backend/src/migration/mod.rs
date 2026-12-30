//! Schéma créé et mis à jour au démarrage (spec 022 FR-2214).

use std::collections::HashSet;

use sea_orm::{ConnectionTrait, DatabaseConnection, Statement};
use sea_orm_migration::prelude::*;

mod m20261127_000001_init;
mod m20261127_000002_no_server_trial;
mod m20261127_000003_ai_tickets;
mod m20261129_000004_subscriptions;
mod m20261129_000005_acquisition_offer;
mod m20261129_000006_admin_idle;
mod m20261130_000007_platforms;
mod m20261204_000008_invites;
mod m20261205_000009_invite_sealed;
mod m20261211_000010_install_last_seen;
mod m20261220_000011_ai_guard;
mod m20261222_000012_ai_reports;
mod m20261230_000013_app_attest;

pub struct Migrator;

#[async_trait::async_trait]
impl MigratorTrait for Migrator {
    fn migrations() -> Vec<Box<dyn MigrationTrait>> {
        vec![
            Box::new(m20261127_000001_init::Migration),
            Box::new(m20261127_000002_no_server_trial::Migration),
            Box::new(m20261127_000003_ai_tickets::Migration),
            Box::new(m20261129_000004_subscriptions::Migration),
            Box::new(m20261129_000005_acquisition_offer::Migration),
            Box::new(m20261129_000006_admin_idle::Migration),
            Box::new(m20261130_000007_platforms::Migration),
            Box::new(m20261204_000008_invites::Migration),
            Box::new(m20261205_000009_invite_sealed::Migration),
            Box::new(m20261211_000010_install_last_seen::Migration),
            Box::new(m20261220_000011_ai_guard::Migration),
            Box::new(m20261222_000012_ai_reports::Migration),
            Box::new(m20261230_000013_app_attest::Migration),
        ]
    }
}

/// Migrations au démarrage. Base déjà migrée par une version plus récente (retour arrière automatique du
/// déploiement) : `Migrator::up` refuserait de démarrer ; ici, schéma laissé tel quel et démarrage. Condition :
/// toute migration reste lisible par la version précédente (ajouts seulement ; suppression ou renommage en deux
/// déploiements).
pub async fn migrate(db: &DatabaseConnection) -> Result<(), DbErr> {
    let known: HashSet<String> = Migrator::migrations()
        .iter()
        .map(|migration| migration.name().to_owned())
        .collect();
    let applied = applied(db).await?;
    let newer: Vec<&String> = applied.difference(&known).collect();
    if newer.is_empty() {
        return Migrator::up(db, None).await;
    }
    if let Some(absent) = known.difference(&applied).next() {
        return Err(DbErr::Custom(format!(
            "base migrée par une autre version ({newer:?}) sans {absent} : intervention nécessaire"
        )));
    }
    tracing::warn!(?newer, "base migrée par une version plus récente : schéma gardé tel quel");
    Ok(())
}

async fn applied(db: &DatabaseConnection) -> Result<HashSet<String>, DbErr> {
    let query = |sql: &str| Statement::from_string(db.get_database_backend(), sql);
    let table: Option<String> = match db
        .query_one(query("SELECT to_regclass('seaql_migrations')::text AS name"))
        .await?
    {
        Some(row) => row.try_get("", "name")?,
        None => None,
    };
    if table.is_none() {
        return Ok(HashSet::new());
    }
    db.query_all(query("SELECT version FROM seaql_migrations"))
        .await?
        .iter()
        .map(|row| row.try_get("", "version"))
        .collect()
}
