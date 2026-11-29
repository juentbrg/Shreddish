//! Abonnements App Store, événements, liaisons, accès offerts, partenaires, back-office (spec 028).

use sea_orm_migration::prelude::*;

#[derive(DeriveMigrationName)]
pub struct Migration;

#[async_trait::async_trait]
impl MigrationTrait for Migration {
    async fn up(&self, manager: &SchemaManager) -> Result<(), DbErr> {
        manager
            .get_connection()
            .execute_unprepared(
                "CREATE TABLE subscriptions (
                    original_transaction_id text PRIMARY KEY,
                    environment text NOT NULL,
                    product_id text NOT NULL,
                    last_transaction_id text NOT NULL,
                    first_purchase_at timestamptz,
                    purchase_at timestamptz,
                    expires_at timestamptz,
                    grace_expires_at timestamptz,
                    revoked_at timestamptz,
                    billing_retry boolean NOT NULL DEFAULT false,
                    auto_renew boolean NOT NULL DEFAULT true,
                    offer_type integer,
                    offer_identifier text,
                    price_milli bigint,
                    currency text,
                    last_signed_at timestamptz NOT NULL,
                    created_at timestamptz NOT NULL DEFAULT now(),
                    updated_at timestamptz NOT NULL DEFAULT now()
                );
                CREATE TABLE subscription_events (
                    notification_uuid text PRIMARY KEY,
                    original_transaction_id text,
                    notification_type text NOT NULL,
                    subtype text,
                    signed_at timestamptz NOT NULL,
                    transaction_id text,
                    offer_type integer,
                    offer_identifier text,
                    price_milli bigint,
                    currency text,
                    received_at timestamptz NOT NULL DEFAULT now()
                );
                CREATE INDEX subscription_events_sub ON subscription_events (original_transaction_id, signed_at);
                CREATE TABLE install_subscriptions (
                    install_id uuid PRIMARY KEY REFERENCES installs (id) ON DELETE CASCADE,
                    original_transaction_id text NOT NULL
                        REFERENCES subscriptions (original_transaction_id) ON DELETE CASCADE,
                    linked_at timestamptz NOT NULL DEFAULT now()
                );
                CREATE INDEX install_subscriptions_sub ON install_subscriptions (original_transaction_id, linked_at);
                CREATE TABLE install_grants (
                    install_id uuid PRIMARY KEY REFERENCES installs (id) ON DELETE CASCADE,
                    expires_at timestamptz NOT NULL,
                    reason text NOT NULL,
                    created_at timestamptz NOT NULL DEFAULT now()
                );
                CREATE TABLE partners (
                    id uuid PRIMARY KEY,
                    name text NOT NULL UNIQUE,
                    offer_identifiers text[] NOT NULL DEFAULT '{}',
                    commission_rate double precision NOT NULL CHECK (commission_rate >= 0 AND commission_rate <= 1),
                    created_at timestamptz NOT NULL DEFAULT now()
                );
                CREATE TABLE admin_sessions (
                    token_hash bytea PRIMARY KEY,
                    csrf text NOT NULL,
                    expires_at timestamptz NOT NULL,
                    created_at timestamptz NOT NULL DEFAULT now()
                );
                CREATE TABLE admin_audit (
                    id bigserial PRIMARY KEY,
                    at timestamptz NOT NULL DEFAULT now(),
                    action text NOT NULL,
                    target text
                );",
            )
            .await?;
        Ok(())
    }

    async fn down(&self, manager: &SchemaManager) -> Result<(), DbErr> {
        manager
            .get_connection()
            .execute_unprepared(
                "DROP TABLE admin_audit, admin_sessions, partners, install_grants, install_subscriptions,
                    subscription_events, subscriptions;",
            )
            .await?;
        Ok(())
    }
}
