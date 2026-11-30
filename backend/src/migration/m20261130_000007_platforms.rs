//! Plateforme de chaque installation et boutique de chaque abonnement (spec 030) : iOS et App Store, Android et
//! Google Play.

use sea_orm_migration::prelude::*;

#[derive(DeriveMigrationName)]
pub struct Migration;

#[async_trait::async_trait]
impl MigrationTrait for Migration {
    async fn up(&self, manager: &SchemaManager) -> Result<(), DbErr> {
        manager
            .get_connection()
            .execute_unprepared(
                "ALTER TABLE installs ADD COLUMN platform text NOT NULL DEFAULT 'ios'
                    CHECK (platform IN ('ios', 'android'));
                ALTER TABLE subscriptions ADD COLUMN store text NOT NULL DEFAULT 'app_store'
                    CHECK (store IN ('app_store', 'google_play'));
                CREATE INDEX installs_platform ON installs (platform);",
            )
            .await?;
        Ok(())
    }

    async fn down(&self, manager: &SchemaManager) -> Result<(), DbErr> {
        manager
            .get_connection()
            .execute_unprepared(
                "DROP INDEX installs_platform; ALTER TABLE installs DROP COLUMN platform;
                ALTER TABLE subscriptions DROP COLUMN store;",
            )
            .await?;
        Ok(())
    }
}
