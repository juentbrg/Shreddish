//! Codes d'invitation (spec 031) : création, activation par une seule installation, révocation. L'accès d'un
//! code activé est un accès offert (`install_grants`, spec 028).

use chrono::{DateTime, Duration, Utc};
use ring::aead::{AES_256_GCM, Aad, LessSafeKey, NONCE_LEN, Nonce, UnboundKey};
use sea_orm::{ConnectionTrait, DatabaseConnection, DbBackend, Statement, TransactionTrait};
use sha2::{Digest, Sha256};
use uuid::Uuid;

use crate::error::AppError;
use crate::subscriptions;

/// Base32 de Crockford : ni I, L, O, U.
const ALPHABET: &[u8; 32] = b"0123456789ABCDEFGHJKMNPQRSTVWXYZ";
/// 12 caractères : 60 bits.
pub const CODE_LENGTH: usize = 12;
/// Délai d'activation après la création (FR-3102).
pub const ACTIVATION_DAYS: i64 = 30;

/// Code neuf, sans séparateurs (`7K4PQ9XMA2BC`).
pub fn new_code() -> String {
    let bytes = rand::random::<[u8; CODE_LENGTH]>();
    bytes
        .iter()
        .map(|byte| ALPHABET[usize::from(byte & 31)] as char)
        .collect()
}

/// Code affiché : `XXXX-XXXX-XXXX`.
pub fn display(code: &str) -> String {
    code.as_bytes()
        .chunks(4)
        .map(|chunk| String::from_utf8_lossy(chunk).into_owned())
        .collect::<Vec<_>>()
        .join("-")
}

/// Saisie normalisée (FR-3101) : casse, espaces et tirets ignorés, `O` → `0`, `I`/`L` → `1` ; `None` si le
/// code n'a pas la forme attendue.
pub fn normalize(input: &str) -> Option<String> {
    let code: String = input
        .chars()
        .filter(|c| !c.is_whitespace() && *c != '-')
        .map(|c| match c.to_ascii_uppercase() {
            'O' => '0',
            'I' | 'L' => '1',
            other => other,
        })
        .collect();
    (code.len() == CODE_LENGTH && code.bytes().all(|b| ALPHABET.contains(&b))).then_some(code)
}

pub fn code_hash(code: &str) -> Vec<u8> {
    Sha256::digest(code.as_bytes()).to_vec()
}

/// Code chiffré (AES-256-GCM, nonce aléatoire en tête, identifiant du code en données associées) : réaffichable
/// dans le back-office, illisible sans la clé du serveur (FR-3101).
pub fn seal(key: &[u8; 32], id: Uuid, code: &str) -> Vec<u8> {
    let nonce = rand::random::<[u8; NONCE_LEN]>();
    let mut sealed = code.as_bytes().to_vec();
    LessSafeKey::new(UnboundKey::new(&AES_256_GCM, key).expect("clé de 32 octets"))
        .seal_in_place_append_tag(
            Nonce::assume_unique_for_key(nonce),
            Aad::from(id.as_bytes()),
            &mut sealed,
        )
        .expect("chiffrement AES-GCM");
    [nonce.as_slice(), &sealed].concat()
}

/// Code déchiffré ; `None` si la clé, l'identifiant ou le contenu ne correspondent pas.
pub fn open(key: &[u8; 32], id: Uuid, sealed: &[u8]) -> Option<String> {
    let (nonce, cipher) = sealed.split_at_checked(NONCE_LEN)?;
    let mut buffer = cipher.to_vec();
    let plain = LessSafeKey::new(UnboundKey::new(&AES_256_GCM, key).ok()?)
        .open_in_place(
            Nonce::try_assume_unique_for_key(nonce).ok()?,
            Aad::from(id.as_bytes()),
            &mut buffer,
        )
        .ok()?;
    String::from_utf8(plain.to_vec()).ok()
}

fn sql(query: &str, values: Vec<sea_orm::Value>) -> Statement {
    Statement::from_sql_and_values(DbBackend::Postgres, query, values)
}

/// Code créé : montré une seule fois.
pub struct Created {
    pub id: Uuid,
    pub code: String,
}

/// Crée un code pour une personne nommée, accès de `access_days` jours après activation. Avec une clé : code
/// gardé chiffré, réaffichable jusqu'à son activation.
pub async fn create(
    db: &impl ConnectionTrait,
    label: &str,
    access_days: i32,
    key: Option<&[u8; 32]>,
    now: DateTime<Utc>,
) -> Result<Created, AppError> {
    let code = new_code();
    let id = Uuid::new_v4();
    db.execute(sql(
        "INSERT INTO invites (id, code_hash, hint, label, access_days, created_at, activate_before, code_sealed)
         VALUES ($1, $2, $3, $4, $5, $6, $7, $8)",
        vec![
            id.into(),
            code_hash(&code).into(),
            code[CODE_LENGTH - 4..].to_owned().into(),
            label.to_owned().into(),
            access_days.into(),
            now.into(),
            (now + Duration::days(ACTIVATION_DAYS)).into(),
            key.map(|key| seal(key, id, &code)).into(),
        ],
    ))
    .await?;
    Ok(Created { id, code })
}

/// Code encore activable, déchiffré pour le back-office : nom et code, `None` s'il est activé, révoqué, périmé,
/// créé sans clé ou illisible avec cette clé.
pub async fn reveal(
    db: &impl ConnectionTrait,
    id: Uuid,
    key: &[u8; 32],
    now: DateTime<Utc>,
) -> Result<Option<(String, String)>, AppError> {
    let row = db
        .query_one(sql(
            "SELECT label, code_sealed FROM invites
             WHERE id = $1 AND code_sealed IS NOT NULL AND install_id IS NULL AND activated_at IS NULL
               AND revoked_at IS NULL AND activate_before > $2",
            vec![id.into(), now.into()],
        ))
        .await?;
    let Some(row) = row else { return Ok(None) };
    let label: String = row.try_get("", "label")?;
    let sealed: Vec<u8> = row.try_get("", "code_sealed")?;
    Ok(open(key, id, &sealed).map(|code| (label, code)))
}

/// Active un code pour l'installation (FR-3103, FR-3104) ; renvoie la fin d'accès. Même installation, même
/// code : la fin d'accès déjà fixée.
pub async fn redeem(
    db: &DatabaseConnection,
    install_id: Uuid,
    input: &str,
    now: DateTime<Utc>,
) -> Result<DateTime<Utc>, AppError> {
    let hash = normalize(input)
        .map(|code| code_hash(&code))
        .ok_or(AppError::InviteInvalid)?;
    let txn = db.begin().await?;
    // Une seule activation : la ligne n'est prise que si aucune installation ne l'a encore.
    let taken = txn
        .query_one(sql(
            "UPDATE invites SET install_id = $1, activated_at = $3, code_sealed = NULL,
                access_until = $3 + make_interval(days => access_days)
             WHERE code_hash = $2 AND install_id IS NULL AND activated_at IS NULL AND revoked_at IS NULL
               AND activate_before > $3
             RETURNING id, label, hint, access_until",
            vec![install_id.into(), hash.clone().into(), now.into()],
        ))
        .await?;
    let Some(row) = taken else {
        let again = txn
            .query_one(sql(
                "SELECT access_until FROM invites
                 WHERE code_hash = $1 AND install_id = $2 AND revoked_at IS NULL AND access_until > $3",
                vec![hash.into(), install_id.into(), now.into()],
            ))
            .await?;
        txn.rollback().await?;
        return again
            .map(|row| {
                row.try_get::<DateTime<Utc>>("", "access_until")
                    .map_err(AppError::from)
            })
            .unwrap_or(Err(AppError::InviteInvalid));
    };
    let until: DateTime<Utc> = row.try_get("", "access_until")?;
    let label: String = row.try_get("", "label")?;
    let hint: String = row.try_get("", "hint")?;
    txn.execute(sql(
        "INSERT INTO install_grants (install_id, expires_at, reason) VALUES ($1, $2, $3)
         ON CONFLICT (install_id) DO UPDATE SET
            expires_at = GREATEST(install_grants.expires_at, EXCLUDED.expires_at), reason = EXCLUDED.reason",
        vec![
            install_id.into(),
            until.into(),
            format!("Invitation …{hint} · {label}").into(),
        ],
    ))
    .await?;
    subscriptions::refresh(&txn, &[install_id]).await?;
    txn.commit().await?;
    tracing::info!("code d'invitation activé");
    Ok(until)
}

/// Révoque un code (FR-3105) : inutilisable, accès offert de son installation retiré. Renvoie son nom, `None`
/// s'il n'existe pas.
pub async fn revoke(
    db: &impl ConnectionTrait,
    id: Uuid,
    now: DateTime<Utc>,
) -> Result<Option<String>, AppError> {
    let Some(row) = db
        .query_one(sql(
            "UPDATE invites SET revoked_at = COALESCE(revoked_at, $2), code_sealed = NULL WHERE id = $1
             RETURNING label, install_id, hint",
            vec![id.into(), now.into()],
        ))
        .await?
    else {
        return Ok(None);
    };
    let label: String = row.try_get("", "label")?;
    let hint: String = row.try_get("", "hint")?;
    if let Some(install) = row.try_get::<Option<Uuid>>("", "install_id")? {
        // Seulement l'accès venu de ce code : un accès offert à la main depuis reste en place.
        db.execute(sql(
            "DELETE FROM install_grants WHERE install_id = $1 AND reason LIKE $2",
            vec![install.into(), format!("Invitation …{hint} · %").into()],
        ))
        .await?;
        subscriptions::refresh(db, &[install]).await?;
    }
    Ok(Some(label))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn codes_have_the_expected_shape() {
        let code = new_code();
        assert_eq!(code.len(), CODE_LENGTH);
        assert_eq!(normalize(&code).as_deref(), Some(code.as_str()));
        assert_eq!(display("7K4PQ9XMA2BC"), "7K4P-Q9XM-A2BC");
        assert_ne!(new_code(), new_code());
    }

    #[test]
    fn typing_is_forgiving() {
        assert_eq!(
            normalize(" 7k4p-q9xm-a2bc ").as_deref(),
            Some("7K4PQ9XMA2BC")
        );
        assert_eq!(normalize("OIL0-0000-0000").as_deref(), Some("011000000000"));
        assert!(normalize("7K4P-Q9XM-A2B").is_none());
        assert!(normalize("7K4P-Q9XM-A2BU").is_none());
        assert!(normalize("").is_none());
    }

    #[test]
    fn sealed_codes_open_only_with_their_key_and_id() {
        let (key, id) = ([3; 32], Uuid::new_v4());
        let sealed = seal(&key, id, "7K4PQ9XMA2BC");
        assert!(!sealed.windows(12).any(|w| w == b"7K4PQ9XMA2BC"));
        assert_eq!(open(&key, id, &sealed).as_deref(), Some("7K4PQ9XMA2BC"));
        assert_eq!(open(&[4; 32], id, &sealed), None);
        assert_eq!(open(&key, Uuid::new_v4(), &sealed), None);
        assert_eq!(open(&key, id, &sealed[..5]), None);
        assert_ne!(seal(&key, id, "7K4PQ9XMA2BC"), sealed);
    }
}
