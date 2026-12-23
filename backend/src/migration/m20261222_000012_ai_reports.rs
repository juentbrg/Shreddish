//! Contenus de l'IA signalés depuis l'app (spec 032, règle Google Play sur les contenus générés).

use sea_orm_migration::prelude::*;

#[derive(DeriveMigrationName)]
pub struct Migration;

#[async_trait::async_trait]
impl MigrationTrait for Migration {
    async fn up(&self, manager: &SchemaManager) -> Result<(), DbErr> {
        manager
            .get_connection()
            .execute_unprepared(
                "CREATE TABLE ai_reports (
                    id uuid PRIMARY KEY,
                    install_id uuid NOT NULL REFERENCES installs (id) ON DELETE CASCADE,
                    reason text NOT NULL CHECK (reason IN ('dangerous', 'allergen', 'offensive', 'wrong', 'other')),
                    content text NOT NULL,
                    comment text,
                    created_at timestamptz NOT NULL DEFAULT now(),
                    handled_at timestamptz
                );
                CREATE INDEX ai_reports_created ON ai_reports (created_at);
                CREATE INDEX ai_reports_install ON ai_reports (install_id);",
            )
            .await?;
        Ok(())
    }

    async fn down(&self, manager: &SchemaManager) -> Result<(), DbErr> {
        manager
            .get_connection()
            .execute_unprepared("DROP TABLE ai_reports;")
            .await?;
        Ok(())
    }
}
