//! Garde-fous de l'IA contre une app modifiée (spec 032 S-14) : coût estimé à partir des tokens réellement
//! consommés (plafond par abonnement ou installation, coupe-circuit du serveur), installations signalées après des
//! refus répétés. Jamais le contenu des requêtes dans les traces ni en base : des compteurs seulement.

use std::collections::HashMap;
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

use chrono::{DateTime, NaiveDate, Utc};
use sea_orm::{ConnectionTrait, DatabaseBackend, DatabaseConnection, Statement};
use serde_json::Value;
use uuid::Uuid;

use crate::config::AiPolicy;
use crate::entities::installs;
use crate::error::AppError;
use crate::quota::quota_day;

/// Tokens d'une réponse (champ `usage` de l'API Responses) ; `cached` est compris dans `input`.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct Tokens {
    pub input: i64,
    pub cached: i64,
    pub output: i64,
}

impl Tokens {
    /// `usage.input_tokens`, `usage.input_tokens_details.cached_tokens`, `usage.output_tokens` (raisonnement
    /// compris).
    pub fn from_usage(usage: &Value) -> Option<Self> {
        let input = usage.get("input_tokens")?.as_i64()?;
        let output = usage.get("output_tokens")?.as_i64()?;
        let cached = usage
            .pointer("/input_tokens_details/cached_tokens")
            .and_then(Value::as_i64)
            .unwrap_or(0);
        Some(Self {
            input: input.max(0),
            cached: cached.clamp(0, input.max(0)),
            output: output.max(0),
        })
    }

    /// Estimation sans `usage` (réponse coupée, flux abandonné par le client) : 1 token pour 3 octets, par excès.
    pub fn estimate(input_bytes: usize, output_bytes: usize) -> Self {
        Self {
            input: input_bytes.div_ceil(3) as i64,
            cached: 0,
            output: output_bytes.div_ceil(3) as i64,
        }
    }
}

/// Lecteur des événements d'un flux SSE : `usage` de l'événement final (`response.completed`, `.incomplete`,
/// `.failed`), lignes coupées entre deux morceaux recollées. Le flux lui-même passe inchangé.
#[derive(Default)]
pub struct StreamUsage {
    line: Vec<u8>,
    pub bytes: usize,
    /// Texte de la réponse déjà reçu, sans l'habillage des événements (environ 200 octets par token).
    pub text: usize,
    pub tokens: Option<Tokens>,
}

/// Ligne d'événement gardée au plus (l'événement final reprend toute la réponse).
const MAX_LINE: usize = 4 * 1024 * 1024;

impl StreamUsage {
    pub fn feed(&mut self, chunk: &[u8]) {
        self.bytes += chunk.len();
        for part in chunk.split_inclusive(|b| *b == b'\n') {
            if self.line.len() + part.len() <= MAX_LINE {
                self.line.extend_from_slice(part);
            }
            if part.ends_with(b"\n") {
                let line = std::mem::take(&mut self.line);
                self.read_line(&line);
            }
        }
    }

    fn read_line(&mut self, line: &[u8]) {
        let Some(data) = line.strip_prefix(b"data:") else {
            return;
        };
        let Ok(event) = serde_json::from_slice::<Value>(data.trim_ascii()) else {
            return;
        };
        if let Some(delta) = event.get("delta").and_then(Value::as_str) {
            self.text += delta.len();
        }
        if matches!(
            event.get("type").and_then(Value::as_str),
            Some("response.completed" | "response.incomplete" | "response.failed")
        ) && let Some(tokens) = event
            .pointer("/response/usage")
            .and_then(Tokens::from_usage)
        {
            self.tokens = Some(tokens);
        }
    }
}

/// Garde-fous : réglages et état en mémoire (refus récents par installation, alerte du jour).
pub struct AiGuard {
    pub policy: AiPolicy,
    strikes: Mutex<HashMap<Uuid, Vec<Instant>>>,
    alerted: Mutex<Option<NaiveDate>>,
    /// Appels en cours par installation.
    active: Mutex<HashMap<Uuid, usize>>,
}

/// Appels simultanés d'une installation, au plus : l'app en ouvre une quinzaine au pire (7 journées refaites et leurs repas répétés,
/// recettes 4 par 4) ; une app modifiée ne prend pas toutes les places d'OpenAI.
const MAX_ACTIVE: usize = 32;

/// Appel en cours d'une installation, décompté à sa fin quoi qu'il arrive.
pub struct ActiveCall {
    guard: Arc<AiGuard>,
    install_id: Uuid,
}

impl Drop for ActiveCall {
    fn drop(&mut self) {
        let mut active = self
            .guard
            .active
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner());
        if let Some(count) = active.get_mut(&self.install_id) {
            *count -= 1;
            if *count == 0 {
                active.remove(&self.install_id);
            }
        }
    }
}

/// Un refus compte au plus une fois par minute : une file de recettes qui se vide d'un coup ne fait qu'un refus.
const STRIKE_GAP: Duration = Duration::from_secs(60);
const STRIKE_WINDOW: Duration = Duration::from_secs(3600);

impl AiGuard {
    pub fn new(policy: AiPolicy) -> Self {
        Self {
            policy,
            strikes: Mutex::default(),
            alerted: Mutex::default(),
            active: Mutex::default(),
        }
    }

    /// Place parmi les appels simultanés de l'installation ; `None` : trop d'appels déjà ouverts.
    pub fn enter(self: &Arc<Self>, install_id: Uuid) -> Option<ActiveCall> {
        let mut active = self
            .active
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner());
        let count = active.entry(install_id).or_default();
        if *count >= MAX_ACTIVE {
            return None;
        }
        *count += 1;
        Some(ActiveCall {
            guard: self.clone(),
            install_id,
        })
    }

    /// Installation signalée : IA refusée jusqu'à la fin du signalement.
    pub fn check_flag(install: &installs::Model, now: DateTime<Utc>) -> Result<(), AppError> {
        match install.ai_flagged_until {
            Some(until) if until > now => Err(AppError::AiCapReached {
                scope: "flagged",
                resets_at: until,
            }),
            _ => Ok(()),
        }
    }

    /// Coût estimé du jour : installation, abonnement lié, serveur. Plafond atteint : refus jusqu'au jour suivant
    /// (UTC) ; coupe-circuit du serveur : 503 et une alerte par jour dans les journaux.
    pub async fn check_budget(
        &self,
        db: &DatabaseConnection,
        install_id: Uuid,
        now: DateTime<Utc>,
    ) -> Result<(), AppError> {
        let (day, resets_at) = quota_day(now);
        let rows = db
            .query_all(Statement::from_sql_and_values(
                DatabaseBackend::Postgres,
                "SELECT scope, sum(input_tokens)::bigint AS input, sum(cached_tokens)::bigint AS cached,
                        sum(output_tokens)::bigint AS output
                 FROM ai_spend
                 WHERE day = $1 AND ((scope = 'install' AND key = $2) OR (scope = 'global' AND key = '')
                    OR (scope = 'subscription' AND key IN (
                        SELECT original_transaction_id FROM install_subscriptions WHERE install_id = $3)))
                 GROUP BY scope",
                [day.into(), install_id.to_string().into(), install_id.into()],
            ))
            .await?;
        for row in rows {
            let scope: String = row.try_get("", "scope")?;
            let cost = self.policy.cost_micro_usd(
                row.try_get("", "input")?,
                row.try_get("", "cached")?,
                row.try_get("", "output")?,
            ) / 1e6;
            if scope == "global" {
                if cost >= self.policy.global_daily_cost_cap_usd {
                    self.alert(day, cost);
                    return Err(AppError::AiUnavailable);
                }
            } else if cost >= self.policy.daily_cost_cap_usd {
                tracing::warn!(scope, "plafond de coût IA du jour atteint");
                return Err(AppError::AiCapReached {
                    scope: "cost",
                    resets_at,
                });
            }
        }
        Ok(())
    }

    fn alert(&self, day: NaiveDate, cost: f64) {
        let mut alerted = self
            .alerted
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner());
        if *alerted != Some(day) {
            *alerted = Some(day);
            tracing::error!(
                cost_usd = format!("{cost:.2}"),
                cap_usd = self.policy.global_daily_cost_cap_usd,
                "ALERTE IA : plafond de coût global du jour atteint, appels IA refusés (503) jusqu'à minuit UTC"
            );
        }
    }

    /// Tokens d'un appel ajoutés au jour : installation, abonnement lié, serveur.
    pub async fn record(
        db: &DatabaseConnection,
        install_id: Uuid,
        tokens: Tokens,
        now: DateTime<Utc>,
    ) -> Result<(), AppError> {
        db.execute(Statement::from_sql_and_values(
            DatabaseBackend::Postgres,
            "INSERT INTO ai_spend (scope, key, day, calls, input_tokens, cached_tokens, output_tokens)
             SELECT s.scope, s.key, $3, 1, $4, $5, $6 FROM (
                SELECT 'install' AS scope, $1::text AS key
                UNION ALL SELECT 'global', ''
                UNION ALL SELECT 'subscription', original_transaction_id FROM install_subscriptions
                    WHERE install_id = $2
             ) s
             ON CONFLICT (scope, key, day) DO UPDATE SET
                calls = ai_spend.calls + 1,
                input_tokens = ai_spend.input_tokens + EXCLUDED.input_tokens,
                cached_tokens = ai_spend.cached_tokens + EXCLUDED.cached_tokens,
                output_tokens = ai_spend.output_tokens + EXCLUDED.output_tokens",
            [
                install_id.to_string().into(),
                install_id.into(),
                now.date_naive().into(),
                tokens.input.into(),
                tokens.cached.into(),
                tokens.output.into(),
            ],
        ))
        .await?;
        Ok(())
    }

    /// Enregistrement sans attendre (fin d'un flux) ; échec journalisé seulement.
    pub fn record_later(db: DatabaseConnection, install_id: Uuid, tokens: Tokens) {
        if let Ok(runtime) = tokio::runtime::Handle::try_current() {
            runtime.spawn(async move {
                if let Err(error) = Self::record(&db, install_id, tokens, Utc::now()).await {
                    tracing::error!(?error, "tokens IA non enregistrés");
                }
            });
        }
    }

    /// Refus du proxy (limite de débit IA, plafond de coût) : compté au plus une fois par minute ; au-delà de
    /// `strikes` minutes distinctes en une heure, installation signalée pour `cooldown`.
    pub async fn refused(
        &self,
        db: &DatabaseConnection,
        install_id: Uuid,
        reason: &'static str,
    ) -> Result<(), AppError> {
        if !self.strike(install_id, Instant::now()) {
            return Ok(());
        }
        let until = Utc::now()
            + chrono::Duration::from_std(self.policy.cooldown)
                .map_err(|error| AppError::Internal(error.to_string()))?;
        db.execute(Statement::from_sql_and_values(
            DatabaseBackend::Postgres,
            "UPDATE installs SET ai_flagged_at = now(), ai_flagged_until = $2, ai_flag_reason = $3 WHERE id = $1",
            [install_id.into(), until.into(), reason.into()],
        ))
        .await?;
        tracing::warn!(
            reason,
            "installation signalée : IA refusée pendant le délai de refroidissement"
        );
        Ok(())
    }

    /// Vrai quand le seuil est atteint (compteur remis à zéro).
    fn strike(&self, install_id: Uuid, now: Instant) -> bool {
        let mut strikes = self
            .strikes
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner());
        if strikes.len() > 10_000 {
            strikes.retain(|_, times| {
                times
                    .last()
                    .is_some_and(|last| now.duration_since(*last) < STRIKE_WINDOW)
            });
        }
        let times = strikes.entry(install_id).or_default();
        times.retain(|time| now.duration_since(*time) < STRIKE_WINDOW);
        if times
            .last()
            .is_some_and(|last| now.duration_since(*last) < STRIKE_GAP)
        {
            return false;
        }
        times.push(now);
        if times.len() >= self.policy.strikes as usize {
            strikes.remove(&install_id);
            return true;
        }
        false
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn usage_is_read_from_responses_and_streams() {
        let usage = json!({ "input_tokens": 1200, "input_tokens_details": { "cached_tokens": 200 },
            "output_tokens": 800, "output_tokens_details": { "reasoning_tokens": 100 } });
        assert_eq!(
            Tokens::from_usage(&usage),
            Some(Tokens {
                input: 1200,
                cached: 200,
                output: 800
            })
        );
        assert_eq!(Tokens::from_usage(&json!({})), None);

        let completed = format!(
            "data: {}\n\n",
            json!({ "type": "response.completed", "response": { "usage": usage } })
        );
        let mut reader = StreamUsage::default();
        let stream = format!(
            "data: {{\"type\":\"response.output_text.delta\",\"delta\":\"x\"}}\n\n{completed}"
        );
        let (a, b) = stream.as_bytes().split_at(stream.len() - 25);
        reader.feed(a);
        assert_eq!(reader.tokens, None);
        reader.feed(b);
        assert_eq!(reader.tokens.map(|t| t.output), Some(800));
        assert_eq!(reader.bytes, stream.len());
        assert_eq!(reader.text, 1);
    }

    #[test]
    fn cost_uses_cached_price_for_cached_tokens() {
        let policy = AiPolicy::default();
        // 1 M tokens d'entrée dont 0,5 M en cache, 1 M de sortie : 0,05 + 0,005 + 0,50 $.
        let micro = policy.cost_micro_usd(1_000_000, 500_000, 1_000_000);
        assert!((micro / 1e6 - 0.555).abs() < 1e-9);
    }

    #[test]
    fn calls_in_progress_are_limited_per_install() {
        let guard = Arc::new(AiGuard::new(AiPolicy::default()));
        let (one, other) = (Uuid::new_v4(), Uuid::new_v4());
        let mut held: Vec<_> = (0..MAX_ACTIVE)
            .map(|_| guard.enter(one).expect("place libre"))
            .collect();
        assert!(guard.enter(one).is_none());
        assert!(guard.enter(other).is_some());
        held.pop();
        assert!(guard.enter(one).is_some());
        held.clear();
        assert!(guard.active.lock().unwrap().is_empty());
    }

    #[test]
    fn strikes_count_once_per_minute_and_flag_at_threshold() {
        let guard = AiGuard::new(AiPolicy {
            strikes: 3,
            ..AiPolicy::default()
        });
        let id = Uuid::new_v4();
        let start = Instant::now();
        // Rafale de refus dans la même minute : un seul compté.
        for _ in 0..50 {
            assert!(!guard.strike(id, start));
        }
        assert!(!guard.strike(id, start + Duration::from_secs(61)));
        assert!(guard.strike(id, start + Duration::from_secs(122)));
        // Compteur remis à zéro après le signalement.
        assert!(!guard.strike(id, start + Duration::from_secs(183)));
    }
}
