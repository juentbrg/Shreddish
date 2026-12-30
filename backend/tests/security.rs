//! Spec 028 FR-2811 : protections du back-office et de l'API (en-têtes, débit, TOTP, origine, inactivité,
//! adresses autorisées, taille des requêtes), vrai Postgres.

mod common;

use argon2::Argon2;
use argon2::password_hash::{PasswordHasher, SaltString};
use axum::Router;
use axum::body::Body;
use axum::http::{HeaderMap, Request, StatusCode};
use http_body_util::BodyExt;
use sea_orm::{ConnectionTrait, DbBackend, Statement};
use shreddish_api::config::AdminConfig;
use shreddish_api::security::{Network, Rate};
use shreddish_api::totp;
use tower::ServiceExt;
use uuid::Uuid;

const PASSWORD: &str = "correct horse battery staple";
const SECRET: &[u8] = b"12345678901234567890";

fn config(totp_secret: Option<&[u8]>, allowed: &[&str]) -> AdminConfig {
    let salt = SaltString::encode_b64(b"shreddish-tests").unwrap();
    AdminConfig {
        password_hash: Argon2::default()
            .hash_password(PASSWORD.as_bytes(), &salt)
            .unwrap()
            .to_string(),
        apple_commission: 0.15,
        totp_secret: totp_secret.map(<[u8]>::to_vec),
        allowed_networks: allowed.iter().map(|n| Network::parse(n).unwrap()).collect(),
        invite_key: None,
        environment: "sandbox".into(),
    }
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

fn ip() -> String {
    let n = Uuid::new_v4().as_u128();
    format!("10.{}.{}.{}", (n >> 16) as u8, (n >> 8) as u8, n as u8)
}

async fn login(app: &Router, client: &str, code: &str, site: Option<&str>) -> Page {
    let mut request = Request::post("/admin/login")
        .header("content-type", "application/x-www-form-urlencoded")
        .header("x-real-ip", client);
    if let Some(site) = site {
        request = request.header("sec-fetch-site", site);
    }
    let body = format!("password={}&code={code}", PASSWORD.replace(' ', "+"));
    send(app, request.body(Body::from(body)).unwrap()).await
}

fn cookie(page: &Page) -> String {
    page.headers["set-cookie"]
        .to_str()
        .unwrap()
        .split(';')
        .next()
        .unwrap()
        .to_owned()
}

fn current_code() -> String {
    let now = chrono::Utc::now().timestamp() as u64;
    format!("{:06}", totp::code(SECRET, now / 30))
}

#[tokio::test]
async fn admin_pages_send_strict_security_headers() {
    let (app, _) = common::setup_admin(config(None, &[])).await;
    let page = send(
        &app,
        Request::get("/admin/login")
            .header("x-real-ip", ip())
            .body(Body::empty())
            .unwrap(),
    )
    .await;
    assert_eq!(page.status, StatusCode::OK);
    let csp = page.headers["content-security-policy"].to_str().unwrap();
    for directive in [
        "default-src 'none'",
        "script-src 'self'",
        "frame-ancestors 'none'",
        "form-action 'self'",
    ] {
        assert!(csp.contains(directive), "{csp}");
    }
    assert!(!csp.contains("unsafe"), "{csp}");
    assert_eq!(page.headers["x-frame-options"], "DENY");
    assert_eq!(page.headers["x-content-type-options"], "nosniff");
    assert_eq!(page.headers["referrer-policy"], "no-referrer");
    assert!(page.headers.contains_key("strict-transport-security"));
    assert_eq!(page.headers["cache-control"], "no-store");
    // Aucun script ni gestionnaire inline (bloqués par la politique de toute façon).
    assert!(
        !page.body.contains("<script>")
            && !page.body.contains("onclick")
            && !page.body.contains("hx-on")
    );
}

#[tokio::test]
async fn totp_is_required_and_single_use() {
    let (app, db) = common::setup_admin(config(Some(SECRET), &[])).await;
    let page = send(
        &app,
        Request::get("/admin/login")
            .header("x-real-ip", ip())
            .body(Body::empty())
            .unwrap(),
    )
    .await;
    assert!(page.body.contains("name=\"code\""));
    assert_eq!(
        login(&app, &ip(), "", None).await.status,
        StatusCode::UNAUTHORIZED
    );
    assert_eq!(
        login(&app, &ip(), "000000", None).await.status,
        StatusCode::UNAUTHORIZED
    );
    let code = current_code();
    let page = login(&app, &ip(), &code, None).await;
    assert_eq!(page.status, StatusCode::SEE_OTHER, "{}", page.body);
    let set_cookie = page.headers["set-cookie"].to_str().unwrap();
    assert!(
        set_cookie.starts_with("__Host-shreddish_admin=") && set_cookie.contains("Path=/;"),
        "{set_cookie}"
    );
    // Le même code ne sert pas deux fois.
    assert_eq!(
        login(&app, &ip(), &code, None).await.status,
        StatusCode::UNAUTHORIZED
    );
    let row = db
        .query_one(Statement::from_string(
            DbBackend::Postgres,
            "SELECT count(*) AS n FROM admin_audit WHERE action = 'connexion refusée' AND client LIKE '10.%'",
        ))
        .await
        .unwrap()
        .unwrap();
    assert!(row.try_get::<i64>("", "n").unwrap() >= 3);
}

#[tokio::test]
async fn cross_site_requests_are_refused() {
    let (app, _) = common::setup_admin(config(None, &[])).await;
    assert_eq!(
        login(&app, &ip(), "", Some("cross-site")).await.status,
        StatusCode::FORBIDDEN
    );
    let page = login(&app, &ip(), "", Some("same-origin")).await;
    assert_eq!(page.status, StatusCode::SEE_OTHER);
    let session = cookie(&page);
    let dashboard = send(
        &app,
        Request::get("/admin/dashboard")
            .header("cookie", &session)
            .header("x-real-ip", ip())
            .body(Body::empty())
            .unwrap(),
    )
    .await;
    let marker = "\"X-CSRF-Token\": \"";
    let start = dashboard.body.find(marker).unwrap() + marker.len();
    let csrf = dashboard.body[start..]
        .split('"')
        .next()
        .unwrap()
        .to_owned();
    // Bon jeton CSRF mais requête venue d'un autre site : refusée.
    let request = Request::post("/admin/partners")
        .header("cookie", &session)
        .header("x-csrf-token", &csrf)
        .header("sec-fetch-site", "cross-site")
        .header("x-real-ip", ip())
        .header("content-type", "application/x-www-form-urlencoded")
        .body(Body::from("id=&name=X&offers=Y&rate=1"))
        .unwrap();
    assert_eq!(send(&app, request).await.status, StatusCode::FORBIDDEN);
}

#[tokio::test]
async fn idle_sessions_expire() {
    let (app, db) = common::setup_admin(config(None, &[])).await;
    let session = cookie(&login(&app, &ip(), "", None).await);
    let get = |session: String| {
        let app = app.clone();
        async move {
            send(
                &app,
                Request::get("/admin/dashboard")
                    .header("cookie", session)
                    .header("x-real-ip", ip())
                    .body(Body::empty())
                    .unwrap(),
            )
            .await
        }
    };
    assert_eq!(get(session.clone()).await.status, StatusCode::OK);
    db.execute(Statement::from_string(
        DbBackend::Postgres,
        "UPDATE admin_sessions SET last_seen_at = now() - interval '31 minutes' WHERE created_at > now() - interval '1 minute'",
    ))
    .await
    .unwrap();
    assert_eq!(get(session).await.status, StatusCode::SEE_OTHER);
}

#[tokio::test]
async fn only_allowed_networks_reach_the_back_office() {
    let (app, _) = common::setup_admin(config(None, &["192.168.1.0/24"])).await;
    let from = |client: &str| {
        Request::get("/admin/login")
            .header("x-real-ip", client)
            .body(Body::empty())
            .unwrap()
    };
    assert_eq!(
        send(&app, from("203.0.113.9")).await.status,
        StatusCode::NOT_FOUND
    );
    assert_eq!(
        send(&app, from("192.168.1.20")).await.status,
        StatusCode::OK
    );
}

#[tokio::test]
async fn api_and_back_office_are_rate_limited() {
    let mut limits = common::relaxed_limits();
    limits.installs = Rate::per_hour(2);
    limits.admin = Rate::per_minute(3);
    let (app, _) = common::setup_limits(limits, Some(config(None, &[]))).await;
    let client = ip();
    let register = || {
        Request::post("/v1/installs")
            .header("x-real-ip", &client)
            .body(Body::empty())
            .unwrap()
    };
    assert_eq!(send(&app, register()).await.status, StatusCode::CREATED);
    assert_eq!(send(&app, register()).await.status, StatusCode::CREATED);
    let page = send(&app, register()).await;
    assert_eq!(page.status, StatusCode::TOO_MANY_REQUESTS);
    assert!(page.headers.contains_key("retry-after"));
    assert!(page.body.contains("rate_limited"));
    // Autre adresse : pas concernée.
    let other = Request::post("/v1/installs")
        .header("x-real-ip", ip())
        .body(Body::empty())
        .unwrap();
    assert_eq!(send(&app, other).await.status, StatusCode::CREATED);

    let admin = || {
        Request::get("/admin/login")
            .header("x-real-ip", &client)
            .body(Body::empty())
            .unwrap()
    };
    for _ in 0..3 {
        assert_eq!(send(&app, admin()).await.status, StatusCode::OK);
    }
    assert_eq!(
        send(&app, admin()).await.status,
        StatusCode::TOO_MANY_REQUESTS
    );
}

/// Jetons inventés, un par requête : arrêtés par la limite de l'adresse.
#[tokio::test]
async fn invented_tokens_do_not_escape_the_address_limit() {
    let mut limits = common::relaxed_limits();
    limits.app_address = Rate::per_minute(3);
    let (app, _) = common::setup_limits(limits, None).await;
    let client = ip();
    let quota = |n: usize| {
        Request::get("/v1/quota")
            .header("x-real-ip", &client)
            .header("authorization", format!("Bearer jeton-invente-{n}"))
            .body(Body::empty())
            .unwrap()
    };
    for n in 0..3 {
        assert_eq!(send(&app, quota(n)).await.status, StatusCode::UNAUTHORIZED);
    }
    assert_eq!(
        send(&app, quota(3)).await.status,
        StatusCode::TOO_MANY_REQUESTS
    );
}

#[tokio::test]
async fn global_login_limit_stops_distributed_attempts() {
    let mut limits = common::relaxed_limits();
    limits.login_global = Rate::per_minute(4);
    let (app, _) = common::setup_limits(limits, Some(config(Some(SECRET), &[]))).await;
    for _ in 0..4 {
        assert_eq!(
            login(&app, &ip(), "000000", None).await.status,
            StatusCode::UNAUTHORIZED
        );
    }
    // Nouvelle adresse, mais plafond global atteint.
    assert_eq!(
        login(&app, &ip(), "000000", None).await.status,
        StatusCode::TOO_MANY_REQUESTS
    );
}

#[tokio::test]
async fn oversized_admin_requests_are_refused() {
    let (app, _) = common::setup_admin(config(None, &[])).await;
    let body = format!("password={}", "a".repeat(20 * 1024));
    let request = Request::post("/admin/login")
        .header("x-real-ip", ip())
        .header("content-type", "application/x-www-form-urlencoded")
        .body(Body::from(body))
        .unwrap();
    assert_eq!(
        send(&app, request).await.status,
        StatusCode::PAYLOAD_TOO_LARGE
    );
}

/// Hors proxy de confiance, un `X-Real-IP` forgé ne contourne pas les limites.
#[tokio::test]
async fn forged_client_address_is_ignored_without_trusted_proxy() {
    let mut limits = common::relaxed_limits();
    limits.installs = Rate::per_hour(1);
    let (app, _) = common::setup_untrusted(limits).await;
    let from = |client: &str| {
        Request::post("/v1/installs")
            .header("x-real-ip", client)
            .body(Body::empty())
            .unwrap()
    };
    assert_eq!(
        send(&app, from("198.51.100.1")).await.status,
        StatusCode::CREATED
    );
    assert_eq!(
        send(&app, from("198.51.100.2")).await.status,
        StatusCode::TOO_MANY_REQUESTS
    );
}

/// Afflux de connexions bloquées : journal borné, une ligne par adresse, 20 au plus.
#[tokio::test]
async fn blocked_logins_cannot_flood_the_journal() {
    let mut limits = common::relaxed_limits();
    limits.login_global = Rate::per_minute(1);
    let (app, db) = common::setup_limits(limits, Some(config(Some(SECRET), &[]))).await;
    let tag = Uuid::new_v4().as_u128() as u8;
    // Base de test gardée entre deux exécutions : même adresse tirée deux fois, lignes d'avant retirées.
    db.execute_unprepared(&format!("DELETE FROM admin_audit WHERE client LIKE '172.31.{tag}.%'"))
        .await
        .unwrap();
    for i in 0..40u8 {
        let client = format!("172.31.{tag}.{i}");
        let _ = login(&app, &client, "000000", None).await;
        let _ = login(&app, &client, "000000", None).await;
    }
    let row = db
        .query_one(Statement::from_sql_and_values(
            DbBackend::Postgres,
            "SELECT count(*) AS n FROM admin_audit WHERE action LIKE 'connexion bloquée%' AND client LIKE $1",
            [format!("172.31.{tag}.%").into()],
        ))
        .await
        .unwrap()
        .unwrap();
    let blocked = row.try_get::<i64>("", "n").unwrap();
    assert!((1..=20).contains(&blocked), "{blocked}");
}

/// Plafond global de connexion : les réseaux autorisés n'y sont pas soumis.
#[tokio::test]
async fn allowed_networks_escape_the_global_login_cap() {
    let mut limits = common::relaxed_limits();
    limits.login_global = Rate::per_minute(1);
    let (app, _) =
        common::setup_limits(limits, Some(config(Some(SECRET), &["192.168.7.0/24"]))).await;
    // Autre réseau : refusé dès l'accès (404). Réseau autorisé : jamais bloqué par le plafond global.
    for i in 1..4u8 {
        let status = login(&app, &format!("192.168.7.{i}"), "000000", None)
            .await
            .status;
        assert_eq!(status, StatusCode::UNAUTHORIZED);
    }
}

async fn new_install(app: &Router, client: &str) -> String {
    let page = send(
        app,
        Request::post("/v1/installs")
            .header("x-real-ip", client)
            .body(Body::empty())
            .unwrap(),
    )
    .await;
    assert_eq!(page.status, StatusCode::CREATED);
    let json: serde_json::Value = serde_json::from_str(&page.body).unwrap();
    json["token"].as_str().unwrap().to_owned()
}

/// Clients derrière une même adresse (NAT d'opérateur) : un client excessif n'en gêne aucun autre.
#[tokio::test]
async fn shared_address_never_penalises_other_clients() {
    let mut limits = common::relaxed_limits();
    limits.app = Rate::per_minute(3);
    limits.api = Rate::per_minute(1);
    let (app, _) = common::setup_limits(limits, None).await;
    let shared = ip();
    let (noisy, quiet) = (
        new_install(&app, &shared).await,
        new_install(&app, &shared).await,
    );
    let quota = |token: &str| {
        Request::get("/v1/quota")
            .header("x-real-ip", &shared)
            .header("authorization", format!("Bearer {token}"))
            .body(Body::empty())
            .unwrap()
    };
    for _ in 0..3 {
        assert_eq!(send(&app, quota(&noisy)).await.status, StatusCode::OK);
    }
    assert_eq!(
        send(&app, quota(&noisy)).await.status,
        StatusCode::TOO_MANY_REQUESTS
    );
    // Même adresse, limite anonyme (1/min) dépassée par un tiers : client authentifié intact.
    let anonymous = || {
        Request::get("/v1/quota")
            .header("x-real-ip", &shared)
            .body(Body::empty())
            .unwrap()
    };
    send(&app, anonymous()).await;
    assert_eq!(
        send(&app, anonymous()).await.status,
        StatusCode::TOO_MANY_REQUESTS
    );
    for _ in 0..3 {
        assert_eq!(send(&app, quota(&quiet)).await.status, StatusCode::OK);
    }
}

/// Proxy sans `X-Real-IP` : pas de seau commun 127.0.0.1 qui bloquerait tous les clients.
#[tokio::test]
async fn missing_client_address_behind_proxy_fails_open() {
    let mut limits = common::relaxed_limits();
    limits.installs = Rate::per_hour(1);
    let (app, _) = common::setup_limits(limits, None).await;
    for _ in 0..3 {
        let page = send(
            &app,
            Request::post("/v1/installs").body(Body::empty()).unwrap(),
        )
        .await;
        assert_eq!(page.status, StatusCode::CREATED);
    }
}
