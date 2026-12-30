//! App Attest (spec 038) : clé attestée, compteur et défi en cours de chaque installation. Colonnes d'`installs` :
//! effacées et purgées avec elle.

use sea_orm_migration::prelude::*;

#[derive(DeriveMigrationName)]
pub struct Migration;

#[async_trait::async_trait]
impl MigrationTrait for Migration {
    async fn up(&self, manager: &SchemaManager) -> Result<(), DbErr> {
        manager
            .get_connection()
            .execute_unprepared(
                "ALTER TABLE installs
                    ADD COLUMN attest_key_id bytea UNIQUE,
                    ADD COLUMN attest_public_key bytea,
                    ADD COLUMN attest_counter bigint NOT NULL DEFAULT 0,
                    ADD COLUMN attest_challenge bytea,
                    ADD COLUMN attest_challenge_expires_at timestamptz;",
            )
            .await?;
        Ok(())
    }

    async fn down(&self, manager: &SchemaManager) -> Result<(), DbErr> {
        manager
            .get_connection()
            .execute_unprepared(
                "ALTER TABLE installs
                    DROP COLUMN attest_key_id,
                    DROP COLUMN attest_public_key,
                    DROP COLUMN attest_counter,
                    DROP COLUMN attest_challenge,
                    DROP COLUMN attest_challenge_expires_at;",
            )
            .await?;
        Ok(())
    }
}
