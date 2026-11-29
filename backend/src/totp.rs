//! Codes à usage unique (TOTP, RFC 6238 : HMAC-SHA1, 6 chiffres, 30 s) pour la connexion au back-office
//! (spec 028 FR-2811). Secret en base32 (applis d'authentification : Google Authenticator, 1Password…).

use hmac::{Hmac, Mac};
use sha1::Sha1;

const STEP: u64 = 30;
const DIGITS: u32 = 6;

/// Base32 RFC 4648 sans remplissage, majuscules ou minuscules, espaces ignorés.
pub fn decode_base32(text: &str) -> Option<Vec<u8>> {
    let mut bits: u64 = 0;
    let mut count = 0;
    let mut out = vec![];
    for c in text.chars().filter(|c| !c.is_whitespace() && *c != '=') {
        let value = match c.to_ascii_uppercase() {
            c @ 'A'..='Z' => c as u64 - 'A' as u64,
            c @ '2'..='7' => c as u64 - '2' as u64 + 26,
            _ => return None,
        };
        bits = (bits << 5) | value;
        count += 5;
        if count >= 8 {
            count -= 8;
            out.push((bits >> count) as u8);
            bits &= (1 << count) - 1;
        }
    }
    (!out.is_empty()).then_some(out)
}

pub fn encode_base32(bytes: &[u8]) -> String {
    const ALPHABET: &[u8] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZ234567";
    let mut out = String::new();
    let mut bits: u64 = 0;
    let mut count = 0;
    for byte in bytes {
        bits = (bits << 8) | u64::from(*byte);
        count += 8;
        while count >= 5 {
            count -= 5;
            out.push(ALPHABET[((bits >> count) & 31) as usize] as char);
        }
    }
    if count > 0 {
        out.push(ALPHABET[((bits << (5 - count)) & 31) as usize] as char);
    }
    out
}

/// Code d'un pas de temps (HOTP, RFC 4226).
pub fn code(secret: &[u8], step: u64) -> u32 {
    let Ok(mut mac) = Hmac::<Sha1>::new_from_slice(secret) else {
        return u32::MAX;
    };
    mac.update(&step.to_be_bytes());
    let hash = mac.finalize().into_bytes();
    let offset = (hash[19] & 0x0f) as usize;
    let binary = (u32::from(hash[offset]) & 0x7f) << 24
        | u32::from(hash[offset + 1]) << 16
        | u32::from(hash[offset + 2]) << 8
        | u32::from(hash[offset + 3]);
    binary % 10u32.pow(DIGITS)
}

/// Pas de temps accepté pour `input` à `unix_seconds` (un pas d'écart toléré pour l'horloge), comparaison à
/// temps constant ; `None` si le code est faux.
pub fn verify(secret: &[u8], input: &str, unix_seconds: u64) -> Option<u64> {
    let input = input.trim().replace(' ', "");
    if input.len() != DIGITS as usize || !input.chars().all(|c| c.is_ascii_digit()) {
        return None;
    }
    let current = unix_seconds / STEP;
    let mut found = None;
    for step in [current.saturating_sub(1), current, current + 1] {
        let expected = format!("{:0width$}", code(secret, step), width = DIGITS as usize);
        let equal = expected
            .bytes()
            .zip(input.bytes())
            .fold(0u8, |acc, (a, b)| acc | (a ^ b))
            == 0;
        if equal && found.is_none() {
            found = Some(step);
        }
    }
    found
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Vecteurs de la RFC 6238 (annexe B, SHA-1, secret « 12345678901234567890 »), 6 derniers chiffres.
    #[test]
    fn rfc_6238_vectors() {
        let secret = b"12345678901234567890";
        assert_eq!(code(secret, 59 / 30), 287_082);
        assert_eq!(code(secret, 1_111_111_109 / 30), 81_804);
        assert_eq!(code(secret, 1_234_567_890 / 30), 5_924);
        assert_eq!(code(secret, 2_000_000_000 / 30), 279_037);
    }

    #[test]
    fn base32_round_trip() {
        let secret = b"12345678901234567890";
        let text = encode_base32(secret);
        assert_eq!(text, "GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ");
        assert_eq!(decode_base32(&text.to_lowercase()).unwrap(), secret);
        assert!(decode_base32("1!").is_none());
    }

    #[test]
    fn verify_accepts_one_step_of_drift_only() {
        let secret = b"12345678901234567890";
        let now = 1_111_111_109;
        let code_now = format!("{:06}", code(secret, now / 30));
        assert_eq!(verify(secret, &code_now, now), Some(now / 30));
        assert!(verify(secret, &code_now, now + 30).is_some());
        assert!(verify(secret, &code_now, now + 90).is_none());
        assert!(verify(secret, "12345", now).is_none());
        assert!(verify(secret, "abcdef", now).is_none());
    }
}
