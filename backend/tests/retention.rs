//! Purge des données échues (spec 028 FR-2815).

mod common;

use sea_orm::{ConnectionTrait, DbBackend, Statement};
use shreddish_api::retention::purge;

/// Chaque purge vide toutes les données échues : les tests qui purgent passent un par un.
static SERIAL: tokio::sync::Mutex<()> = tokio::sync::Mutex::const_new(());

async fn exec(db: &sea_orm::DatabaseConnection, sql: &str) {
    db.execute(Statement::from_string(DbBackend::Postgres, sql))
        .await
        .unwrap();
}

async fn count(db: &sea_orm::DatabaseConnection, sql: &str) -> i64 {
    let row = db
        .query_one(Statement::from_string(DbBackend::Postgres, sql))
        .await
        .unwrap()
        .unwrap();
    row.try_get_by_index(0).unwrap()
}

#[tokio::test]
async fn purges_only_data_past_retention() {
    let _serial = SERIAL.lock().await;
    let (_app, db) = common::setup().await;
    let ids = [
        "ret-old",
        "ret-recent",
        "ret-active",
        "ret-grace",
        "ret-open",
    ];
    let list = ids.map(|id| format!("'{id}'")).join(",");
    exec(
        &db,
        &format!("DELETE FROM subscription_events WHERE original_transaction_id IN ({list})"),
    )
    .await;
    exec(
        &db,
        &format!("DELETE FROM subscriptions WHERE original_transaction_id IN ({list})"),
    )
    .await;
    // (identifiant, expiration, fin du délai de grâce)
    for (id, expires, grace) in [
        ("ret-old", "now() - interval '26 months'", "NULL"),
        ("ret-recent", "now() - interval '24 months'", "NULL"),
        ("ret-active", "now() + interval '1 month'", "NULL"),
        (
            "ret-grace",
            "now() - interval '26 months'",
            "now() - interval '24 months'",
        ),
        ("ret-open", "NULL", "NULL"),
    ] {
        exec(
            &db,
            &format!(
                "INSERT INTO subscriptions (original_transaction_id, environment, product_id, last_transaction_id,
                    expires_at, grace_expires_at, last_signed_at)
                 VALUES ('{id}', 'Sandbox', 'p', 't', {expires}, {grace}, now())"
            ),
        )
        .await;
        exec(
            &db,
            &format!(
                "INSERT INTO subscription_events (notification_uuid, original_transaction_id, notification_type, signed_at)
                 VALUES ('{id}-event', '{id}', 'DID_RENEW', now() - interval '30 months')"
            ),
        )
        .await;
    }
    let purged = purge(&db).await.unwrap();
    assert!(purged.subscriptions >= 1 && purged.events >= 1);
    let left = count(
        &db,
        &format!("SELECT count(*) FROM subscriptions WHERE original_transaction_id IN ({list})"),
    )
    .await;
    assert_eq!(
        left, 4,
        "seul l'abonnement fini depuis plus de 25 mois part"
    );
    assert_eq!(
        count(
            &db,
            "SELECT count(*) FROM subscriptions WHERE original_transaction_id = 'ret-old'"
        )
        .await,
        0
    );
    assert_eq!(
        count(
            &db,
            "SELECT count(*) FROM subscription_events WHERE original_transaction_id = 'ret-old'"
        )
        .await,
        0
    );
    assert_eq!(
        count(
            &db,
            &format!(
                "SELECT count(*) FROM subscription_events WHERE original_transaction_id IN ({list})"
            )
        )
        .await,
        4
    );
    // Relancer ne supprime rien de plus.
    let again = purge(&db).await.unwrap();
    assert_eq!((again.subscriptions, again.events), (0, 0));
}

/// Installation créée il y a 30 mois, dernière requête à `last_seen`.
async fn install(db: &sea_orm::DatabaseConnection, last_seen: &str) -> uuid::Uuid {
    let id = uuid::Uuid::new_v4();
    exec(
        db,
        &format!(
            "INSERT INTO installs (id, token_hash, created_at, last_seen_at)
             VALUES ('{id}', uuid_send(gen_random_uuid()), now() - interval '30 months', {last_seen})"
        ),
    )
    .await;
    id
}

async fn installs_left(db: &sea_orm::DatabaseConnection, id: uuid::Uuid) -> i64 {
    count(
        db,
        &format!("SELECT count(*) FROM installs WHERE id = '{id}'"),
    )
    .await
}

/// Code d'invitation (fin d'activation, activation, fin d'accès, révocation), lié ou non à une installation.
async fn invite(
    db: &sea_orm::DatabaseConnection,
    install: Option<uuid::Uuid>,
    activate_before: &str,
    access_until: &str,
    revoked: &str,
) -> uuid::Uuid {
    let id = uuid::Uuid::new_v4();
    let install = install.map_or("NULL".into(), |i| format!("'{i}'"));
    let activated = if access_until == "NULL" {
        "NULL"
    } else {
        "now() - interval '40 months'"
    };
    exec(
        db,
        &format!(
            "INSERT INTO invites (id, code_hash, hint, label, access_days, created_at, activate_before, install_id,
                activated_at, access_until, revoked_at)
             VALUES ('{id}', uuid_send(gen_random_uuid()), 'ABCD', 'Test', 30, now() - interval '40 months',
                {activate_before}, {install}, {activated}, {access_until}, {revoked})"
        ),
    )
    .await;
    id
}

#[tokio::test]
async fn purges_inactive_installs_unless_something_kept_depends_on_them() {
    let _serial = SERIAL.lock().await;
    let (_app, db) = common::setup().await;
    let old = "now() - interval '25 months'";

    // Inactive, rien n'en dépend : supprimée avec ses compteurs et tickets.
    let gone = install(&db, old).await;
    exec(&db, &format!("INSERT INTO ai_usage (install_id, day, kind, count) VALUES ('{gone}', current_date, 'week', 1)")).await;
    exec(
        &db,
        &format!(
            "INSERT INTO ai_tickets (id, install_id, kind, max_calls, expires_at)
        VALUES (gen_random_uuid(), '{gone}', 'week', 1, now() + interval '1 day')"
        ),
    )
    .await;
    // Active il y a 23 mois : gardée.
    let recent = install(&db, "now() - interval '23 months'").await;
    // Liée à un abonnement encore conservé (fini il y a 10 mois) : gardée.
    let subscribed = install(&db, old).await;
    // Liée à un abonnement fini il y a 26 mois : l'abonnement part, l'installation aussi.
    let lapsed = install(&db, old).await;
    let (kept_sub, old_sub) = (
        format!("ret-kept-{subscribed}"),
        format!("ret-old-{lapsed}"),
    );
    for (sub, expires, inst) in [
        (&kept_sub, "now() - interval '10 months'", subscribed),
        (&old_sub, "now() - interval '26 months'", lapsed),
    ] {
        exec(&db, &format!(
            "INSERT INTO subscriptions (original_transaction_id, environment, product_id, last_transaction_id,
                expires_at, last_signed_at) VALUES ('{sub}', 'Sandbox', 'p', 't', {expires}, now())")).await;
        exec(&db, &format!(
            "INSERT INTO install_subscriptions (install_id, original_transaction_id) VALUES ('{inst}', '{sub}')")).await;
    }
    // Code d'invitation actif : gardée ; code échu : supprimée, code gardé sans elle.
    let invited = install(&db, old).await;
    invite(
        &db,
        Some(invited),
        "now() - interval '39 months'",
        "now() + interval '1 day'",
        "NULL",
    )
    .await;
    let ex_invited = install(&db, old).await;
    let ex_invite = invite(
        &db,
        Some(ex_invited),
        "now() - interval '39 months'",
        "now() - interval '1 day'",
        "NULL",
    )
    .await;
    // Accès offert en cours : gardée ; échu : supprimée.
    let granted = install(&db, old).await;
    let ex_granted = install(&db, old).await;
    for (inst, until) in [
        (granted, "now() + interval '1 day'"),
        (ex_granted, "now() - interval '1 day'"),
    ] {
        exec(&db, &format!(
            "INSERT INTO install_grants (install_id, expires_at, reason) VALUES ('{inst}', {until}, 'test')")).await;
    }

    let purged = purge(&db).await.unwrap();
    assert!(purged.installs >= 4);
    for id in [gone, lapsed, ex_invited, ex_granted] {
        assert_eq!(installs_left(&db, id).await, 0, "{id} aurait dû partir");
    }
    for id in [recent, subscribed, invited, granted] {
        assert_eq!(installs_left(&db, id).await, 1, "{id} aurait dû rester");
    }
    for table in ["ai_usage", "ai_tickets"] {
        assert_eq!(
            count(
                &db,
                &format!("SELECT count(*) FROM {table} WHERE install_id = '{gone}'")
            )
            .await,
            0
        );
    }
    assert_eq!(
        count(
            &db,
            &format!(
                "SELECT count(*) FROM subscriptions WHERE original_transaction_id = '{old_sub}'"
            )
        )
        .await,
        0
    );
    assert_eq!(
        count(
            &db,
            &format!(
                "SELECT count(*) FROM subscriptions WHERE original_transaction_id = '{kept_sub}'"
            )
        )
        .await,
        1
    );
    assert_eq!(
        count(
            &db,
            &format!(
                "SELECT count(*) FROM invites WHERE id = '{ex_invite}' AND install_id IS NULL"
            )
        )
        .await,
        1
    );
    for id in [recent, subscribed, invited, granted] {
        exec(&db, &format!("DELETE FROM installs WHERE id = '{id}'")).await;
    }
    exec(
        &db,
        &format!("DELETE FROM subscriptions WHERE original_transaction_id = '{kept_sub}'"),
    )
    .await;
}

#[tokio::test]
async fn purges_invites_25_months_after_their_end() {
    let _serial = SERIAL.lock().await;
    let (_app, db) = common::setup().await;
    let (past, kept, future) = (
        "now() - interval '26 months'",
        "now() - interval '24 months'",
        "now() + interval '1 day'",
    );
    let long_ago = "now() - interval '39 months'";
    // (fin d'activation, fin d'accès, révocation, purgé)
    let cases = [
        // Révoqué : la révocation compte, même avant la fin de l'accès.
        (long_ago, future, past, true),
        (long_ago, past, kept, false),
        // Activé : fin de l'accès.
        (long_ago, past, "NULL", true),
        (long_ago, kept, "NULL", false),
        // Jamais activé : fin du délai d'activation.
        (past, "NULL", "NULL", true),
        (kept, "NULL", "NULL", false),
        (future, "NULL", "NULL", false),
    ];
    let mut ids = Vec::new();
    for (activate_before, until, revoked, _) in cases {
        ids.push(invite(&db, None, activate_before, until, revoked).await);
    }
    let purged = purge(&db).await.unwrap();
    assert!(purged.invites >= 3);
    for (id, (.., gone)) in ids.iter().zip(cases) {
        let left = count(
            &db,
            &format!("SELECT count(*) FROM invites WHERE id = '{id}'"),
        )
        .await;
        assert_eq!(left, i64::from(!gone), "code {id}");
    }
    let list = ids
        .iter()
        .map(|id| format!("'{id}'"))
        .collect::<Vec<_>>()
        .join(",");
    exec(&db, &format!("DELETE FROM invites WHERE id IN ({list})")).await;
}

#[tokio::test]
async fn purges_old_audit_entries() {
    let _serial = SERIAL.lock().await;
    let (_app, db) = common::setup().await;
    exec(
        &db,
        "INSERT INTO admin_audit (at, action, target) VALUES
        (now() - interval '26 months', 'test-retention', 'old'),
        (now() - interval '24 months', 'test-retention', 'kept')",
    )
    .await;
    let purged = purge(&db).await.unwrap();
    assert!(purged.audit >= 1);
    assert_eq!(
        count(
            &db,
            "SELECT count(*) FROM admin_audit WHERE action = 'test-retention' AND target = 'old'"
        )
        .await,
        0
    );
    assert_eq!(
        count(
            &db,
            "SELECT count(*) FROM admin_audit WHERE action = 'test-retention' AND target = 'kept'"
        )
        .await,
        1
    );
    exec(
        &db,
        "DELETE FROM admin_audit WHERE action = 'test-retention'",
    )
    .await;
}

#[tokio::test]
async fn purges_subscription_counters_and_spend_after_90_days() {
    // Spec 032 S-14 : compteurs par abonnement et tokens consommés, 90 jours comme ceux des installations.
    let _serial = SERIAL.lock().await;
    let (_app, db) = common::setup().await;
    let key = format!("ret-spend-{}", uuid::Uuid::new_v4());
    for day in ["current_date - 91", "current_date"] {
        exec(
            &db,
            &format!(
                "INSERT INTO ai_subscription_usage (original_transaction_id, day, kind, count)
                 VALUES ('{key}', {day}, 'week', 1)"
            ),
        )
        .await;
        exec(
            &db,
            &format!(
                "INSERT INTO ai_spend (scope, key, day, calls, output_tokens)
                 VALUES ('subscription', '{key}', {day}, 1, 10)"
            ),
        )
        .await;
    }
    purge(&db).await.unwrap();
    for table in [
        "ai_subscription_usage WHERE original_transaction_id",
        "ai_spend WHERE key",
    ] {
        assert_eq!(
            count(&db, &format!("SELECT count(*) FROM {table} = '{key}'")).await,
            1,
            "{table}"
        );
    }
}

#[tokio::test]
async fn authenticated_requests_mark_activity_once_a_day() {
    let (app, db) = common::setup().await;
    let (id, token) = common::register(&app).await;
    let seen = || async {
        let row = db
            .query_one(Statement::from_string(DbBackend::Postgres,
                format!("SELECT to_char(last_seen_at, 'YYYY-MM-DD HH24:MI:SS.US') FROM installs WHERE id = '{id}'")))
            .await.unwrap().unwrap();
        row.try_get_by_index::<String>(0).unwrap()
    };
    exec(
        &db,
        &format!("UPDATE installs SET last_seen_at = now() - interval '3 days' WHERE id = '{id}'"),
    )
    .await;
    let before = seen().await;
    let (status, _) = common::call(
        &app,
        axum::http::Method::GET,
        "/v1/quota",
        Some(&token),
        None,
    )
    .await;
    assert!(status.is_success());
    let after = seen().await;
    assert_ne!(before, after, "premier appel du jour : activité notée");
    assert_eq!(count(&db, &format!(
        "SELECT count(*) FROM installs WHERE id = '{id}' AND last_seen_at > now() - interval '1 minute'")).await, 1);
    let (status, _) = common::call(
        &app,
        axum::http::Method::GET,
        "/v1/quota",
        Some(&token),
        None,
    )
    .await;
    assert!(status.is_success());
    assert_eq!(
        seen().await,
        after,
        "appel suivant le même jour : pas d'écriture"
    );
}
