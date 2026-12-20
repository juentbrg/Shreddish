//! Garde-fous de l'IA (spec 032 S-14) : installation signalée, actions par abonnement, tokens consommés.
//!
//! Compteurs par abonnement et du serveur sans lien avec `installs` : supprimer puis réenregistrer une
//! installation ne les remet pas à zéro.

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
                    ADD COLUMN ai_flagged_at timestamptz,
                    ADD COLUMN ai_flagged_until timestamptz,
                    ADD COLUMN ai_flag_reason text;
                CREATE INDEX installs_ai_flagged ON installs (ai_flagged_at) WHERE ai_flagged_at IS NOT NULL;
                CREATE TABLE ai_subscription_usage (
                    original_transaction_id text NOT NULL,
                    day date NOT NULL,
                    kind text NOT NULL CHECK (kind IN ('week', 'meal', 'day', 'recipe')),
                    count integer NOT NULL CHECK (count >= 0),
                    PRIMARY KEY (original_transaction_id, day, kind)
                );
                CREATE TABLE ai_spend (
                    scope text NOT NULL CHECK (scope IN ('install', 'subscription', 'global')),
                    key text NOT NULL,
                    day date NOT NULL,
                    calls integer NOT NULL DEFAULT 0,
                    input_tokens bigint NOT NULL DEFAULT 0,
                    cached_tokens bigint NOT NULL DEFAULT 0,
                    output_tokens bigint NOT NULL DEFAULT 0,
                    PRIMARY KEY (scope, key, day)
                );
                CREATE INDEX ai_spend_day ON ai_spend (day, scope);",
            )
            .await?;
        Ok(())
    }

    async fn down(&self, manager: &SchemaManager) -> Result<(), DbErr> {
        manager
            .get_connection()
            .execute_unprepared(
                "DROP TABLE ai_spend; DROP TABLE ai_subscription_usage;
                ALTER TABLE installs DROP COLUMN ai_flagged_at, DROP COLUMN ai_flagged_until,
                    DROP COLUMN ai_flag_reason;",
            )
            .await?;
        Ok(())
    }
}
