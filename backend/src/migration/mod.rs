//! Schéma créé et mis à jour au démarrage (spec 022 FR-2214).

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
        ]
    }
}
