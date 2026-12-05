//! Code d'invitation chiffré (spec 031 FR-3101) : réaffichable dans le back-office tant qu'il n'est pas activé.

use sea_orm_migration::prelude::*;

#[derive(DeriveMigrationName)]
pub struct Migration;

#[async_trait::async_trait]
impl MigrationTrait for Migration {
    async fn up(&self, manager: &SchemaManager) -> Result<(), DbErr> {
        manager
            .get_connection()
            .execute_unprepared("ALTER TABLE invites ADD COLUMN code_sealed bytea;")
            .await?;
        Ok(())
    }

    async fn down(&self, manager: &SchemaManager) -> Result<(), DbErr> {
        manager
            .get_connection()
            .execute_unprepared("ALTER TABLE invites DROP COLUMN code_sealed;")
            .await?;
        Ok(())
    }
}
