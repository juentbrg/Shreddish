//! Sessions du back-office : dernière activité, pour l'expiration après inactivité (spec 028 FR-2811).

use sea_orm_migration::prelude::*;

#[derive(DeriveMigrationName)]
pub struct Migration;

#[async_trait::async_trait]
impl MigrationTrait for Migration {
    async fn up(&self, manager: &SchemaManager) -> Result<(), DbErr> {
        manager
            .get_connection()
            .execute_unprepared(
                "ALTER TABLE admin_sessions ADD COLUMN last_seen_at timestamptz NOT NULL DEFAULT now();
                ALTER TABLE admin_audit ADD COLUMN client text;",
            )
            .await?;
        Ok(())
    }

    async fn down(&self, manager: &SchemaManager) -> Result<(), DbErr> {
        manager
            .get_connection()
            .execute_unprepared(
                "ALTER TABLE admin_sessions DROP COLUMN last_seen_at; ALTER TABLE admin_audit DROP COLUMN client;",
            )
            .await?;
        Ok(())
    }
}
