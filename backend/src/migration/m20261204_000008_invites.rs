//! Codes d'invitation (spec 031) : un code par personne, empreinte seule, lié à une installation à l'activation.

use sea_orm_migration::prelude::*;

#[derive(DeriveMigrationName)]
pub struct Migration;

#[async_trait::async_trait]
impl MigrationTrait for Migration {
    async fn up(&self, manager: &SchemaManager) -> Result<(), DbErr> {
        manager
            .get_connection()
            .execute_unprepared(
                "CREATE TABLE invites (
                    id uuid PRIMARY KEY,
                    code_hash bytea NOT NULL UNIQUE,
                    hint text NOT NULL,
                    label text NOT NULL,
                    access_days integer NOT NULL CHECK (access_days BETWEEN 1 AND 366),
                    created_at timestamptz NOT NULL DEFAULT now(),
                    activate_before timestamptz NOT NULL,
                    install_id uuid REFERENCES installs (id) ON DELETE SET NULL,
                    activated_at timestamptz,
                    access_until timestamptz,
                    revoked_at timestamptz
                );
                CREATE INDEX invites_install ON invites (install_id);",
            )
            .await?;
        Ok(())
    }

    async fn down(&self, manager: &SchemaManager) -> Result<(), DbErr> {
        manager
            .get_connection()
            .execute_unprepared("DROP TABLE invites;")
            .await?;
        Ok(())
    }
}
