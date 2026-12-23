//! Spec 028 : back-office (session, CSRF, limite de connexion, accès offert, partenaires, rapport), vrai Postgres.

mod common;

use argon2::Argon2;
use argon2::password_hash::{PasswordHasher, SaltString};
use axum::Router;
use axum::body::Body;
use axum::http::{HeaderMap, Method, Request, StatusCode};
use chrono::Utc;
use http_body_util::BodyExt;
use sea_orm::{ConnectionTrait, DatabaseConnection, DbBackend, Statement};
use shreddish_api::config::AdminConfig;
use tower::ServiceExt;
use uuid::Uuid;

const PASSWORD: &str = "correct horse battery staple";

fn config() -> AdminConfig {
    let salt = SaltString::encode_b64(b"shreddish-tests").unwrap();
    AdminConfig {
        password_hash: Argon2::default()
            .hash_password(PASSWORD.as_bytes(), &salt)
            .unwrap()
            .to_string(),
        apple_commission: 0.15,
        totp_secret: None,
        allowed_networks: vec![],
        invite_key: Some([7; 32]),
        environment: "sandbox".into(),
    }
}

/// Adresse aléatoire : la limite de connexion ne se partage pas entre tests.
fn ip() -> String {
    let n = Uuid::new_v4().as_u128();
    format!("10.{}.{}.{}", (n >> 16) as u8, (n >> 8) as u8, n as u8)
}

struct Page {
    status: StatusCode,
    headers: HeaderMap,
    body: String,
}

async fn send(app: &Router, request: Request<Body>) -> Page {
    let response = app.clone().oneshot(request).await.unwrap();
    let (status, headers) = (response.status(), response.headers().clone());
    let bytes = response.into_body().collect().await.unwrap().to_bytes();
    Page {
        status,
        headers,
        body: String::from_utf8_lossy(&bytes).into_owned(),
    }
}

async fn login(app: &Router, password: &str, client: &str) -> Page {
    let body = format!("password={}", password.replace(' ', "+"));
    send(
        app,
        Request::post("/admin/login")
            .header("content-type", "application/x-www-form-urlencoded")
            .header("x-real-ip", client)
            .body(Body::from(body))
            .unwrap(),
    )
    .await
}

/// Session ouverte : cookie et jeton CSRF (lu dans la page).
struct Session {
    cookie: String,
    csrf: String,
}

async fn open_session(app: &Router) -> Session {
    let page = login(app, PASSWORD, &ip()).await;
    assert_eq!(page.status, StatusCode::SEE_OTHER);
    let set_cookie = page.headers["set-cookie"].to_str().unwrap().to_owned();
    for attribute in ["HttpOnly", "Secure", "SameSite=Strict"] {
        assert!(set_cookie.contains(attribute), "{set_cookie}");
    }
    let cookie = set_cookie.split(';').next().unwrap().to_owned();
    let dashboard = get(app, "/admin/dashboard", Some(&cookie)).await;
    assert_eq!(dashboard.status, StatusCode::OK);
    let marker = "\"X-CSRF-Token\": \"";
    let start = dashboard.body.find(marker).unwrap() + marker.len();
    let csrf = dashboard.body[start..]
        .split('"')
        .next()
        .unwrap()
        .to_owned();
    Session { cookie, csrf }
}

async fn get(app: &Router, path: &str, cookie: Option<&str>) -> Page {
    let mut request = Request::get(path);
    if let Some(cookie) = cookie {
        request = request.header("cookie", cookie);
    }
    send(app, request.body(Body::empty()).unwrap()).await
}

async fn write(
    app: &Router,
    method: Method,
    path: &str,
    session: &Session,
    form: &str,
    csrf: Option<&str>,
) -> Page {
    let mut request = Request::builder()
        .method(method)
        .uri(path)
        .header("cookie", &session.cookie)
        .header("hx-request", "true")
        .header("content-type", "application/x-www-form-urlencoded");
    if let Some(csrf) = csrf {
        request = request.header("x-csrf-token", csrf);
    }
    send(app, request.body(Body::from(form.to_owned())).unwrap()).await
}

async fn exec(db: &DatabaseConnection, sql: &str, values: Vec<sea_orm::Value>) {
    db.execute(Statement::from_sql_and_values(
        DbBackend::Postgres,
        sql,
        values,
    ))
    .await
    .unwrap();
}

#[tokio::test]
async fn back_office_is_absent_without_password() {
    let (app, _) = common::setup().await;
    assert_eq!(
        get(&app, "/admin/login", None).await.status,
        StatusCode::NOT_FOUND
    );
    assert_eq!(
        get(&app, "/admin/dashboard", None).await.status,
        StatusCode::NOT_FOUND
    );
}

#[tokio::test]
async fn pages_require_a_session() {
    let (app, _) = common::setup_admin(config()).await;
    let page = get(&app, "/admin/dashboard", None).await;
    assert_eq!(page.status, StatusCode::SEE_OTHER);
    assert_eq!(page.headers["location"], "/admin/login");
    // htmx : redirection côté client.
    let request = Request::get("/admin/subscribers")
        .header("hx-request", "true")
        .body(Body::empty())
        .unwrap();
    let page = send(&app, request).await;
    assert_eq!(page.status, StatusCode::UNAUTHORIZED);
    assert_eq!(page.headers["hx-redirect"], "/admin/login");
    // Cookie inventé.
    let page = get(
        &app,
        "/admin/dashboard",
        Some("__Host-shreddish_admin=forged"),
    )
    .await;
    assert_eq!(page.status, StatusCode::SEE_OTHER);
}

#[tokio::test]
async fn wrong_password_and_attempt_limit() {
    let (app, _) = common::setup_admin(config()).await;
    let client = ip();
    for _ in 0..5 {
        assert_eq!(
            login(&app, "wrong", &client).await.status,
            StatusCode::UNAUTHORIZED
        );
    }
    // Sixième essai refusé, même avec le bon mot de passe.
    assert_eq!(
        login(&app, PASSWORD, &client).await.status,
        StatusCode::TOO_MANY_REQUESTS
    );
    // Autre adresse : pas concernée.
    assert_eq!(
        login(&app, PASSWORD, &ip()).await.status,
        StatusCode::SEE_OTHER
    );
}

#[tokio::test]
async fn writes_require_the_csrf_token() {
    let (app, _) = common::setup_admin(config()).await;
    let session = open_session(&app).await;
    let name = format!("Partenaire {}", Uuid::new_v4());
    let form = format!("id=&name={}&offers=CODE1&rate=20", name.replace(' ', "+"));
    assert_eq!(
        write(&app, Method::POST, "/admin/partners", &session, &form, None)
            .await
            .status,
        StatusCode::FORBIDDEN
    );
    assert_eq!(
        write(
            &app,
            Method::POST,
            "/admin/partners",
            &session,
            &form,
            Some("wrong")
        )
        .await
        .status,
        StatusCode::FORBIDDEN
    );
    let page = write(
        &app,
        Method::POST,
        "/admin/partners",
        &session,
        &form,
        Some(&session.csrf),
    )
    .await;
    assert_eq!(page.status, StatusCode::OK);
    assert!(page.body.contains(&name));
}

#[tokio::test]
async fn granted_access_subscribes_the_install_and_is_audited() {
    let (app, db) = common::setup_admin(config()).await;
    let session = open_session(&app).await;
    let (install, _) = common::register(&app).await;
    let form = format!("install={install}&days=10&reason=Test+presse");
    let page = write(
        &app,
        Method::POST,
        "/admin/grants",
        &session,
        &form,
        Some(&session.csrf),
    )
    .await;
    assert_eq!(page.status, StatusCode::OK);
    assert!(page.body.contains(&install.to_string()));
    let row = db
        .query_one(Statement::from_sql_and_values(
            DbBackend::Postgres,
            "SELECT entitlement FROM installs WHERE id = $1",
            [install.into()],
        ))
        .await
        .unwrap()
        .unwrap();
    assert_eq!(
        row.try_get::<String>("", "entitlement").unwrap(),
        "subscribed"
    );

    let page = write(
        &app,
        Method::DELETE,
        &format!("/admin/grants/{install}"),
        &session,
        "",
        Some(&session.csrf),
    )
    .await;
    assert_eq!(page.status, StatusCode::OK);
    let row = db
        .query_one(Statement::from_sql_and_values(
            DbBackend::Postgres,
            "SELECT entitlement, (SELECT count(*) FROM admin_audit WHERE target LIKE $2) AS audits FROM installs WHERE id = $1",
            [install.into(), format!("{install}%").into()],
        ))
        .await
        .unwrap()
        .unwrap();
    assert_eq!(row.try_get::<String>("", "entitlement").unwrap(), "none");
    assert_eq!(row.try_get::<i64>("", "audits").unwrap(), 2);

    // Installation inconnue : refus sans effet.
    let form = format!("install={}&days=10&reason=Test", Uuid::new_v4());
    let page = write(
        &app,
        Method::POST,
        "/admin/grants",
        &session,
        &form,
        Some(&session.csrf),
    )
    .await;
    assert!(page.body.contains("Installation inconnue."));
}

#[tokio::test]
async fn partner_report_shows_codes_subscribers_revenue_and_commission() {
    let (app, db) = common::setup_admin(config()).await;
    let session = open_session(&app).await;
    let offer = format!("LEA{}", Uuid::new_v4().simple());
    let name = format!("Léa {}", &offer[3..11]);
    let form = format!("id=&name={}&offers={offer}&rate=20", name.replace(' ', "+"));
    assert_eq!(
        write(
            &app,
            Method::POST,
            "/admin/partners",
            &session,
            &form,
            Some(&session.csrf)
        )
        .await
        .status,
        StatusCode::OK
    );

    // Abonné acquis par le code du partenaire, payé ce mois : 4,99 €.
    let original = format!("2000{}", Uuid::new_v4().simple());
    let now = Utc::now();
    exec(
        &db,
        "INSERT INTO subscriptions (original_transaction_id, environment, product_id, last_transaction_id,
            first_purchase_at, expires_at, offer_type, offer_identifier, acquisition_offer, price_milli, currency,
            last_signed_at)
         VALUES ($1, 'sandbox', 'app.shreddish.monthly', $1, $2, $3, 3, $4, $4, 4990, 'EUR', $2)",
        vec![original.clone().into(), now.into(), (now + chrono::Duration::days(30)).into(), offer.clone().into()],
    )
    .await;
    exec(
        &db,
        "INSERT INTO subscription_events (notification_uuid, original_transaction_id, notification_type, signed_at,
            transaction_id, offer_type, offer_identifier, price_milli, currency)
         VALUES ($1, $2, 'SUBSCRIBED', $3, $2, 3, $4, 4990, 'EUR'),
                ($5, $2, 'OFFER_REDEEMED', $3, $2, 3, $4, 4990, 'EUR')",
        vec![
            Uuid::new_v4().to_string().into(),
            original.clone().into(),
            now.into(),
            offer.clone().into(),
            Uuid::new_v4().to_string().into(),
        ],
    )
    .await;

    let page = get(&app, "/admin/report", Some(&session.cookie)).await;
    assert_eq!(page.status, StatusCode::OK);
    let row = page
        .body
        .split("<tr>")
        .find(|row| row.contains(&name))
        .expect("ligne du partenaire");
    // Un code utilisé, un abonné actif, un seul paiement (deux notifications pour la même transaction).
    assert!(
        row.contains("<td>1</td><td>1</td><td>EUR</td><td>1</td>"),
        "{row}"
    );
    assert!(row.contains("4.99 EUR"), "{row}"); // brut
    assert!(row.contains("4.24 EUR"), "{row}"); // net : 4,99 × 0,85
    assert!(row.contains("0.85 EUR"), "{row}"); // commission : 20 % du net

    // Fiche de l'abonné.
    let page = get(
        &app,
        &format!("/admin/subscribers/{original}"),
        Some(&session.cookie),
    )
    .await;
    assert_eq!(page.status, StatusCode::OK);
    assert!(page.body.contains(&offer));
}

/// Paiement remboursé le même mois : revenu nul, pas négatif.
#[tokio::test]
async fn same_month_refund_nets_to_zero() {
    let (app, db) = common::setup_admin(config()).await;
    let session = open_session(&app).await;
    let offer = format!("REF{}", Uuid::new_v4().simple());
    let name = format!("Rembourse {}", &offer[3..11]);
    let form = format!("id=&name={}&offers={offer}&rate=10", name.replace(' ', "+"));
    assert_eq!(
        write(
            &app,
            Method::POST,
            "/admin/partners",
            &session,
            &form,
            Some(&session.csrf)
        )
        .await
        .status,
        StatusCode::OK
    );
    let original = format!("2000{}", Uuid::new_v4().simple());
    let now = Utc::now();
    exec(
        &db,
        "INSERT INTO subscriptions (original_transaction_id, environment, product_id, last_transaction_id,
            first_purchase_at, expires_at, revoked_at, offer_type, offer_identifier, acquisition_offer, price_milli,
            currency, last_signed_at)
         VALUES ($1, 'sandbox', 'app.shreddish.monthly', $1, $2, $3, $2, 3, $4, $4, 4990, 'EUR', $2)",
        vec![original.clone().into(), now.into(), (now + chrono::Duration::days(30)).into(), offer.clone().into()],
    )
    .await;
    exec(
        &db,
        "INSERT INTO subscription_events (notification_uuid, original_transaction_id, notification_type, signed_at,
            transaction_id, offer_type, offer_identifier, price_milli, currency)
         VALUES ($1, $2, 'SUBSCRIBED', $3, $2, 3, $4, 4990, 'EUR'), ($5, $2, 'REFUND', $3, $2, 3, $4, 4990, 'EUR')",
        vec![
            Uuid::new_v4().to_string().into(),
            original.clone().into(),
            now.into(),
            offer.clone().into(),
            Uuid::new_v4().to_string().into(),
        ],
    )
    .await;
    let page = get(&app, "/admin/report", Some(&session.cookie)).await;
    let row = page
        .body
        .split("<tr>")
        .find(|row| row.contains(&name))
        .expect("ligne du partenaire");
    assert!(row.contains("0.00 EUR"), "{row}");
    assert!(!row.contains("-4.99"), "{row}");
}

/// Page Statistiques : chiffres clés et graphiques SVG rendus par le serveur.
#[tokio::test]
async fn statistics_page_renders_charts() {
    let (app, _) = common::setup_admin(config()).await;
    let session = open_session(&app).await;
    let page = get(&app, "/admin/stats", Some(&session.cookie)).await;
    assert_eq!(page.status, StatusCode::OK);
    for expected in [
        "MRR",
        "ARR",
        "Churn mensuel",
        "Conversion des essais",
        "<svg class=\"chart\"",
    ] {
        assert!(page.body.contains(expected), "{expected}");
    }
    assert_eq!(page.body.matches("<svg class=\"chart\"").count(), 4);
}

#[tokio::test]
async fn platforms_are_badged_and_counted() {
    let (app, db) = common::setup_admin(config()).await;
    let (status, body) = common::call(
        &app,
        Method::POST,
        "/v1/installs",
        None,
        Some(serde_json::json!({ "platform": "android" })),
    )
    .await;
    assert_eq!(status, StatusCode::CREATED);
    let token = body["token"].as_str().unwrap().to_owned();
    let purchase = format!("dev-play:30:{}", Uuid::new_v4());
    let (status, _) = common::call(
        &app,
        Method::POST,
        "/v1/entitlements/verify",
        Some(&token),
        Some(serde_json::json!({ "store": "google_play", "purchase_token": purchase })),
    )
    .await;
    assert_eq!(status, StatusCode::OK);
    // Back-office des tests : bac à sable.
    exec(
        &db,
        "UPDATE subscriptions SET environment = 'sandbox' WHERE original_transaction_id = $1",
        vec![format!("gp:{purchase}").into()],
    )
    .await;
    let session = open_session(&app).await;
    let dashboard = get(&app, "/admin/dashboard", Some(&session.cookie)).await;
    assert!(
        dashboard.body.contains("badge android"),
        "pastille Android absente"
    );
    assert!(dashboard.body.contains("Par plateforme"));
    let list = get(
        &app,
        "/admin/subscribers?store=google_play",
        Some(&session.cookie),
    )
    .await;
    assert!(list.body.contains(&purchase));
    assert!(list.body.contains("Google Play"));
    let ios_only = get(
        &app,
        "/admin/subscribers?store=app_store",
        Some(&session.cookie),
    )
    .await;
    assert!(!ios_only.body.contains(&purchase));
}

/// Invitations (spec 031 FR-3106) : code montré une fois à la création, nom, activation visible, révocation,
/// audit.
#[tokio::test]
async fn invites_are_created_listed_and_revoked() {
    let (app, db) = common::setup_admin(config()).await;
    let session = open_session(&app).await;
    let label = format!("Testeur {}", Uuid::new_v4().simple());
    let form = format!("label={}&days=45", label.replace(' ', "+"));
    let page = write(
        &app,
        Method::POST,
        "/admin/invites",
        &session,
        &form,
        Some(&session.csrf),
    )
    .await;
    assert_eq!(page.status, StatusCode::OK);
    assert!(page.body.contains(&label));
    let marker = "<code id=\"new-code\">";
    let start = page.body.find(marker).unwrap() + marker.len();
    let code = page.body[start..start + 14].to_owned();
    assert_eq!(
        shreddish_api::invites::normalize(&code).map(|c| c.len()),
        Some(12),
        "{code}"
    );
    // Liste suivante : plus de code en clair, mais réaffichable tant qu'il est en attente.
    let list = get(&app, "/admin/invites", Some(&session.cookie)).await;
    assert!(list.body.contains(&label) && list.body.contains("En attente"));
    assert!(!list.body.contains(&code));
    let pending: Uuid = db
        .query_one(Statement::from_sql_and_values(
            DbBackend::Postgres,
            "SELECT id FROM invites WHERE label = $1",
            [label.clone().into()],
        ))
        .await
        .unwrap()
        .unwrap()
        .try_get("", "id")
        .unwrap();
    assert!(list.body.contains(&format!("/admin/invites/{pending}/reveal")));
    let page = write(
        &app,
        Method::POST,
        &format!("/admin/invites/{pending}/reveal"),
        &session,
        "",
        Some(&session.csrf),
    )
    .await;
    assert_eq!(page.status, StatusCode::OK);
    assert!(page.body.contains(&format!("<code id=\"new-code\">{code}</code>")));

    let (install, token) = common::register(&app).await;
    let (status, _) = common::call(
        &app,
        Method::POST,
        "/v1/invites/redeem",
        Some(&token),
        Some(serde_json::json!({ "code": code })),
    )
    .await;
    assert_eq!(status, StatusCode::OK);
    let list = get(&app, "/admin/invites", Some(&session.cookie)).await;
    assert!(list.body.contains(&install.to_string()[..8]));
    assert!(list.body.contains("Actif"));
    // Activé : plus réaffichable.
    assert!(!list.body.contains(&format!("/admin/invites/{pending}/reveal")));
    let page = write(
        &app,
        Method::POST,
        &format!("/admin/invites/{pending}/reveal"),
        &session,
        "",
        Some(&session.csrf),
    )
    .await;
    assert!(!page.body.contains(&code));

    let id: Uuid = db
        .query_one(Statement::from_sql_and_values(
            DbBackend::Postgres,
            "SELECT id FROM invites WHERE label = $1",
            [label.clone().into()],
        ))
        .await
        .unwrap()
        .unwrap()
        .try_get("", "id")
        .unwrap();
    // Sans jeton CSRF : refus.
    let page = write(
        &app,
        Method::POST,
        &format!("/admin/invites/{id}/revoke"),
        &session,
        "",
        None,
    )
    .await;
    assert_ne!(page.status, StatusCode::OK);
    let page = write(
        &app,
        Method::POST,
        &format!("/admin/invites/{id}/revoke"),
        &session,
        "",
        Some(&session.csrf),
    )
    .await;
    assert_eq!(page.status, StatusCode::OK);
    assert!(page.body.contains("Révoqué"));
    let row = db
        .query_one(Statement::from_sql_and_values(
            DbBackend::Postgres,
            "SELECT entitlement, (SELECT count(*) FROM admin_audit WHERE target LIKE $2) AS audits FROM installs WHERE id = $1",
            [install.into(), format!("{id}%").into()],
        ))
        .await
        .unwrap()
        .unwrap();
    assert_eq!(row.try_get::<String>("", "entitlement").unwrap(), "none");
    assert_eq!(row.try_get::<i64>("", "audits").unwrap(), 3);
}

#[tokio::test]
async fn ai_page_lists_spend_and_flagged_installs_and_clears_a_flag() {
    // Spec 032 S-14 : coût du jour par installation, installations signalées, levée journalisée.
    let (app, db) = common::setup_admin(config()).await;
    let session = open_session(&app).await;
    let (install, _) = common::register(&app).await;
    exec(
        &db,
        "UPDATE installs SET ai_flagged_at = now(), ai_flagged_until = now() + interval '1 day',
            ai_flag_reason = 'débit' WHERE id = $1",
        vec![install.into()],
    )
    .await;
    exec(
        &db,
        "INSERT INTO ai_spend (scope, key, day, calls, input_tokens, cached_tokens, output_tokens)
         VALUES ('install', $1, $2, 7, 1000, 0, 2000000)",
        vec![install.to_string().into(), Utc::now().date_naive().into()],
    )
    .await;
    exec(
        &db,
        "INSERT INTO ai_reports (id, install_id, reason, content) VALUES ($1, $1, 'dangerous', '<b>Poulet cru</b>')",
        vec![install.into()],
    )
    .await;
    let page = get(&app, "/admin/ai", Some(&session.cookie)).await;
    assert!(page.body.contains("Dangereux ou immangeable"));
    assert!(!page.body.contains("<b>Poulet cru</b>"), "contenu échappé");
    let page = write(
        &app,
        Method::POST,
        &format!("/admin/ai/reports/{install}/done"),
        &session,
        "",
        Some(&session.csrf),
    )
    .await;
    assert!(!page.body.contains(&format!("/admin/ai/reports/{install}/done")));
    let page = get(&app, "/admin/ai", Some(&session.cookie)).await;
    assert_eq!(page.status, StatusCode::OK);
    assert!(page.body.contains(&format!("/admin/ai/{install}/clear")));
    // 2 M tokens de sortie à 0,50 $ le million : 1,000 $.
    assert!(page.body.contains("1.000 $"), "{}", page.body);

    let page = write(
        &app,
        Method::POST,
        &format!("/admin/ai/{install}/clear"),
        &session,
        "",
        Some(&session.csrf),
    )
    .await;
    assert_eq!(page.status, StatusCode::OK);
    assert!(page.body.contains("Signalement levé."));
    let row = db
        .query_one(Statement::from_sql_and_values(
            DbBackend::Postgres,
            "SELECT ai_flagged_until IS NULL AS cleared,
                (SELECT count(*) FROM admin_audit WHERE target = $2) AS audits
             FROM installs WHERE id = $1",
            [install.into(), install.to_string().into()],
        ))
        .await
        .unwrap()
        .unwrap();
    assert!(row.try_get::<bool>("", "cleared").unwrap());
    assert_eq!(row.try_get::<i64>("", "audits").unwrap(), 1);
}
