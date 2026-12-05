//! Page « Invitations » du back-office (spec 031 FR-3106) : création d'un code par personne, liste, révocation.

use axum::Router;
use axum::extract::{Form, Path, State};
use axum::routing::{get, post};
use chrono::{DateTime, Utc};
use sea_orm::{ConnectionTrait, TransactionTrait};
use serde::Deserialize;
use uuid::Uuid;

use super::views::{CreatedInvite, InviteRow, InviteTable, Invites};
use super::{AdminSession, audit, render, sql};
use crate::AppState;
use crate::error::AppError;
use crate::invites;

type PageResult = Result<axum::response::Response, AppError>;

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/admin/invites", get(page).post(create))
        .route("/admin/invites/{id}/revoke", post(revoke))
        .route("/admin/invites/{id}/reveal", post(reveal))
}

fn day(value: Option<DateTime<Utc>>) -> String {
    value
        .map(|d| d.format("%d/%m/%Y").to_string())
        .unwrap_or_else(|| "–".into())
}

/// Codes, du plus récent au plus ancien, avec l'installation liée et son usage de l'IA.
async fn table(
    db: &impl ConnectionTrait,
    message: Option<String>,
    created: Option<CreatedInvite>,
) -> Result<InviteTable, AppError> {
    let rows = db
        .query_all(sql(
            "SELECT v.id, v.label, v.hint, v.access_days, v.created_at, v.activate_before, v.activated_at,
                    v.access_until, v.revoked_at, v.install_id, i.platform, v.code_sealed IS NOT NULL AS sealed,
                    (SELECT max(day) FROM ai_usage u WHERE u.install_id = v.install_id) AS last_day,
                    (SELECT COALESCE(sum(count), 0) FROM ai_usage u WHERE u.install_id = v.install_id) AS actions
             FROM invites v LEFT JOIN installs i ON i.id = v.install_id
             ORDER BY v.created_at DESC
             LIMIT 500",
            vec![],
        ))
        .await?
        .iter()
        .map(|row| {
            let now = Utc::now();
            let revoked: Option<DateTime<Utc>> = row.try_get("", "revoked_at")?;
            let activated: Option<DateTime<Utc>> = row.try_get("", "activated_at")?;
            let until: Option<DateTime<Utc>> = row.try_get("", "access_until")?;
            let activate_before: DateTime<Utc> = row.try_get("", "activate_before")?;
            let pending = revoked.is_none() && activated.is_none() && activate_before > now;
            let (status, status_label) = if revoked.is_some() {
                ("revoked", "Révoqué")
            } else if activated.is_none() && activate_before <= now {
                ("expired", "Périmé")
            } else if activated.is_none() {
                ("trial", "En attente")
            } else if until.is_some_and(|until| until <= now) {
                ("expired", "Expiré")
            } else {
                ("active", "Actif")
            };
            let install: Option<Uuid> = row.try_get("", "install_id")?;
            Ok(InviteRow {
                id: row.try_get::<Uuid>("", "id")?.to_string(),
                label: row.try_get("", "label")?,
                hint: row.try_get("", "hint")?,
                days: row.try_get("", "access_days")?,
                status,
                status_label,
                created: day(row.try_get("", "created_at")?),
                activated: day(activated),
                until: day(until),
                install: install.map(|id| id.to_string()),
                platform: row.try_get("", "platform")?,
                last_day: row
                    .try_get::<Option<chrono::NaiveDate>>("", "last_day")?
                    .map(|d| d.format("%d/%m/%Y").to_string())
                    .unwrap_or_else(|| "–".into()),
                actions: row.try_get("", "actions")?,
                revocable: revoked.is_none(),
                revealable: pending && row.try_get::<bool>("", "sealed")?,
            })
        })
        .collect::<Result<_, sea_orm::DbErr>>()?;
    Ok(InviteTable {
        rows,
        message,
        created,
    })
}

async fn page(State(state): State<AppState>, session: AdminSession) -> PageResult {
    Ok(render(&Invites {
        csrf: session.csrf,
        table: table(&state.db, None, None).await?,
    }))
}

#[derive(Deserialize)]
struct CreateForm {
    label: String,
    days: i32,
}

/// Code créé pour une personne nommée (FR-3102), montré une seule fois, création journalisée.
async fn create(
    State(state): State<AppState>,
    _session: AdminSession,
    Form(form): Form<CreateForm>,
) -> PageResult {
    let label = form.label.trim();
    if label.is_empty() || label.chars().count() > 80 || !(1..=366).contains(&form.days) {
        return Ok(render(
            &table(
                &state.db,
                Some("Nom (80 caractères au plus) et durée de 1 à 366 jours obligatoires.".into()),
                None,
            )
            .await?,
        ));
    }
    let key = invite_key(&state);
    let txn = state.db.begin().await?;
    let created = invites::create(&txn, label, form.days, key.as_ref(), Utc::now()).await?;
    audit(
        &txn,
        "invitation créée",
        Some(format!("{} · {label} · {} j", created.id, form.days)),
    )
    .await?;
    txn.commit().await?;
    let shown = CreatedInvite {
        label: label.to_owned(),
        code: invites::display(&created.code),
        revealable: key.is_some(),
    };
    Ok(render(&table(&state.db, None, Some(shown)).await?))
}

fn invite_key(state: &AppState) -> Option<[u8; 32]> {
    state.admin.as_ref().and_then(|admin| admin.config.invite_key)
}

/// Code encore en attente réaffiché (FR-3106), affichage journalisé.
async fn reveal(
    State(state): State<AppState>,
    _session: AdminSession,
    Path(id): Path<Uuid>,
) -> PageResult {
    let found = match invite_key(&state) {
        Some(key) => invites::reveal(&state.db, id, &key, Utc::now()).await?,
        None => None,
    };
    let Some((label, code)) = found else {
        return Ok(render(
            &table(
                &state.db,
                Some("Code non affichable : activé, révoqué, périmé ou créé sans clé.".into()),
                None,
            )
            .await?,
        ));
    };
    audit(&state.db, "invitation affichée", Some(format!("{id} · {label}"))).await?;
    let shown = CreatedInvite {
        label,
        code: invites::display(&code),
        revealable: true,
    };
    Ok(render(&table(&state.db, None, Some(shown)).await?))
}

/// Révocation (FR-3105) : code inutilisable, accès retiré aussitôt, journalisée.
async fn revoke(
    State(state): State<AppState>,
    _session: AdminSession,
    Path(id): Path<Uuid>,
) -> PageResult {
    let txn = state.db.begin().await?;
    let Some(label) = invites::revoke(&txn, id, Utc::now()).await? else {
        txn.rollback().await?;
        return Ok(render(
            &table(&state.db, Some("Invitation inconnue.".into()), None).await?,
        ));
    };
    audit(&txn, "invitation révoquée", Some(format!("{id} · {label}"))).await?;
    txn.commit().await?;
    Ok(render(
        &table(
            &state.db,
            Some(format!("Invitation de {label} révoquée.")),
            None,
        )
        .await?,
    ))
}
