//! Dernière utilisation de l'API par une installation, pour la purger après 24 mois d'inactivité (spec 028
//! FR-2815, note du 2026-12-11). Valeur de départ : la plus récente de la création, du dernier compteur d'IA et
//! du dernier ticket IA.

use sea_orm_migration::prelude::*;

#[derive(DeriveMigrationName)]
pub struct Migration;

#[async_trait::async_trait]
impl MigrationTrait for Migration {
    async fn up(&self, manager: &SchemaManager) -> Result<(), DbErr> {
        manager
            .get_connection()
            .execute_unprepared(
                "ALTER TABLE installs ADD COLUMN last_seen_at timestamptz NOT NULL DEFAULT now();
                UPDATE installs i SET last_seen_at = GREATEST(
                    i.created_at,
                    (SELECT max(u.day)::timestamptz FROM ai_usage u WHERE u.install_id = i.id),
                    (SELECT max(t.created_at) FROM ai_tickets t WHERE t.install_id = i.id));
                CREATE INDEX installs_last_seen ON installs (last_seen_at);",
            )
            .await?;
        Ok(())
    }

    async fn down(&self, manager: &SchemaManager) -> Result<(), DbErr> {
        manager
            .get_connection()
            .execute_unprepared("ALTER TABLE installs DROP COLUMN last_seen_at;")
            .await?;
        Ok(())
    }
}
