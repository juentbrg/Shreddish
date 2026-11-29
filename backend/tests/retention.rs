//! Purge des données échues (spec 028 FR-2815).

mod common;

use sea_orm::{ConnectionTrait, DbBackend, Statement};
use shreddish_api::retention::purge;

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
