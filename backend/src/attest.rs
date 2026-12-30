//! App Attest (spec 038) : preuve qu'une action IA vient de l'app publiée, sur un vrai appareil Apple.
//!
//! Étapes d'Apple (« Validating apps that connect to your server ») : attestation une fois par clé (certificats
//! jusqu'à la racine d'Apple, défi du serveur, identifiant de l'app), puis une signature par action, compteur
//! strictement croissant. Tout est vérifié ici, sans appel à Apple.

use std::time::Duration;

use ciborium::Value;
use ring::digest::{SHA256, digest};
use ring::signature::{ECDSA_P256_SHA256_ASN1, UnparsedPublicKey};
use rustls_pki_types::{CertificateDer, SignatureVerificationAlgorithm, UnixTime};
use webpki::{EndEntityCert, ExtendedKeyUsageValidator, KeyPurposeIdIter, anchor_from_trusted_cert};
use x509_parser::prelude::{FromDer, X509Certificate};

/// Racine « Apple App Attestation Root CA » (https://www.apple.com/certificateauthority/), valable jusqu'en 2045.
const APPLE_ROOT: &[u8] = include_bytes!("apple_app_attestation_root.cer");
/// Extension du certificat qui porte le défi signé.
const NONCE_OID: &str = "1.2.840.113635.100.8.2";
/// Origine de l'app annoncée par iOS : TestFlight, signature de développement, App Store, distribution ad hoc.
const CATEGORIES: &[u32] = &[2, 3, 4, 5];

const PRODUCTION: &[u8; 16] = b"appattest\0\0\0\0\0\0\0";
const DEVELOPMENT: &[u8; 16] = b"appattestdevelop";
/// `RP ID` (32), drapeaux (1), compteur (4).
const HEADER: usize = 37;
/// En-tête, environnement (16), longueur de l'identifiant (2).
const KEY_ID_START: usize = HEADER + 18;
const KEY_ID_END: usize = KEY_ID_START + 32;

/// Durée de vie d'un défi.
pub const CHALLENGE_TTL: Duration = Duration::from_secs(5 * 60);

/// Motif du refus, pour les journaux seulement.
#[derive(Debug, PartialEq, Eq, thiserror::Error)]
#[error("{0}")]
pub struct Refused(pub &'static str);

type Checked<T> = Result<T, Refused>;

pub struct AppAttest {
    app_id_hash: Vec<u8>,
    root: CertificateDer<'static>,
    environment: &'static [u8; 16],
    categories: &'static [u32],
}

/// Usage des certificats non imposé par Apple.
struct AnyUsage;

impl ExtendedKeyUsageValidator for AnyUsage {
    fn validate(&self, _: KeyPurposeIdIter<'_, '_>) -> Result<(), webpki::Error> {
        Ok(())
    }
}

static ALGORITHMS: &[&dyn SignatureVerificationAlgorithm] = &[
    webpki::ring::ECDSA_P256_SHA256,
    webpki::ring::ECDSA_P256_SHA384,
    webpki::ring::ECDSA_P384_SHA256,
    webpki::ring::ECDSA_P384_SHA384,
];

impl AppAttest {
    /// `app_id` : « équipe.bundle ». `development` : clés de l'environnement de test d'Apple au lieu de la production.
    pub fn new(app_id: &str, development: bool) -> Self {
        Self::with_root(app_id, development, APPLE_ROOT.to_vec())
    }

    /// Racine choisie (tests).
    pub fn with_root(app_id: &str, development: bool, root: Vec<u8>) -> Self {
        Self {
            app_id_hash: sha256(&[app_id.as_bytes()]),
            root: CertificateDer::from(root),
            environment: if development { DEVELOPMENT } else { PRODUCTION },
            categories: CATEGORIES,
        }
    }

    /// Attestation d'une clé neuve : clé publique (point P-256 non compressé) à garder pour les signatures.
    pub fn verify_attestation(
        &self,
        object: &[u8],
        key_id: &[u8],
        challenge: &[u8],
        now: UnixTime,
    ) -> Checked<Vec<u8>> {
        self.verify_hashed(object, key_id, &sha256(&[challenge]), now)
    }

    fn verify_hashed(
        &self,
        object: &[u8],
        key_id: &[u8],
        client_data_hash: &[u8],
        now: UnixTime,
    ) -> Checked<Vec<u8>> {
        let object = read(&mut &object[..])?;
        if field(&object, "fmt").and_then(Value::as_text) != Some("apple-appattest") {
            return Err(Refused("format"));
        }
        let statement = field(&object, "attStmt").ok_or(Refused("attStmt absent"))?;
        let chain: Vec<&[u8]> = field(statement, "x5c")
            .and_then(Value::as_array)
            .ok_or(Refused("x5c absent"))?
            .iter()
            .filter_map(|cert| cert.as_bytes().map(Vec::as_slice))
            .collect();
        let auth = bytes(&object, "authData").ok_or(Refused("authData absent"))?;
        let (leaf, intermediates) = chain.split_first().ok_or(Refused("x5c vide"))?;
        self.check_chain(leaf, intermediates, now)?;

        let (_, cert) = X509Certificate::from_der(leaf).map_err(|_| Refused("certificat"))?;
        let nonce = sha256(&[auth, client_data_hash]);
        if signed_nonce(&cert).ok_or(Refused("défi signé absent"))? != nonce {
            return Err(Refused("défi"));
        }
        let public_key = cert.public_key().subject_public_key.data.to_vec();
        if sha256(&[&public_key]) != key_id {
            return Err(Refused("identifiant de clé"));
        }
        self.check_app(auth)?;
        if counter(auth)? != 0 {
            return Err(Refused("compteur"));
        }
        if auth.get(HEADER..HEADER + 16) != Some(self.environment.as_slice()) {
            return Err(Refused("environnement"));
        }
        // Longueur annoncée ignorée : parfois fausse sur iOS 26, l'identifiant fait toujours 32 octets.
        if auth.get(KEY_ID_START..KEY_ID_END) != Some(key_id) {
            return Err(Refused("identifiant dans authData"));
        }
        self.check_category(&auth[KEY_ID_END..])?;
        Ok(public_key)
    }

    /// Signature d'une action : nouveau compteur, à garder avant d'accepter l'action.
    pub fn verify_assertion(
        &self,
        object: &[u8],
        client_data: &[u8],
        public_key: &[u8],
        previous: u32,
    ) -> Checked<u32> {
        let object = read(&mut &object[..])?;
        let auth = bytes(&object, "authenticatorData").ok_or(Refused("authenticatorData absent"))?;
        let signature = bytes(&object, "signature").ok_or(Refused("signature absente"))?;
        let nonce = sha256(&[auth, &sha256(&[client_data])]);
        UnparsedPublicKey::new(&ECDSA_P256_SHA256_ASN1, public_key)
            .verify(&nonce, signature)
            .map_err(|_| Refused("signature"))?;
        self.check_app(auth)?;
        let counter = counter(auth)?;
        if counter <= previous {
            return Err(Refused("compteur"));
        }
        Ok(counter)
    }

    fn check_chain(&self, leaf: &[u8], intermediates: &[&[u8]], now: UnixTime) -> Checked<()> {
        let anchor = anchor_from_trusted_cert(&self.root).map_err(|_| Refused("racine"))?;
        let leaf = CertificateDer::from(leaf);
        let intermediates: Vec<_> = intermediates.iter().map(|der| CertificateDer::from(*der)).collect();
        EndEntityCert::try_from(&leaf)
            .map_err(|_| Refused("certificat"))?
            .verify_for_usage(ALGORITHMS, &[anchor], &intermediates, now, AnyUsage, None, None)
            .map_err(|_| Refused("chaîne de certificats"))?;
        Ok(())
    }

    fn check_app(&self, auth: &[u8]) -> Checked<()> {
        if auth.get(..32) == Some(self.app_id_hash.as_slice()) {
            Ok(())
        } else {
            Err(Refused("identifiant de l'app"))
        }
    }

    /// Après la clé publique, dictionnaire facultatif : absent des versions d'iOS plus anciennes.
    fn check_category(&self, mut rest: &[u8]) -> Checked<()> {
        read(&mut rest)?;
        if rest.is_empty() {
            return Ok(());
        }
        let extensions = read(&mut rest)?;
        let Some(category) = field(&extensions, "apple_validation_category_01") else {
            return Ok(());
        };
        // Quatre octets, poids faible en tête (exemple d'Apple), « UInt32 » selon la documentation.
        let known = category
            .as_bytes()
            .and_then(|bytes| bytes.as_slice().try_into().ok().map(u32::from_le_bytes))
            .or_else(|| category.as_integer().and_then(|value| u32::try_from(value).ok()))
            .is_some_and(|value| self.categories.contains(&value));
        if known { Ok(()) } else { Err(Refused("origine de l'app")) }
    }
}

/// Données signées par l'app pour une action : route, type d'action, empreinte du jeton d'installation.
pub fn client_data(kind: &str, token_hash: &[u8]) -> Vec<u8> {
    let token: String = token_hash.iter().map(|byte| format!("{byte:02x}")).collect();
    format!("/v1/quota/consume\n{kind}\n{token}").into_bytes()
}

fn sha256(parts: &[&[u8]]) -> Vec<u8> {
    digest(&SHA256, &parts.concat()).as_ref().to_vec()
}

fn read(input: &mut &[u8]) -> Checked<Value> {
    ciborium::from_reader(input).map_err(|_| Refused("CBOR"))
}

fn field<'a>(map: &'a Value, name: &str) -> Option<&'a Value> {
    map.as_map()?.iter().find(|(key, _)| key.as_text() == Some(name)).map(|(_, value)| value)
}

fn bytes<'a>(map: &'a Value, name: &str) -> Option<&'a [u8]> {
    field(map, name)?.as_bytes().map(Vec::as_slice)
}

fn counter(auth: &[u8]) -> Checked<u32> {
    auth.get(HEADER - 4..HEADER)
        .and_then(|bytes| bytes.try_into().ok())
        .map(u32::from_be_bytes)
        .ok_or(Refused("authenticatorData trop court"))
}

/// `SEQUENCE { [1] EXPLICIT { OCTET STRING (32 octets) } }`.
fn signed_nonce<'a>(cert: &X509Certificate<'a>) -> Option<&'a [u8]> {
    let extension = cert.extensions().iter().find(|ext| ext.oid.to_id_string() == NONCE_OID)?;
    match extension.value {
        [0x30, 36, 0xa1, 34, 0x04, 32, nonce @ ..] if nonce.len() == 32 => Some(nonce),
        _ => None,
    }
}

#[cfg(test)]
mod tests {
    use base64::Engine;
    use base64::engine::general_purpose::STANDARD;

    use super::*;

    /// Attestation publiée par Apple (« Attestation Object Validation Guide ») : vraie chaîne, vraie app d'exemple.
    fn sample() -> (AppAttest, Vec<u8>, Vec<u8>) {
        let object = include_str!("../tests/fixtures/appattest/apple-guide.b64");
        let mut attest = AppAttest::new("1234567890.com.example.myapp", false);
        attest.categories = &[1];
        (
            attest,
            STANDARD.decode(object.trim()).unwrap(),
            STANDARD.decode("zgSY9YSD+7TaDXssY6WlOPVS1K3Lmk+pFhlcSWE+ZV0=").unwrap(),
        )
    }

    fn at(seconds: u64) -> UnixTime {
        UnixTime::since_unix_epoch(Duration::from_secs(seconds))
    }

    /// Dans l'exemple d'Apple, le défi est passé tel quel comme empreinte (24 octets).
    const CHALLENGE: &[u8] = b"example_server_challenge";

    #[test]
    fn apple_sample() {
        let (mut attest, object, key_id) = sample();
        let value = read(&mut &object[..]).unwrap();
        let chain = field(field(&value, "attStmt").unwrap(), "x5c").unwrap().as_array().unwrap();
        let (_, cert) = X509Certificate::from_der(chain[0].as_bytes().unwrap()).unwrap();
        let now = cert.validity().not_before.timestamp() as u64 + 60;
        let run = |attest: &AppAttest, key_id: &[u8], hash: &[u8], now| {
            attest.verify_hashed(&object, key_id, hash, at(now))
        };
        let public_key = run(&attest, &key_id, CHALLENGE, now).unwrap();
        assert_eq!(sha256(&[&public_key]), key_id);
        // Chaque contrôle refuse pour sa propre raison.
        let refused = |reason| Err(Refused(reason));
        assert_eq!(run(&attest, &key_id, b"autre", now), refused("défi"));
        assert_eq!(run(&attest, &[0; 32], CHALLENGE, now), refused("identifiant de clé"));
        assert_eq!(run(&attest, &key_id, CHALLENGE, now + 40 * 365 * 86400), refused("chaîne de certificats"));
        assert_eq!(run(&attest, &key_id, CHALLENGE, now - 40 * 86400), refused("chaîne de certificats"));
        attest.categories = CATEGORIES;
        assert_eq!(run(&attest, &key_id, CHALLENGE, now), refused("origine de l'app"));
        let other = AppAttest::new("1234567890.com.example.other", false);
        assert_eq!(run(&other, &key_id, CHALLENGE, now), refused("identifiant de l'app"));
        let development = AppAttest::new("1234567890.com.example.myapp", true);
        assert_eq!(run(&development, &key_id, CHALLENGE, now), refused("environnement"));
    }

    /// Octets signés identiques à ceux de l'app (`AppAttestTests.signedBytesMatchTheServer`).
    #[test]
    fn signed_bytes_match_the_app() {
        assert_eq!(
            client_data("meal", &crate::auth::token_hash("tok")),
            b"/v1/quota/consume\nmeal\n1a7674eb4ee78df7e1ac439a93c3fa8e3c945784d4dec9fd8e3011738b2f1d62"
        );
    }

    #[test]
    fn garbage_is_refused() {
        let attest = AppAttest::new("1234567890.com.example.myapp", false);
        for object in [&b""[..], b"\xa0", b"\xff\xff", &[0x9f; 5000]] {
            assert!(attest.verify_attestation(object, &[0; 32], b"x", at(1_800_000_000)).is_err());
            assert!(attest.verify_assertion(object, b"x", &[4; 65], 0).is_err());
        }
    }
}
