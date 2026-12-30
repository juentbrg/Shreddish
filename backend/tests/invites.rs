//! Codes d'invitation (spec 031) : activation unique, accès offert, révocation, limites, vrai Postgres.

mod common;

use axum::http::{Method, StatusCode};
use chrono::{Duration, Utc};
use sea_orm::{ConnectionTrait, DbBackend, Statement};
use serde_json::json;
use shreddish_api::invites;
use shreddish_api::security::Rate;

async fn new_code(db: &sea_orm::DatabaseConnection, days: i32) -> String {
    invites::create(db, "Testeur", days, None, Utc::now())
        .await
        .unwrap()
        .code
}

async fn redeem(app: &axum::Router, token: &str, code: &str) -> (StatusCode, serde_json::Value) {
    common::call(
        app,
        Method::POST,
        "/v1/invites/redeem",
        Some(token),
        Some(json!({ "code": code })),
    )
    .await
}

#[tokio::test]
async fn activated_code_opens_ai_like_a_subscription() {
    let (app, db) = common::setup().await;
    let (_, token) = common::register(&app).await;
    // Sans code : abonnement requis.
    let (status, _) = common::call(
        &app,
        Method::POST,
        "/v1/quota/consume",
        Some(&token),
        Some(json!({"kind": "week"})),
    )
    .await;
    assert_eq!(status, StatusCode::PAYMENT_REQUIRED);

    let code = new_code(&db, 30).await;
    // Saisie tolérante : minuscules, tirets.
    let typed = invites::display(&code).to_lowercase();
    let (status, body) = redeem(&app, &token, &typed).await;
    assert_eq!(status, StatusCode::OK, "{body}");
    assert_eq!(body["entitlement"], "subscribed");
    let until: chrono::DateTime<Utc> = body["expires_at"].as_str().unwrap().parse().unwrap();
    assert!(
        (until - (Utc::now() + Duration::days(30)))
            .num_minutes()
            .abs()
            < 5
    );

    let (status, quota) = common::call(&app, Method::GET, "/v1/quota", Some(&token), None).await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(quota["entitlement"], "subscribed");
    assert_eq!(quota["expires_at"], body["expires_at"]);
    let (status, consumed) = common::call(
        &app,
        Method::POST,
        "/v1/quota/consume",
        Some(&token),
        Some(json!({"kind": "week"})),
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{consumed}");

    // Même installation, même code : réponse identique (reprise après coupure).
    let (status, again) = redeem(&app, &token, &code).await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(again["expires_at"], body["expires_at"]);

    // Autre installation : refus, sans dire pourquoi.
    let (_, other) = common::register(&app).await;
    let (status, refused) = redeem(&app, &other, &code).await;
    assert_eq!(status, StatusCode::BAD_REQUEST);
    assert_eq!(refused["error"]["code"], "invite_invalid");
}

#[tokio::test]
async fn concurrent_activations_let_only_one_install_in() {
    let (app, db) = common::setup().await;
    let code = new_code(&db, 30).await;
    let mut tokens = vec![];
    for _ in 0..8 {
        tokens.push(common::register(&app).await.1);
    }
    let attempts = tokens.iter().map(|token| redeem(&app, token, &code));
    let results = futures::future::join_all(attempts).await;
    let ok = results
        .iter()
        .filter(|(status, _)| *status == StatusCode::OK)
        .count();
    assert_eq!(ok, 1, "{results:?}");
    assert!(
        results
            .iter()
            .all(|(status, _)| *status == StatusCode::OK || *status == StatusCode::BAD_REQUEST)
    );
}

#[tokio::test]
async fn revoked_code_stops_access_at_the_next_call() {
    let (app, db) = common::setup().await;
    let (install, token) = common::register(&app).await;
    let code = new_code(&db, 30).await;
    assert_eq!(redeem(&app, &token, &code).await.0, StatusCode::OK);
    let (_, consumed) = common::call(
        &app,
        Method::POST,
        "/v1/quota/consume",
        Some(&token),
        Some(json!({"kind": "week"})),
    )
    .await;
    let ticket: uuid::Uuid = consumed["ticket"]["id"].as_str().unwrap().parse().unwrap();

    let id: uuid::Uuid = db
        .query_one(Statement::from_sql_and_values(
            DbBackend::Postgres,
            "SELECT id FROM invites WHERE install_id = $1",
            [install.into()],
        ))
        .await
        .unwrap()
        .unwrap()
        .try_get("", "id")
        .unwrap();
    assert_eq!(
        invites::revoke(&db, id, Utc::now())
            .await
            .unwrap()
            .as_deref(),
        Some("Testeur")
    );

    // Ticket ouvert avant la révocation : refusé à l'appel suivant.
    let taken = shreddish_api::ticket::take_call(&db, ticket, install, Utc::now()).await;
    assert!(
        matches!(
            taken,
            Err(shreddish_api::error::AppError::SubscriptionRequired)
        ),
        "{taken:?}"
    );
    let (status, _) = common::call(
        &app,
        Method::POST,
        "/v1/quota/consume",
        Some(&token),
        Some(json!({"kind": "meal"})),
    )
    .await;
    assert_eq!(status, StatusCode::PAYMENT_REQUIRED);
    // Révoqué : plus activable, même par son installation.
    assert_eq!(redeem(&app, &token, &code).await.0, StatusCode::BAD_REQUEST);
}

#[tokio::test]
async fn unknown_malformed_and_stale_codes_are_refused_and_never_stored_in_clear() {
    let (app, db) = common::setup().await;
    let (_, token) = common::register(&app).await;
    for code in ["", "ABCD", "ABCD-EFGH-JKMU", &invites::new_code()] {
        let (status, body) = redeem(&app, &token, code).await;
        assert_eq!(status, StatusCode::BAD_REQUEST, "{code}");
        assert_eq!(body["error"]["code"], "invite_invalid");
    }
    // Plus activable 30 jours après sa création.
    let stale = invites::create(&db, "Retard", 30, None, Utc::now() - Duration::days(31))
        .await
        .unwrap();
    assert_eq!(
        redeem(&app, &token, &stale.code).await.0,
        StatusCode::BAD_REQUEST
    );
    // Empreinte seule en base, plus un repère de 4 caractères.
    let row = db
        .query_one(Statement::from_sql_and_values(
            DbBackend::Postgres,
            "SELECT code_hash, hint FROM invites WHERE id = $1",
            [stale.id.into()],
        ))
        .await
        .unwrap()
        .unwrap();
    assert_eq!(
        row.try_get::<Vec<u8>>("", "code_hash").unwrap(),
        invites::code_hash(&stale.code)
    );
    assert_eq!(row.try_get::<String>("", "hint").unwrap(), stale.code[8..]);
}

/// Code chiffré (FR-3101) : réaffichable en attente, effacé à l'activation, jamais en clair en base.
#[tokio::test]
async fn sealed_codes_can_be_revealed_until_activation() {
    let (app, db) = common::setup().await;
    let key = [9; 32];
    let created = invites::create(&db, "Scellé", 30, Some(&key), Utc::now())
        .await
        .unwrap();
    let sealed: Vec<u8> = db
        .query_one(Statement::from_sql_and_values(
            DbBackend::Postgres,
            "SELECT code_sealed FROM invites WHERE id = $1",
            [created.id.into()],
        ))
        .await
        .unwrap()
        .unwrap()
        .try_get("", "code_sealed")
        .unwrap();
    assert!(!sealed.windows(12).any(|w| w == created.code.as_bytes()));
    let revealed = invites::reveal(&db, created.id, &key, Utc::now()).await.unwrap();
    assert_eq!(revealed, Some(("Scellé".into(), created.code.clone())));
    assert_eq!(
        invites::reveal(&db, created.id, &[1; 32], Utc::now()).await.unwrap(),
        None
    );

    let (_, token) = common::register(&app).await;
    assert_eq!(redeem(&app, &token, &created.code).await.0, StatusCode::OK);
    assert_eq!(
        invites::reveal(&db, created.id, &key, Utc::now()).await.unwrap(),
        None
    );
    let cleared: Option<Vec<u8>> = db
        .query_one(Statement::from_sql_and_values(
            DbBackend::Postgres,
            "SELECT code_sealed FROM invites WHERE id = $1",
            [created.id.into()],
        ))
        .await
        .unwrap()
        .unwrap()
        .try_get("", "code_sealed")
        .unwrap();
    assert_eq!(cleared, None);
}

#[tokio::test]
async fn activation_attempts_are_rate_limited_per_install() {
    let mut limits = common::relaxed_limits();
    limits.invites = Rate::per_hour(3);
    let (app, _) = common::setup_limits(limits, None).await;
    let (_, token) = common::register(&app).await;
    for _ in 0..3 {
        assert_eq!(
            redeem(&app, &token, &invites::new_code()).await.0,
            StatusCode::BAD_REQUEST
        );
    }
    let (status, body) = redeem(&app, &token, &invites::new_code()).await;
    assert_eq!(status, StatusCode::TOO_MANY_REQUESTS, "{body}");
    // Autre installation : pas concernée.
    let (_, other) = common::register(&app).await;
    assert_eq!(
        redeem(&app, &other, &invites::new_code()).await.0,
        StatusCode::BAD_REQUEST
    );
}

/// Second code plus court que l'accès en cours : jamais raccourci.
#[tokio::test]
async fn a_shorter_code_never_shortens_the_access() {
    let (app, db) = common::setup().await;
    let (_, token) = common::register(&app).await;
    let long = new_code(&db, 90).await;
    let (_, first) = redeem(&app, &token, &long).await;
    let short = new_code(&db, 7).await;
    let (status, _) = redeem(&app, &token, &short).await;
    assert_eq!(status, StatusCode::OK);
    let (_, quota) = common::call(&app, Method::GET, "/v1/quota", Some(&token), None).await;
    assert_eq!(quota["expires_at"], first["expires_at"]);
}
