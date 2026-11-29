//! Offre d'acquisition d'un abonnement, gardée après la fin de l'offre (spec 028 FR-2808 : partenaires).

use sea_orm_migration::prelude::*;

#[derive(DeriveMigrationName)]
pub struct Migration;

#[async_trait::async_trait]
impl MigrationTrait for Migration {
    async fn up(&self, manager: &SchemaManager) -> Result<(), DbErr> {
        manager
            .get_connection()
            .execute_unprepared(
                "ALTER TABLE subscriptions ADD COLUMN acquisition_offer text;
                UPDATE subscriptions SET acquisition_offer = offer_identifier WHERE offer_identifier IS NOT NULL;",
            )
            .await?;
        Ok(())
    }

    async fn down(&self, manager: &SchemaManager) -> Result<(), DbErr> {
        manager
            .get_connection()
            .execute_unprepared("ALTER TABLE subscriptions DROP COLUMN acquisition_offer;")
            .await?;
        Ok(())
    }
}
