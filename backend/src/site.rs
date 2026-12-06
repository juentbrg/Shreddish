//! Site public (spec 029) : accueil, confidentialité, conditions, mentions légales, aide. Rendu par le serveur
//! (référencement, aucune dépendance), sans JavaScript ni traceur ni cookie ; mêmes couleurs et polices que l'app.

use askama::Template;
use axum::Router;
use axum::extract::{Path, Request, State};
use axum::http::header::{
    CACHE_CONTROL, CONTENT_SECURITY_POLICY, CONTENT_TYPE, REFERRER_POLICY,
    STRICT_TRANSPORT_SECURITY, X_CONTENT_TYPE_OPTIONS, X_FRAME_OPTIONS,
};
use axum::http::{HeaderMap, HeaderName, HeaderValue, StatusCode};
use axum::middleware::Next;
use axum::response::{Html, IntoResponse, Response};
use axum::routing::get;

use crate::AppState;
use crate::config::SiteConfig;
use crate::error::AppError;

/// Pages indexées : chemin, priorité dans le plan du site.
const PAGES: [(&str, &str); 5] = [
    ("/", "1.0"),
    ("/aide", "0.6"),
    ("/confidentialite", "0.5"),
    ("/conditions", "0.4"),
    ("/mentions-legales", "0.3"),
];

/// Version des fichiers statiques (cache des navigateurs).
const ASSETS: &str = "6";

pub fn router(state: AppState) -> Router<AppState> {
    Router::new()
        .route("/", get(home))
        .route("/aide", get(support))
        .route("/confidentialite", get(privacy))
        .route("/conditions", get(terms))
        .route("/mentions-legales", get(legal))
        .route("/robots.txt", get(robots))
        .route("/sitemap.xml", get(sitemap))
        .route("/favicon.ico", get(favicon))
        .route("/static/{file}", get(asset))
        .layer(axum::middleware::from_fn_with_state(state, headers))
}

/// Contexte commun des pages.
pub struct Page<'a> {
    pub site: &'a SiteConfig,
    /// Chemin de la page : lien canonique, lien courant du menu.
    pub path: &'static str,
    pub title: &'static str,
    pub description: &'static str,
    pub assets: &'static str,
    pub year: i32,
}

impl<'a> Page<'a> {
    fn new(
        site: &'a SiteConfig,
        path: &'static str,
        title: &'static str,
        description: &'static str,
    ) -> Self {
        use chrono::Datelike;
        Self {
            site,
            path,
            title,
            description,
            assets: ASSETS,
            year: chrono::Utc::now().year(),
        }
    }

    pub fn canonical(&self) -> String {
        format!("{}{}", self.site.url, self.path)
    }

    pub fn current(&self, path: &str) -> &'static str {
        if self.path == path { "page" } else { "false" }
    }
}

#[derive(Template)]
#[template(path = "site/home.html")]
struct Home<'a> {
    page: Page<'a>,
}

#[derive(Template)]
#[template(path = "site/support.html")]
struct Support<'a> {
    page: Page<'a>,
}

#[derive(Template)]
#[template(path = "site/privacy.html")]
struct Privacy<'a> {
    page: Page<'a>,
}

#[derive(Template)]
#[template(path = "site/terms.html")]
struct Terms<'a> {
    page: Page<'a>,
}

#[derive(Template)]
#[template(path = "site/legal.html")]
struct Legal<'a> {
    page: Page<'a>,
}

fn render(template: &impl Template) -> Response {
    match template.render() {
        Ok(html) => Html(html).into_response(),
        Err(error) => AppError::Internal(error.to_string()).into_response(),
    }
}

async fn home(State(state): State<AppState>) -> Response {
    render(&Home {
        page: Page::new(
            &state.site,
            "/",
            "Shreddish : menus de la semaine calés sur tes macros",
            "Shreddish compose ta semaine de repas selon tes cibles de calories et de macros, avec les recettes \
             et la liste de courses au prix réel. Pour tout le foyer, sur iPhone, Apple Watch et Android.",
        ),
    })
}

async fn support(State(state): State<AppState>) -> Response {
    render(&Support {
        page: Page::new(
            &state.site,
            "/aide",
            "Aide et contact · Shreddish",
            "Questions fréquentes sur Shreddish : abonnement, essai gratuit, codes, données, Apple Watch. \
             Contact par e-mail.",
        ),
    })
}

async fn privacy(State(state): State<AppState>) -> Response {
    render(&Privacy {
        page: Page::new(
            &state.site,
            "/confidentialite",
            "Politique de confidentialité · Shreddish",
            "Données gardées sur ton iPhone, sans compte, sans publicité ni traceur : ce que Shreddish envoie, à \
             qui, pourquoi, et tes droits.",
        ),
    })
}

async fn terms(State(state): State<AppState>) -> Response {
    render(&Terms {
        page: Page::new(
            &state.site,
            "/conditions",
            "Conditions d'utilisation · Shreddish",
            "Conditions d'utilisation de Shreddish : usage, limites, estimations nutritionnelles, abonnement et \
             essai gratuit.",
        ),
    })
}

async fn legal(State(state): State<AppState>) -> Response {
    render(&Legal {
        page: Page::new(
            &state.site,
            "/mentions-legales",
            "Mentions légales · Shreddish",
            "Mentions légales du site et de l'application Shreddish : éditeur, hébergeur, contact.",
        ),
    })
}

async fn robots(State(state): State<AppState>) -> Response {
    let body = format!(
        "User-agent: *\nAllow: /\nDisallow: /admin\nDisallow: /v1/\n\nSitemap: {}/sitemap.xml\n",
        state.site.url
    );
    ([(CONTENT_TYPE, "text/plain; charset=utf-8")], body).into_response()
}

async fn sitemap(State(state): State<AppState>) -> Response {
    let mut body = String::from(
        "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<urlset xmlns=\"http://www.sitemaps.org/schemas/sitemap/0.9\">\n",
    );
    for (path, priority) in PAGES {
        body.push_str(&format!(
            "  <url><loc>{}{}</loc><priority>{priority}</priority></url>\n",
            escape(&state.site.url),
            path
        ));
    }
    body.push_str("</urlset>\n");
    ([(CONTENT_TYPE, "application/xml; charset=utf-8")], body).into_response()
}

fn escape(text: &str) -> String {
    text.replace('&', "&amp;")
        .replace('<', "&lt;")
        .replace('>', "&gt;")
}

async fn favicon() -> Response {
    asset(Path("icon-32.png".into())).await
}

/// Fichiers du site, embarqués dans le binaire.
async fn asset(Path(file): Path<String>) -> Response {
    let (content_type, body): (&str, &'static [u8]) = match file.as_str() {
        "site.css" => (
            "text/css; charset=utf-8",
            include_bytes!("../static/site.css"),
        ),
        "smooth.js" => (
            "text/javascript; charset=utf-8",
            include_bytes!("../static/smooth.js"),
        ),
        "DMSans.ttf" => ("font/ttf", include_bytes!("../static/fonts/DMSans.ttf")),
        "BricolageGrotesque.ttf" => (
            "font/ttf",
            include_bytes!("../static/fonts/BricolageGrotesque.ttf"),
        ),
        "icon-192.png" => ("image/png", include_bytes!("../static/icon-192.png")),
        "icon-32.png" => ("image/png", include_bytes!("../static/icon-32.png")),
        "og.png" => ("image/png", include_bytes!("../static/og.png")),
        _ => return AppError::NotFound.into_response(),
    };
    (
        StatusCode::OK,
        [
            (CONTENT_TYPE, content_type),
            // Noms versionnés (`?v=`) : cache long.
            (CACHE_CONTROL, "public, max-age=604800"),
        ],
        body,
    )
        .into_response()
}

/// En-têtes du site : aucune ressource extérieure, seul script `smooth.js` (local), pas d'affichage dans un cadre ; pages en cache
/// court (contenu statique, mentions modifiables par configuration).
async fn headers(request: Request, next: Next) -> Response {
    let mut response = next.run(request).await;
    let headers = response.headers_mut();
    let set = |headers: &mut HeaderMap, name: HeaderName, value: &'static str| {
        headers.insert(name, HeaderValue::from_static(value));
    };
    set(
        headers,
        CONTENT_SECURITY_POLICY,
        "default-src 'none'; script-src 'self'; style-src 'self'; img-src 'self'; font-src 'self'; form-action 'none'; \
         frame-ancestors 'none'; base-uri 'none'",
    );
    set(headers, X_FRAME_OPTIONS, "DENY");
    set(headers, X_CONTENT_TYPE_OPTIONS, "nosniff");
    set(headers, REFERRER_POLICY, "strict-origin-when-cross-origin");
    set(
        headers,
        STRICT_TRANSPORT_SECURITY,
        "max-age=63072000; includeSubDomains",
    );
    set(
        headers,
        HeaderName::from_static("permissions-policy"),
        "camera=(), microphone=(), geolocation=(), payment=(), usb=(), interest-cohort=()",
    );
    if !headers.contains_key(CACHE_CONTROL) {
        set(headers, CACHE_CONTROL, "public, max-age=300");
    }
    response
}
