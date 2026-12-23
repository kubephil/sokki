//! What happens when a word ends: the typo fixer (`sokki-typos`, the same
//! model as the Android keyboard's `Typos.kt`) and the missing space after
//! punctuation (`Spacing.kt`, in `spacing.rs`).

use std::path::Path;
use std::sync::Mutex;

use sokki_autocorrect::text::{Utf16, suffix_from_u16, u16_len, word_before};
use sokki_typos::Typos;

use crate::spacing;

static TYPOS: Mutex<Option<Typos>> = Mutex::new(None);

pub fn load(folder: &Path, rows: &str) -> Result<(), String> {
    let mut slot = TYPOS.lock().unwrap();
    if slot.is_none() {
        *slot = Some(Typos::load(folder, folder)?);
    }
    if let Some(t) = slot.as_mut() {
        t.set_keyboard(&rows.split(' ').collect::<Vec<_>>());
    }
    Ok(())
}

/// The fix for the word at the end of `before`: how many UTF-16 units to
/// replace, and with what. `kept`: words the person put back (undid a fix),
/// one per line; they stay as typed.
pub fn fix(before: &str, kept: &str) -> Option<(usize, String)> {
    let slot = TYPOS.lock().unwrap();
    let typos = slot.as_ref();
    let token_at = before.rfind(char::is_whitespace).map_or(0, |i| {
        i + before[i..].chars().next().map_or(1, char::len_utf8)
    });
    let token = &before[token_at..];
    if let Some(spaced) = spacing::fix(token, true) {
        // The new last word stands on its own now, so it is looked at too.
        let text = format!("{}{spaced}", &before[..token_at]);
        let text = match typos.and_then(|t| word_fix(t, &text, kept)) {
            Some((n, with)) => {
                format!(
                    "{}{with}",
                    sokki_autocorrect::text::prefix_u16(&text, u16_len(&text) - n)
                )
            }
            None => text,
        };
        return Some((u16_len(token), text[token_at..].to_string()));
    }
    word_fix(typos?, before, kept)
}

fn word_fix(typos: &Typos, before: &str, kept: &str) -> Option<(usize, String)> {
    let is_kept = |w: &str| {
        let w = sokki_typos::fold(w);
        kept.lines().any(|k| sokki_typos::fold(k) == w)
    };
    let u = Utf16::new(before);
    let end = u16_len(before);
    let (start, word, prevs) = word_before(&u, end)?;
    if is_kept(&word) {
        return None;
    }
    let prevs: Vec<&str> = prevs.iter().map(String::as_str).collect();
    let fixed = typos.correction(&word, &prevs, None).filter(|f| *f != word);
    // A letter that slipped across the space ("wi rhaben" -> "wir haben").
    if start > 0
        && u.char_before(start) == Some(' ')
        && let Some((from, prev, _)) = word_before(&u, start - 1)
        && !is_kept(&prev)
        && let Some((a, b)) = typos.boundary_slip(&prev, &word, fixed.as_deref())
    {
        return Some((end - from, format!("{a} {b}")));
    }
    let fixed = fixed.or_else(|| typos.last_letter(&word))?;
    debug_assert_eq!(suffix_from_u16(before, start), word);
    Some((end - start, fixed))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn ready() {
        let root = Path::new(env!("CARGO_MANIFEST_DIR")).join("../../..");
        let folder = std::env::temp_dir().join(format!("sokki-typing-{}", std::process::id()));
        std::fs::create_dir_all(&folder).unwrap();
        // One folder, as in the keyboard's bundle (project.yml).
        for dir in [
            "mobile/keyboard/src/main/assets/sokki",
            "crates/sokki-typos/data",
        ] {
            for f in std::fs::read_dir(root.join(dir)).unwrap() {
                let f = f.unwrap();
                if f.file_type().unwrap().is_file() {
                    std::fs::copy(f.path(), folder.join(f.file_name())).unwrap();
                }
            }
        }
        load(&folder, "qwertzuiop asdfghjkl yxcvbnm").unwrap();
        let _ = std::fs::remove_dir_all(folder);
    }

    fn typed(before: &str) -> String {
        match fix(before, "") {
            Some((n, t)) => {
                format!(
                    "{}{t}",
                    sokki_autocorrect::text::prefix_u16(before, u16_len(before) - n)
                )
            }
            None => before.to_string(),
        }
    }

    #[test]
    fn fixes_typos_and_leaves_words() {
        ready();
        assert_eq!(typed("ich habe das nciht"), "ich habe das nicht");
        assert_eq!(typed("this is teh"), "this is the");
        assert_eq!(typed("das ist geil"), "das ist geil");
        assert_eq!(typed("wi rhaben"), "wir haben");
        // Emoji are two UTF-16 units: the length counts from the end.
        assert_eq!(typed("👍 das ist nciht"), "👍 das ist nicht");
        // Put back once: stays.
        assert_eq!(fix("ich habe das nciht", "nciht"), None);
        // An address isn't a word.
        assert_eq!(typed("sokki.org"), "sokki.org");
        // Space after punctuation, and the word after it fixed too.
        assert_eq!(typed("klar.we"), "klar. We");
        assert_eq!(typed("klar,dass"), "klar, dass");
    }
}
