//! Site public (spec 029) : accueil, confidentialité, conditions, mentions légales, aide. Rendu par le serveur
//! (référencement, aucune dépendance), sans traceur ni cookie, scripts locaux seulement (défilement fluide, liste partagée) ; mêmes
//! couleurs et polices que l'app.

use askama::Template;
use serde_json::{Value, json};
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
const ASSETS: &str = "22";

/// Titre et description de l'accueil : mots-clés en tête, essai gratuit visible dans les résultats.
const HOME_TITLE: &str = "Menus de la semaine selon tes macros, 7 jours gratuits · Shreddish";
const HOME_DESCRIPTION: &str = "Planning de repas calé sur tes calories et tes macros, recettes et liste de courses \
    chiffrée, pour tout le foyer. Essai gratuit de 7 jours.";

/// Question sur Android : réponse selon la fiche Google Play, voir `faq`.
const ANDROID_QUESTION: &str = "Shreddish fonctionne-t-il sur Android ?";

/// Questions de l'accueil, affichées et reprises telles quelles dans les données structurées. Android annoncé disponible seulement
/// avec sa fiche Google Play.
fn faq(site: &SiteConfig) -> Vec<(&'static str, &'static str)> {
    let mut faq = FAQ.to_vec();
    if site.play_store_url.is_none()
        && let Some(entry) = faq.iter_mut().find(|(question, _)| *question == ANDROID_QUESTION)
    {
        entry.1 = "Pas encore : Shreddish arrive d'abord sur iPhone et iPad. L'Apple Watch affiche aussi tes calories et \
                   protéines restantes et les repas du jour. La version Android suivra.";
    }
    faq
}

const FAQ: [(&str, &str); 8] = [
    (
        "Comment fonctionne l'essai gratuit de 7 jours ?",
        "Installe Shreddish et choisis ta formule : les 7 premiers jours sont gratuits, avec un accès complet. \
         L'abonnement démarre ensuite, sauf si tu résilies au moins 24 heures avant la fin de l'essai. Un essai par \
         compte App Store ou Google Play.",
    ),
    (
        "Combien coûte Shreddish ?",
        "7,99 € par mois ou 49,99 € par an, après un essai gratuit de 7 jours. Un abonnement couvre tout le foyer.",
    ),
    (
        "Shreddish convient-il pour une sèche ou une prise de masse ?",
        "Oui. Tu choisis sèche, maintien ou prise de masse : Shreddish calcule tes calories et tes macros, puis \
         compose des menus qui les respectent jour après jour.",
    ),
    (
        "Comment sont calculées mes calories et mes macros ?",
        "À partir de ton âge, ta taille, ton poids, ton activité et ton objectif, avec la formule de Mifflin-St \
         Jeor. Tes pesées affinent ensuite ta dépense réelle quand le corps ne suit pas la théorie.",
    ),
    (
        ANDROID_QUESTION,
        "Oui, sur iPhone et sur Android, avec les mêmes formules. Avec l'iPhone, l'Apple Watch affiche aussi tes \
         calories et protéines restantes et les repas du jour.",
    ),
    (
        "Shreddish remplace-t-il un nutritionniste ?",
        "Non. Shreddish calcule des cibles avec des formules reconnues et compose des menus qui les respectent. Ce \
         sont des estimations, pas un avis médical. Demande l'avis de ton médecin si tu es enceinte, allaitante \
         ou si ta santé dépend de ton alimentation.",
    ),
    (
        "Faut-il créer un compte ?",
        "Non. Aucun compte, aucune adresse e-mail : tes données restent sur ton téléphone.",
    ),
    (
        "Comment résilier ?",
        "Dans les réglages de ton identifiant Apple ou dans Google Play, à tout moment. Pendant l'essai, résilie au \
         moins 24 heures avant la fin pour ne rien payer.",
    ),
];

pub fn router(state: AppState) -> Router<AppState> {
    Router::new()
        .route("/", get(home))
        .route("/aide", get(support))
        .route("/confidentialite", get(privacy))
        .route("/conditions", get(terms))
        .route("/mentions-legales", get(legal))
        .route("/liste", get(shared_list))
        .route("/robots.txt", get(robots))
        .route("/sitemap.xml", get(sitemap))
        .route("/llms.txt", get(llms))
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

    /// Identifiant App Store (`…/id1234567890`) : bannière d'installation de Safari.
    pub fn app_store_id(&self) -> Option<&str> {
        let url = self.site.app_store_url.as_deref()?;
        let id = url.rsplit("/id").next()?.split(['?', '/']).next()?;
        (url.contains("/id") && !id.is_empty() && id.bytes().all(|b| b.is_ascii_digit())).then_some(id)
    }
}

#[derive(Template)]
#[template(path = "site/home.html")]
struct Home<'a> {
    page: Page<'a>,
    faq: Vec<(&'static str, &'static str)>,
    /// Données structurées (schema.org) en JSON, `</` échappé pour rester dans la balise script.
    json_ld: String,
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

/// Liste de courses partagée par lien (spec 037) : page vide, remplie par `liste.js` depuis la fin du lien.
#[derive(Template)]
#[template(path = "site/list.html")]
struct SharedList<'a> {
    page: Page<'a>,
}

/// Adresse inconnue : page lisible pour un visiteur, JSON pour l'API et le back-office.
#[derive(Template)]
#[template(path = "site/not_found.html")]
struct Missing<'a> {
    page: Page<'a>,
}

pub async fn not_found(State(state): State<AppState>, request: Request) -> Response {
    let path = request.uri().path();
    let wants_page = request
        .headers()
        .get(axum::http::header::ACCEPT)
        .and_then(|value| value.to_str().ok())
        .is_some_and(|value| value.contains("text/html"));
    if !wants_page || path.starts_with("/v1") || path.starts_with("/admin") {
        return AppError::NotFound.into_response();
    }
    let mut response = render(&Missing {
        page: Page::new(
            &state.site,
            "/",
            "Page introuvable · Shreddish",
            "Cette adresse n'existe pas ou n'existe plus.",
        ),
    });
    *response.status_mut() = StatusCode::NOT_FOUND;
    protect(response.headers_mut());
    response
}

fn render(template: &impl Template) -> Response {
    match template.render() {
        Ok(html) => Html(html).into_response(),
        Err(error) => AppError::Internal(error.to_string()).into_response(),
    }
}

async fn home(State(state): State<AppState>) -> Response {
    render(&Home {
        page: Page::new(&state.site, "/", HOME_TITLE, HOME_DESCRIPTION),
        faq: faq(&state.site),
        json_ld: home_json_ld(&state.site),
    })
}

/// Graphe schema.org de l'accueil : éditeur, site, page, application (offres, essai compris), questions.
/// Aucune note ni avis : rien d'inventé (spec 029).
fn home_json_ld(site: &SiteConfig) -> String {
    let url = &site.url;
    let image = format!("{url}/static/og.png");
    let android = site.play_store_url.is_some();
    let stores: Vec<&str> = [site.app_store_url.as_deref(), site.play_store_url.as_deref()]
        .into_iter()
        .flatten()
        .collect();
    // Disponible seulement avec une fiche de store configurée ; sinon « Bientôt » sur la page, rien de plus ici.
    let availability = (!stores.is_empty()).then_some("https://schema.org/InStock");
    let plan = |name: &str, price: &str, period: &str, description: &str| {
        let mut offer = json!({
            "@type": "Offer", "name": name, "category": "subscription", "description": description,
            "price": price, "priceCurrency": "EUR", "url": format!("{url}/#tarifs"),
            "priceSpecification": {
                "@type": "UnitPriceSpecification", "price": price, "priceCurrency": "EUR",
                "billingDuration": period
            }
        });
        if let Some(availability) = availability {
            offer["availability"] = json!(availability);
        }
        offer
    };
    let mut organization = json!({
        "@type": "Organization", "@id": format!("{url}/#editeur"), "name": "Shreddish", "url": format!("{url}/"),
        "logo": {"@type": "ImageObject", "url": format!("{url}/static/icon-192.png"), "width": 192, "height": 192}
    });
    if let Some(email) = &site.contact_email {
        organization["email"] = json!(email);
    }
    let mut app = json!({
        "@type": "MobileApplication", "@id": format!("{url}/#app"), "name": "Shreddish", "url": format!("{url}/"),
        "description": HOME_DESCRIPTION,
        "operatingSystem": if android { "iOS, Android" } else { "iOS" },
        "availableOnDevice": if android { "iPhone, iPad, Apple Watch, Android" } else { "iPhone, iPad, Apple Watch" },
        "applicationCategory": "HealthApplication", "applicationSubCategory": "Planification de repas",
        "inLanguage": ["fr", "en", "es", "de", "it"], "image": image, "screenshot": image,
        "publisher": {"@id": format!("{url}/#editeur")},
        "featureList": [
            "Calcul des calories et des macros (Mifflin-St Jeor), calibré sur les pesées",
            "Menus de la semaine générés selon les cibles : sèche, maintien ou prise de masse",
            "Recettes pas à pas et batch cooking",
            "Liste de courses chiffrée en paquets entiers, budget suivi",
            "Portions pour tout le foyer avec un seul abonnement",
            "Apple Watch et Apple Santé"
        ],
        "offers": [
            json!({
                "@type": "Offer", "name": "Essai gratuit de 7 jours", "category": "free trial", "price": "0",
                "priceCurrency": "EUR", "url": format!("{url}/#essai"),
                "description": "7 jours d'accès complet, puis abonnement mensuel ou annuel sauf résiliation.",
                "eligibleDuration": {"@type": "QuantitativeValue", "value": 7, "unitCode": "DAY"}
            }),
            plan("Mensuel", "7.99", "P1M", "Toutes les fonctionnalités, tout le foyer, sans engagement."),
            plan("Annuel", "49.99", "P1Y", "Toutes les fonctionnalités, tout le foyer, un paiement par an."),
        ]
    });
    if !stores.is_empty() {
        app["sameAs"] = json!(stores);
        app["installUrl"] = json!(stores[0]);
    }
    let questions: Vec<Value> = faq(site)
        .iter()
        .map(|(question, answer)| {
            json!({"@type": "Question", "name": question,
                   "acceptedAnswer": {"@type": "Answer", "text": answer}})
        })
        .collect();
    let graph = json!({
        "@context": "https://schema.org",
        "@graph": [
            organization,
            {"@type": "WebSite", "@id": format!("{url}/#site"), "url": format!("{url}/"), "name": "Shreddish",
             "inLanguage": "fr-FR", "publisher": {"@id": format!("{url}/#editeur")}},
            {"@type": "WebPage", "@id": format!("{url}/#page"), "url": format!("{url}/"), "name": HOME_TITLE,
             "description": HOME_DESCRIPTION, "inLanguage": "fr-FR", "isPartOf": {"@id": format!("{url}/#site")},
             "about": {"@id": format!("{url}/#app")},
             "primaryImageOfPage": {"@type": "ImageObject", "url": image, "width": 1200, "height": 630}},
            app,
            {"@type": "FAQPage", "@id": format!("{url}/#questions"), "isPartOf": {"@id": format!("{url}/#page")},
             "inLanguage": "fr-FR", "mainEntity": questions}
        ]
    });
    graph.to_string().replace("</", "<\\/")
}

/// Résumé en texte pour les moteurs et assistants IA (`/llms.txt`) : faits de l'accueil, liens des pages.
async fn llms(State(state): State<AppState>) -> Response {
    let url = &state.site.url;
    let (devices, stores) = if state.site.play_store_url.is_some() {
        ("iPhone, iPad, Apple Watch et Android", "l'App Store ou Google Play")
    } else {
        ("iPhone, iPad et Apple Watch", "l'App Store")
    };
    let body = format!(
        "# Shreddish\n\n> {HOME_DESCRIPTION}\n\n\
         - Application {devices}, en français, anglais, espagnol, allemand et italien.\n\
         - Calcule calories et macros (Mifflin-St Jeor, calibré sur les pesées), compose les menus de la semaine \
         selon l'objectif (sèche, maintien, prise de masse), rédige les recettes, chiffre la liste de courses en \
         paquets entiers.\n\
         - Tarifs : essai gratuit de 7 jours, puis 7,99 € par mois ou 49,99 € par an, pour tout le foyer, \
         résiliable à tout moment via {stores}.\n\
         - Aucun compte, aucune publicité, aucun traceur ; données gardées sur le téléphone.\n\
         - Estimations nutritionnelles, pas un avis médical.\n\n\
         ## Pages\n\n\
         - [Accueil]({url}/) : fonctionnalités, essai gratuit, tarifs, questions\n\
         - [Aide et contact]({url}/aide)\n\
         - [Confidentialité]({url}/confidentialite)\n\
         - [Conditions d'utilisation]({url}/conditions)\n\
         - [Mentions légales]({url}/mentions-legales)\n"
    );
    ([(CONTENT_TYPE, "text/plain; charset=utf-8")], body).into_response()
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
            "Données gardées sur ton téléphone, sans compte, sans publicité ni traceur : ce que Shreddish envoie, à \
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

async fn shared_list(State(state): State<AppState>) -> Response {
    render(&SharedList {
        page: Page::new(
            &state.site,
            "/liste",
            "Liste de courses · Shreddish",
            "Une liste de courses partagée depuis Shreddish, à cocher.",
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
        "liste.js" => (
            "text/javascript; charset=utf-8",
            include_bytes!("../static/liste.js"),
        ),
        // Polices réduites au latin, axes inutiles figés (`static/fonts/README.md`).
        "DMSans.woff" => ("font/woff", include_bytes!("../static/fonts/DMSans.woff")),
        "BricolageGrotesque.woff" => (
            "font/woff",
            include_bytes!("../static/fonts/BricolageGrotesque.woff"),
        ),
        "icon-192.png" => ("image/png", include_bytes!("../static/icon-192.png")),
        "icon-32.png" => ("image/png", include_bytes!("../static/icon-32.png")),
        // Nom dessiné, clair et sombre (`tools/identity`).
        "nom.svg" => ("image/svg+xml", include_bytes!("../static/nom.svg")),
        "nom-nuit.svg" => ("image/svg+xml", include_bytes!("../static/nom-nuit.svg")),
        "og.png" => ("image/png", include_bytes!("../static/og.png")),
        // Écrans de l'app, captures réelles claires et sombres (`tools/identity/README.md`).
        "ecran-repas.webp" => ("image/webp", include_bytes!("../static/ecran-repas.webp")),
        "ecran-repas-nuit.webp" => (
            "image/webp",
            include_bytes!("../static/ecran-repas-nuit.webp"),
        ),
        "ecran-cible.webp" => ("image/webp", include_bytes!("../static/ecran-cible.webp")),
        "ecran-cible-nuit.webp" => (
            "image/webp",
            include_bytes!("../static/ecran-cible-nuit.webp"),
        ),
        "ecran-menu.webp" => ("image/webp", include_bytes!("../static/ecran-menu.webp")),
        "ecran-menu-nuit.webp" => (
            "image/webp",
            include_bytes!("../static/ecran-menu-nuit.webp"),
        ),
        "ecran-courses.webp" => ("image/webp", include_bytes!("../static/ecran-courses.webp")),
        "ecran-courses-nuit.webp" => (
            "image/webp",
            include_bytes!("../static/ecran-courses-nuit.webp"),
        ),
        "swoosh.svg" => ("image/svg+xml", include_bytes!("../static/swoosh.svg")),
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

/// En-têtes du site : aucune ressource extérieure, scripts locaux seulement, pas d'affichage dans un cadre ; pages en cache
/// court (contenu statique, mentions modifiables par configuration).
async fn headers(request: Request, next: Next) -> Response {
    let mut response = next.run(request).await;
    protect(response.headers_mut());
    response
}

fn protect(headers: &mut HeaderMap) {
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
}

#[cfg(test)]
mod tests {
    use super::*;

    fn site(app_store: Option<&str>) -> SiteConfig {
        SiteConfig {
            url: "https://shreddish.test".into(),
            app_store_url: app_store.map(Into::into),
            ..Default::default()
        }
    }

    #[test]
    fn app_store_id_comes_from_the_store_url_only() {
        let id = |url| Page::new(&site(url), "/", "", "").app_store_id().map(str::to_owned);
        let ok = Some("https://apps.apple.com/fr/app/shreddish/id123456789?l=fr");
        assert_eq!(id(ok).as_deref(), Some("123456789"));
        assert_eq!(id(Some("https://apps.apple.com/fr/app/shreddish")), None);
        assert_eq!(id(Some("https://apps.apple.com/fr/app/id12a")), None);
        assert_eq!(id(None), None);
    }

    /// Offres « en stock » et liens de store seulement quand une fiche existe (page : « Bientôt » sinon).
    #[test]
    fn offers_are_available_only_with_a_store() {
        let app = |config: &SiteConfig| {
            let graph: Value = serde_json::from_str(&home_json_ld(config)).unwrap();
            graph["@graph"]
                .as_array()
                .unwrap()
                .iter()
                .find(|node| node["@type"] == "MobileApplication")
                .unwrap()
                .clone()
        };
        let soon = app(&site(None));
        assert!(soon["offers"][1].get("availability").is_none() && soon.get("sameAs").is_none());
        let store = "https://apps.apple.com/fr/app/shreddish/id123456789";
        let live = app(&site(Some(store)));
        assert_eq!(live["offers"][1]["availability"], "https://schema.org/InStock");
        assert_eq!(live["sameAs"][0], store);
        assert_eq!(live["installUrl"], store);
    }

    /// Médiateur de la consommation tiré de la configuration (`SITE_MEDIATOR_*`), dans les mentions et les conditions.
    #[test]
    fn mediator_comes_from_the_configuration() {
        let config = SiteConfig {
            mediator_name: Some("Médiateur Test".into()),
            mediator_url: Some("https://mediateur.test".into()),
            ..site(None)
        };
        let legal = Legal {
            page: Page::new(&config, "/mentions-legales", "", ""),
        }
        .render()
        .unwrap();
        let terms = Terms {
            page: Page::new(&config, "/conditions", "", ""),
        }
        .render()
        .unwrap();
        for html in [legal, terms] {
            assert!(html.contains(r#"Médiateur Test (<a href="https://mediateur.test" rel="noopener">"#));
            assert!(!html.contains("médiateur de la consommation à compléter"));
        }
    }
}
