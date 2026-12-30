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
    // Chaque fichier cité par l'accueil est servi : captures de l'app claires et sombres, nom, polices.
    let (_, _, home) = get(&app, "/").await;
    let files: Vec<&str> = home
        .split("\"/static/")
        .skip(1)
        .filter_map(|rest| rest.split(['"', '?']).next())
        .collect();
    assert_eq!(files.iter().filter(|f| f.starts_with("ecran-")).count(), 8);
    for file in files {
        let (status, _, _) = get(&app, &format!("/static/{file}")).await;
        assert_eq!(status, StatusCode::OK, "{file}");
    }
}

/// Mentions absentes de la configuration : signalées sur la page, jamais inventées.
#[tokio::test]
async fn missing_legal_details_are_flagged() {
    let (app, _) = common::setup().await;
    let (_, _, body) = get(&app, "/mentions-legales").await;
    assert!(body.contains("identité de l'éditeur à compléter"));
    assert!(body.contains("hébergeur à compléter"));
    // Médiateur : section absente tant qu'aucun n'est choisi, jamais « à compléter ».
    assert!(!body.contains("médiateur") && !body.contains("Médiation"));
    let (_, _, terms) = get(&app, "/conditions").await;
    assert!(!terms.contains("médiateur") && terms.contains("tribunaux compétents"));
    assert!(terms.contains("Droit de rétractation") && terms.contains("Google Play"));
    // Commentaires de relecture (askama) jamais servis.
    assert!(!terms.contains("juriste"));
    let (_, _, home) = get(&app, "/").await;
    assert!(home.contains("Bientôt sur l'App Store") && home.contains("Bientôt sur Google Play"));
    // Écrans de l'app recréés en HTML (FR-2906) : aucun style en ligne, interdit par la CSP.
    assert!(home.contains("phone-hero"));
    assert!(!home.contains("style=") && !home.contains("<style"));
}

/// Référencement de l'accueil (FR-2902, FR-2908) : essai gratuit dans le titre, graphe schema.org valide, questions
/// identiques à celles affichées, aucune note inventée, résumé `/llms.txt`, polices allégées.
#[tokio::test]
async fn home_is_structured_for_search_and_promotes_the_trial() {
    let (app, _) = common::setup().await;
    let (_, _, home) = get(&app, "/").await;
    let title = home.split("<title>").nth(1).unwrap().split("</title>").next().unwrap();
    assert!(title.contains("7 jours gratuits") && title.chars().count() <= 70, "{title}");
    let description = home
        .split(r#"<meta name="description" content=""#)
        .nth(1)
        .unwrap()
        .split('"')
        .next()
        .unwrap();
    assert!(description.contains("Essai gratuit") && description.chars().count() <= 160);
    assert!(home.contains(r#"<meta name="twitter:title""#) && home.contains(r#"hreflang="fr""#));
    assert!(home.contains(r#"id="essai""#) && home.contains(r#"href="/#essai""#));
    assert_eq!(home.matches("<h1").count(), 1);

    let raw = home
        .split(r#"<script type="application/ld+json">"#)
        .nth(1)
        .unwrap()
        .split("</script>")
        .next()
        .unwrap();
    let graph: serde_json::Value = serde_json::from_str(raw).unwrap();
    let nodes = graph["@graph"].as_array().unwrap();
    let node = |kind: &str| nodes.iter().find(|n| n["@type"] == kind).unwrap();
    for kind in ["Organization", "WebSite", "WebPage"] {
        node(kind);
    }
    let app_node = node("MobileApplication");
    // Sans fiche Google Play : Android jamais annoncé comme disponible.
    assert_eq!(app_node["operatingSystem"], "iOS");
    assert!(home.contains("La version Android suivra."));
    assert!(app_node.get("aggregateRating").is_none() && app_node.get("review").is_none());
    let offers = app_node["offers"].as_array().unwrap();
    assert_eq!(offers[0]["price"], "0");
    assert_eq!(offers[0]["eligibleDuration"]["value"], 7);
    let questions = node("FAQPage")["mainEntity"].as_array().unwrap();
    assert_eq!(questions.len(), home.matches("<summary>").count());
    let visible = home.replace("&#39;", "'").replace("&#x27;", "'");
    for question in questions {
        let name = question["name"].as_str().unwrap();
        let answer = question["acceptedAnswer"]["text"].as_str().unwrap();
        assert!(visible.contains(&format!("<summary>{name}</summary><p>{answer}</p>")), "{name}");
    }

    let (status, headers, llms) = get(&app, "/llms.txt").await;
    assert_eq!(status, StatusCode::OK);
    assert!(headers["content-type"].to_str().unwrap().starts_with("text/plain"));
    assert!(llms.starts_with("# Shreddish") && llms.contains("essai gratuit de 7 jours"));
    assert!(llms.contains("(https://shreddish.test/aide)"));
    assert!(!llms.contains("Android") && !llms.contains("Google Play"));
    let (status, headers, _) = get(&app, "/static/DMSans.woff").await;
    assert_eq!((status, &headers["content-type"]), (StatusCode::OK, &"font/woff".parse().unwrap()));
}

/// Liste partagée par lien (spec 037) : page vide non indexée, script local sans requête ni HTML injecté.
#[tokio::test]
async fn shared_list_page_never_sees_the_list() {
    let (app, _) = common::setup().await;
    let (status, headers, body) = get(&app, "/liste").await;
    assert_eq!(status, StatusCode::OK);
    assert!(body.contains(r#"content="noindex, nofollow""#) && !body.contains("index, follow, max"));
    assert!(body.contains(r#"<script src="/static/liste.js?v="#));
    let csp = headers["content-security-policy"].to_str().unwrap();
    assert!(csp.contains("default-src 'none'") && !csp.contains("connect-src") && !csp.contains("unsafe"));
    assert!(!get(&app, "/sitemap.xml").await.2.contains("/liste"));
    let (status, _, script) = get(&app, "/static/liste.js").await;
    assert_eq!(status, StatusCode::OK);
    for forbidden in ["fetch(", "innerHTML", "insertAdjacent", "document.write", "XMLHttp", "sendBeacon", "eval("] {
        assert!(!script.contains(forbidden), "{forbidden}");
    }
}

/// Adresse inconnue : page lisible dans un navigateur, JSON pour l'API.
#[tokio::test]
async fn unknown_addresses_answer_with_a_page_or_json() {
    let (app, _) = common::setup().await;
    let ask = |path: &'static str| {
        let app = app.clone();
        async move {
            let request = Request::get(path)
                .header("accept", "text/html,application/xhtml+xml")
                .body(Body::empty())
                .unwrap();
            let response = app.oneshot(request).await.unwrap();
            let (status, headers) = (response.status(), response.headers().clone());
            let body = response.into_body().collect().await.unwrap().to_bytes();
            (status, headers, String::from_utf8_lossy(&body).into_owned())
        }
    };
    let (status, headers, body) = ask("/tarif").await;
    assert_eq!(status, StatusCode::NOT_FOUND);
    assert!(headers.contains_key("content-security-policy"));
    assert!(body.contains("Cette page n'existe pas") && body.contains("noindex"));
    for path in ["/v1/inconnu", "/admin/inconnu"] {
        let (status, _, body) = ask(path).await;
        assert_eq!(status, StatusCode::NOT_FOUND);
        assert!(body.contains("not_found"), "{path}");
    }
}
