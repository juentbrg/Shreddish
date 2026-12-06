//! Site public (spec 029) : pages servies, référencement, en-têtes, mentions incomplètes signalées.

mod common;

use axum::body::Body;
use axum::http::{Request, StatusCode};
use http_body_util::BodyExt;
use tower::ServiceExt;

async fn get(app: &axum::Router, path: &str) -> (StatusCode, axum::http::HeaderMap, String) {
    let response = app
        .clone()
        .oneshot(Request::get(path).body(Body::empty()).unwrap())
        .await
        .unwrap();
    let (status, headers) = (response.status(), response.headers().clone());
    let body = response.into_body().collect().await.unwrap().to_bytes();
    (status, headers, String::from_utf8_lossy(&body).into_owned())
}

#[tokio::test]
async fn pages_are_indexable_and_locked_down() {
    let (app, _) = common::setup().await;
    for path in [
        "/",
        "/aide",
        "/confidentialite",
        "/conditions",
        "/mentions-legales",
    ] {
        let (status, headers, body) = get(&app, path).await;
        assert_eq!(status, StatusCode::OK, "{path}");
        assert!(
            body.contains(&format!(
                r#"<link rel="canonical" href="https://shreddish.test{path}">"#
            )),
            "{path}"
        );
        assert!(body.contains(r#"<meta name="description""#));
        assert!(!body.contains("noindex"));
        let csp = headers["content-security-policy"].to_str().unwrap();
        // Un seul script, local (FR-2907) : ni script en ligne ni extérieur.
        assert!(csp.contains("default-src 'none'") && csp.contains("script-src 'self';"));
        assert!(!csp.contains("unsafe") && !csp.contains("connect-src"));
        assert!(body.contains(r#"<script src="/static/smooth.js?v="#));
        for script in body.split("<script").skip(1) {
            assert!(
                script.starts_with(r#" type="application/ld+json">"#)
                    || script.starts_with(r#" src="/static/smooth.js?v="#),
                "{path}: script inattendu"
            );
        }
        assert_eq!(headers["x-frame-options"], "DENY");
        assert!(headers.get("set-cookie").is_none());
    }
}

#[tokio::test]
async fn sitemap_robots_and_assets() {
    let (app, _) = common::setup().await;
    let (_, _, sitemap) = get(&app, "/sitemap.xml").await;
    assert!(sitemap.contains("<loc>https://shreddish.test/confidentialite</loc>"));
    let (_, _, robots) = get(&app, "/robots.txt").await;
    assert!(
        robots.contains("Disallow: /admin")
            && robots.contains("Sitemap: https://shreddish.test/sitemap.xml")
    );
    let (status, headers, _) = get(&app, "/static/site.css").await;
    assert_eq!(status, StatusCode::OK);
    assert!(
        headers["cache-control"]
            .to_str()
            .unwrap()
            .contains("max-age=604800")
    );
    let (status, headers, script) = get(&app, "/static/smooth.js").await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(headers["content-type"], "text/javascript; charset=utf-8");
    assert!(!script.contains("fetch(") && !script.contains("Storage") && !script.contains("cookie"));
    assert_eq!(
        get(&app, "/static/../Cargo.toml").await.0,
        StatusCode::NOT_FOUND
    );
    assert_eq!(get(&app, "/favicon.ico").await.0, StatusCode::OK);
}

/// Mentions absentes de la configuration : signalées sur la page, jamais inventées.
#[tokio::test]
async fn missing_legal_details_are_flagged() {
    let (app, _) = common::setup().await;
    let (_, _, body) = get(&app, "/mentions-legales").await;
    assert!(body.contains("identité de l'éditeur à compléter"));
    assert!(body.contains("hébergeur à compléter"));
    let (_, _, home) = get(&app, "/").await;
    assert!(home.contains("Bientôt sur l'App Store") && home.contains("Bientôt sur Google Play"));
    // Écrans de l'app recréés en HTML (FR-2906) : aucun style en ligne, interdit par la CSP.
    assert!(home.contains("phone-hero") && home.contains("Écran de l'app, exemple illustratif."));
    assert!(!home.contains("style=") && !home.contains("<style"));
}
