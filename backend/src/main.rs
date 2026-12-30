use std::sync::Arc;

use sea_orm::{ConnectOptions, Database};
use shreddish_api::admin::Admin;
use shreddish_api::attest::AppAttest;
use shreddish_api::config::{Config, PlayVerifierKind, VerifierKind};
use shreddish_api::entitlement::{AppStoreVerifier, DevVerifier, NoVerifier, Verifier};
use shreddish_api::google_play::{
    DevPlayVerifier, GooglePlayVerifier, NoPlayVerifier, PlayVerifier, ServiceAccount,
};
use shreddish_api::{AiClient, AppState, router};
use tracing_subscriber::EnvFilter;

#[tokio::main]
async fn main() -> Result<(), Box<dyn std::error::Error>> {
    // `shreddish-api hash-password` : empreinte argon2 du mot de passe admin lu sur l'entrée standard.
    if std::env::args().nth(1).as_deref() == Some("hash-password") {
        use argon2::password_hash::{PasswordHasher, SaltString, rand_core::OsRng};
        let mut password = String::new();
        std::io::stdin().read_line(&mut password)?;
        let password = password.trim_end_matches(['\r', '\n']);
        if password.len() < 12 {
            return Err("mot de passe trop court (12 caractères au moins)".into());
        }
        let salt = SaltString::generate(&mut OsRng);
        let hash = argon2::Argon2::default()
            .hash_password(password.as_bytes(), &salt)
            .map_err(|e| e.to_string())?
            .to_string();
        println!("{hash}");
        return Ok(());
    }
    // `shreddish-api totp-secret` : secret de double authentification (base32) et lien pour l'appli.
    if std::env::args().nth(1).as_deref() == Some("totp-secret") {
        let secret = shreddish_api::totp::encode_base32(&rand::random::<[u8; 20]>());
        println!("ADMIN_TOTP_SECRET={secret}");
        println!(
            "otpauth://totp/Shreddish:admin?secret={secret}&issuer=Shreddish&digits=6&period=30"
        );
        return Ok(());
    }
    // `shreddish-api healthcheck` : sonde du conteneur (image sans curl), `GET /health` sur `BIND_ADDR`.
    if std::env::args().nth(1).as_deref() == Some("healthcheck") {
        let bind = std::env::var("BIND_ADDR").unwrap_or_else(|_| "127.0.0.1:8080".into());
        let port = bind.rsplit(':').next().unwrap_or("8080");
        let status = reqwest::Client::new()
            .get(format!("http://127.0.0.1:{port}/health"))
            .timeout(std::time::Duration::from_secs(3))
            .send()
            .await?
            .status();
        return if status.is_success() {
            Ok(())
        } else {
            Err(format!("/health : {status}").into())
        };
    }
    dotenvy::dotenv().ok();
    tracing_subscriber::fmt()
        .with_env_filter(EnvFilter::from_default_env())
        .init();
    let config = Config::from_env()?;
    // Base saturée : refus rapide (5 s) plutôt qu'une file d'attente qui tient les clients.
    let mut options = ConnectOptions::new(&config.database_url);
    options
        .max_connections(config.db_max_connections)
        .min_connections(2)
        .acquire_timeout(std::time::Duration::from_secs(5))
        .idle_timeout(std::time::Duration::from_secs(600));
    let db = Database::connect(options).await?;
    shreddish_api::migration::migrate(&db).await?;
    // `shreddish-api purge` : purge des données échues, une fois (la purge tourne aussi chaque jour dans le serveur).
    if std::env::args().nth(1).as_deref() == Some("purge") {
        let purged = shreddish_api::retention::purge(&db).await?;
        println!("{purged:?}");
        return Ok(());
    }
    let verifier: Arc<dyn Verifier> = match &config.verifier {
        VerifierKind::Dev => Arc::new(DevVerifier),
        VerifierKind::None => Arc::new(NoVerifier),
        VerifierKind::AppStore(appstore) => {
            let roots = appstore
                .root_certs
                .iter()
                .map(|path| {
                    let der = std::fs::read(path)
                        .map_err(|e| format!("certificat racine {path} : {e}"))?;
                    // DER : séquence ASN.1 (0x30). Un PEM ou une page d'erreur ferait refuser tous les achats.
                    if der.first() != Some(&0x30) {
                        return Err(format!(
                            "certificat racine {path} : format DER attendu (.cer d'Apple)"
                        ));
                    }
                    Ok(der)
                })
                .collect::<Result<Vec<_>, _>>()?;
            if roots.is_empty() {
                return Err("APPSTORE_ROOT_CERTS vide".into());
            }
            Arc::new(AppStoreVerifier::new(
                roots,
                appstore.production,
                appstore.bundle_id.clone(),
                appstore.app_apple_id,
            )?)
        }
    };
    let play: Arc<dyn PlayVerifier> = match &config.play.verifier {
        PlayVerifierKind::Dev => Arc::new(DevPlayVerifier),
        PlayVerifierKind::None => Arc::new(NoPlayVerifier),
        PlayVerifierKind::Google {
            service_account_file,
        } => {
            let key = std::fs::read(service_account_file)
                .map_err(|e| format!("compte de service Google {service_account_file} : {e}"))?;
            let account: ServiceAccount = serde_json::from_slice(&key)
                .map_err(|e| format!("compte de service Google : {e}"))?;
            Arc::new(GooglePlayVerifier::new(
                config.play.package.clone().unwrap_or_default(),
                account,
                None,
            )?)
        }
    };
    shreddish_api::retention::spawn(db.clone());
    let listener = tokio::net::TcpListener::bind(config.bind_addr).await?;
    tracing::info!("écoute sur {}", config.bind_addr);
    let ai = config.openai.clone().map(AiClient::new).transpose()?;
    if ai.is_none() {
        tracing::warn!("OPENAI_API_KEY absent : service IA coupé");
    }
    let policy = &config.ai_policy;
    if policy.price_input == 0.0 || policy.price_output == 0.0 {
        tracing::warn!("OPENAI_PRICE_*_PER_MTOK à 0 : plafonds de coût IA inopérants");
    }
    if let Some(openai) = &config.openai
        && openai.model != "gpt-6-luna"
        && std::env::var("OPENAI_PRICE_OUTPUT_PER_MTOK").is_err()
    {
        tracing::warn!(model = %openai.model, "prix du modèle non configurés (OPENAI_PRICE_*_PER_MTOK) : coût estimé faux");
    }
    let state = AppState {
        db,
        limits: config.limits,
        tickets: config.tickets,
        ai,
        ai_guard: Arc::new(shreddish_api::ai_guard::AiGuard::new(config.ai_policy)),
        verifier,
        play,
        play_push_oidc: match &config.play.push_oidc {
            Some(oidc) => Some(Arc::new(shreddish_api::google_oidc::PushOidc::new(
                oidc.clone(),
                Arc::new(shreddish_api::google_oidc::GoogleCerts::new()?),
            ))),
            None => None,
        },
        play_push_token: config.play.push_token.clone(),
        play_package: config.play.package.clone(),
        admin: config
            .admin
            .clone()
            .map(|admin| Arc::new(Admin::new(admin))),
        rate_limits: shreddish_api::security::RateLimits::from_env()?,
        limiter: Arc::default(),
        trust_proxy: config.trust_proxy,
        site: Arc::new(config.site.clone()),
        attest: config
            .attest
            .as_ref()
            .map(|attest| Arc::new(AppAttest::new(&attest.app_id, attest.development))),
    };
    if std::env::var("APP_ENV").as_deref() == Ok("production") {
        if config.verifier == VerifierKind::None {
            tracing::warn!("ENTITLEMENT_VERIFIER=none : aucun achat App Store accepté");
        }
        if config.play.verifier == PlayVerifierKind::None {
            tracing::warn!("PLAY_VERIFIER=none : aucun achat Google Play accepté");
        }
    }
    let missing = state.site.missing();
    if !missing.is_empty() {
        tracing::warn!(?missing, "mentions légales du site incomplètes");
    }
    if state.play_push_oidc.is_none() && state.play_push_token.is_some() {
        tracing::warn!(
            "notifications Google Play authentifiées par le seul secret d'adresse : OIDC conseillé"
        );
    }
    if state.admin.is_none() {
        tracing::info!("ADMIN_PASSWORD_HASH absent : back-office non monté");
    }
    axum::serve(
        listener,
        router(state).into_make_service_with_connect_info::<std::net::SocketAddr>(),
    )
    .with_graceful_shutdown(shutdown_signal())
    .await?;
    tracing::info!("arrêt propre terminé");
    Ok(())
}

/// SIGTERM (`docker stop`, `docker compose up -d` d'une nouvelle image) ou Ctrl-C : plus de nouvelle connexion,
/// les requêtes en cours finissent (délai de grâce du conteneur : `stop_grace_period`).
async fn shutdown_signal() {
    let ctrl_c = async {
        tokio::signal::ctrl_c().await.ok();
    };
    #[cfg(unix)]
    let terminate = async {
        match tokio::signal::unix::signal(tokio::signal::unix::SignalKind::terminate()) {
            Ok(mut signal) => {
                signal.recv().await;
            }
            Err(error) => {
                tracing::warn!(%error, "SIGTERM non écouté");
                std::future::pending::<()>().await;
            }
        }
    };
    #[cfg(not(unix))]
    let terminate = std::future::pending::<()>();
    tokio::select! {
        () = ctrl_c => {},
        () = terminate => {},
    }
    tracing::info!("signal d'arrêt reçu : fin des requêtes en cours");
}
