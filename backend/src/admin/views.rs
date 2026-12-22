//! Templates du back-office (askama, échappement HTML automatique). Valeurs déjà formatées côté Rust.

use askama::Template;

#[derive(Template)]
#[template(path = "admin/login.html")]
pub struct Login {
    pub error: Option<String>,
    /// Code de double authentification demandé.
    pub totp: bool,
}

/// Montant par devise : brut, net de commission Apple, commission partenaire.
pub struct Money {
    pub currency: String,
    pub gross: String,
    pub net: String,
    pub commission: String,
    pub charges: i64,
}

pub struct EventRow {
    pub at: String,
    pub kind: String,
    pub subtype: String,
    pub subscription: String,
    pub offer: String,
    pub price: String,
}

#[derive(Template)]
#[template(path = "admin/dashboard.html")]
pub struct Dashboard {
    pub csrf: String,
    pub environment: String,
    pub active: i64,
    pub trial: i64,
    pub grace: i64,
    pub auto_renew_off: i64,
    pub new_30d: i64,
    pub lost_30d: i64,
    /// Installations et abonnés actifs par plateforme (spec 030).
    pub platforms: Vec<PlatformRow>,
    pub month: String,
    pub revenue: Vec<Money>,
    pub commission_rate: String,
    pub events: Vec<EventRow>,
}

/// Ligne « par plateforme » du tableau de bord.
pub struct PlatformRow {
    pub label: String,
    pub class: String,
    pub installs: i64,
    pub installs_30d: i64,
    pub active: i64,
}

pub struct SubscriberRow {
    pub id: String,
    /// « App Store » ou « Google Play » ; classe de pastille `ios` ou `android`.
    pub store: String,
    pub store_class: String,
    pub product: String,
    pub status: String,
    pub status_class: String,
    pub offer: String,
    pub until: String,
    pub auto_renew: bool,
    pub installs: i64,
    pub since: String,
}

#[derive(Template)]
#[template(path = "admin/subscribers.html")]
pub struct Subscribers {
    pub csrf: String,
    pub status: String,
    pub store: String,
    pub q: String,
    pub rows: Vec<SubscriberRow>,
    pub next_page: Option<i64>,
}

#[derive(Template)]
#[template(path = "admin/subscriber_rows.html")]
pub struct SubscriberRows {
    pub rows: Vec<SubscriberRow>,
    pub next_page: Option<i64>,
}

pub struct InstallRow {
    pub id: String,
    /// « iOS » ou « Android » ; classe de pastille `ios` ou `android`.
    pub platform: String,
    pub platform_class: String,
    pub linked: String,
    pub access: String,
    pub grant: String,
}

#[derive(Template)]
#[template(path = "admin/subscriber.html")]
pub struct Subscriber {
    pub csrf: String,
    pub row: SubscriberRow,
    pub environment: String,
    pub first_purchase: String,
    pub price: String,
    pub acquisition: String,
    pub installs: Vec<InstallRow>,
    pub events: Vec<EventRow>,
}

pub struct GrantRow {
    pub install: String,
    pub until: String,
    pub reason: String,
}

#[derive(Template)]
#[template(path = "admin/grants.html")]
pub struct Grants {
    pub csrf: String,
    pub table: GrantTable,
}

#[derive(Template)]
#[template(path = "admin/grant_table.html")]
pub struct GrantTable {
    pub rows: Vec<GrantRow>,
    pub message: Option<String>,
}

pub struct InviteRow {
    pub id: String,
    pub label: String,
    /// 4 derniers caractères du code.
    pub hint: String,
    pub days: i32,
    /// Classe du badge : `trial` (en attente), `active`, `expired`, `revoked`.
    pub status: &'static str,
    pub status_label: &'static str,
    pub created: String,
    pub activated: String,
    pub until: String,
    pub install: Option<String>,
    pub platform: Option<String>,
    pub last_day: String,
    pub actions: i64,
    pub revocable: bool,
    /// Code gardé chiffré et encore en attente : bouton « Afficher ».
    pub revealable: bool,
}

/// Code tout juste créé : montré une seule fois (spec 031 FR-3101).
pub struct CreatedInvite {
    pub label: String,
    pub code: String,
    /// Réaffichable depuis la liste tant qu'il n'est pas activé.
    pub revealable: bool,
}

#[derive(Template)]
#[template(path = "admin/invites.html")]
pub struct Invites {
    pub csrf: String,
    pub table: InviteTable,
}

#[derive(Template)]
#[template(path = "admin/invite_table.html")]
pub struct InviteTable {
    pub rows: Vec<InviteRow>,
    pub message: Option<String>,
    pub created: Option<CreatedInvite>,
}

pub struct PartnerRow {
    pub id: String,
    pub name: String,
    pub offers: String,
    pub rate: String,
}

#[derive(Template)]
#[template(path = "admin/partners.html")]
pub struct Partners {
    pub csrf: String,
    pub table: PartnerTable,
}

#[derive(Template)]
#[template(path = "admin/partner_table.html")]
pub struct PartnerTable {
    pub rows: Vec<PartnerRow>,
    pub message: Option<String>,
}

pub struct ReportRow {
    pub name: String,
    pub offers: String,
    pub rate: String,
    pub redemptions: i64,
    pub active: i64,
    pub money: Vec<Money>,
}

#[derive(Template)]
#[template(path = "admin/report.html")]
pub struct Report {
    pub csrf: String,
    pub month: String,
    pub rows: Vec<ReportRow>,
    pub commission_rate: String,
}

pub struct AuditRow {
    pub at: String,
    pub action: String,
    pub target: String,
    pub client: String,
}

#[derive(Template)]
#[template(path = "admin/audit.html")]
pub struct Audit {
    pub csrf: String,
    pub rows: Vec<AuditRow>,
    /// Vue des échecs de connexion.
    pub failures: bool,
}

pub struct FlaggedRow {
    pub install: String,
    pub at: String,
    pub until: String,
    pub active: bool,
    pub reason: String,
}

pub struct AiReportRow {
    pub id: String,
    pub at: String,
    pub reason: &'static str,
    pub content: String,
    pub comment: String,
}

pub struct SpendRow {
    pub install: String,
    pub calls: i32,
    pub input: i64,
    pub output: i64,
    pub cost: String,
}

#[derive(Template)]
#[template(path = "admin/ai.html")]
pub struct AiPage {
    pub csrf: String,
    pub table: AiTable,
}

#[derive(Template)]
#[template(path = "admin/ai_table.html")]
pub struct AiTable {
    pub reports: Vec<AiReportRow>,
    pub flagged: Vec<FlaggedRow>,
    pub spend: Vec<SpendRow>,
    pub total_calls: i64,
    pub total_cost: String,
    pub cap: String,
    pub global_cap: String,
    pub message: Option<String>,
}
