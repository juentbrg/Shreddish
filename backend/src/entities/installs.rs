//! Installation anonyme de l'app (spec 022 FR-2201, FR-2208).

use sea_orm::entity::prelude::*;

#[derive(Clone, Debug, PartialEq, Eq, DeriveEntityModel)]
#[sea_orm(table_name = "installs")]
pub struct Model {
    #[sea_orm(primary_key, auto_increment = false)]
    pub id: Uuid,
    /// SHA-256 du jeton ; jeton jamais stocké en clair.
    #[sea_orm(unique)]
    pub token_hash: Vec<u8>,
    /// `none` ou `subscribed`.
    pub entitlement: String,
    pub subscription_expires_at: Option<DateTimeUtc>,
    pub created_at: DateTimeUtc,
    pub revoked_at: Option<DateTimeUtc>,
    /// `ios` ou `android` (spec 030).
    pub platform: String,
    /// Dernière requête authentifiée, mise à jour au plus une fois par jour (purge après 24 mois, spec 028
    /// FR-2815).
    pub last_seen_at: DateTimeUtc,
}

#[derive(Copy, Clone, Debug, EnumIter, DeriveRelation)]
pub enum Relation {}

impl ActiveModelBehavior for ActiveModel {}
