//! Démarrage sur une base migrée par une version plus récente (retour arrière du déploiement, spec 032).

mod common;

use sea_orm::{ConnectionTrait, Database, DatabaseConnection};
use shreddish_api::migration::migrate;

async fn fresh(name: &str) -> DatabaseConnection {
    let url = common::database_url();
    let (server, _) = url.rsplit_once('/').unwrap();
    let main = Database::connect(&url).await.unwrap();
    for sql in [
        format!("DROP DATABASE IF EXISTS {name} WITH (FORCE)"),
        format!("CREATE DATABASE {name}"),
    ] {
        main.execute_unprepared(&sql).await.unwrap();
    }
    Database::connect(format!("{server}/{name}")).await.unwrap()
}

#[tokio::test]
async fn older_binary_starts_on_a_newer_schema() {
    let db = fresh("shreddish_test_rollback").await;
    migrate(&db).await.unwrap();
    migrate(&db).await.unwrap();
    db.execute_unprepared(
        "INSERT INTO seaql_migrations (version, applied_at) VALUES ('m29990101_000001_future', 0)",
    )
    .await
    .unwrap();
    migrate(&db).await.unwrap();
    // Version divergente (une migration d'ici manque) : refus clair plutôt qu'un schéma faux.
    db.execute_unprepared(
        "DELETE FROM seaql_migrations WHERE version = 'm20261211_000010_install_last_seen'",
    )
    .await
    .unwrap();
    let error = migrate(&db).await.unwrap_err().to_string();
    assert!(
        error.contains("m20261211_000010_install_last_seen"),
        "{error}"
    );
}
