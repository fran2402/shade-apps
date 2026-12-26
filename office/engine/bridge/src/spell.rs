//! Spelling for the engines that would want a dictionary installed for it: the word list WordCraft
//! brings, so the three apps find the same mistakes. A language it has no words for isn't checked.

use craft_proof as proof;

pub struct Miss {
    /// Where it is, in characters.
    pub start: usize,
    pub end: usize,
    pub word: String,
    pub suggestions: Vec<String>,
}

/// Is this word right in `lang` ("en-US"; none: any English), or one of `known` (in small letters)?
pub fn right(word: &str, lang: Option<&str>, known: &[String]) -> bool {
    known.contains(&word.to_lowercase()) || proof::is_correct_for(word, Some(lang.unwrap_or("en")))
}

pub fn suggest(word: &str) -> Vec<String> {
    proof::suggest(word, 6)
}

/// The words of a text that aren't right.
pub fn misses(text: &str, known: &[String]) -> Vec<Miss> {
    proof::words(text)
        .into_iter()
        .filter_map(|(a, b)| {
            let word = text.get(a..b)?;
            (!right(word, None, known)).then(|| {
                let start = text[..a].chars().count();
                Miss { start, end: start + word.chars().count(), word: word.into(), suggestions: suggest(word) }
            })
        })
        .collect()
}

/// What the window says are words: `known`, a list.
pub fn known(a: &serde_json::Value) -> Vec<String> {
    a.get("known").and_then(serde_json::Value::as_array).into_iter().flatten().filter_map(|w| w.as_str().map(str::to_lowercase)).collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn finds_what_is_wrong() {
        let m = misses("Teh rain, definately colour naïve", &["teh".into()]);
        assert_eq!(m.len(), 1);
        assert_eq!((m[0].start, m[0].end, m[0].word.as_str()), (10, 20, "definately"));
        assert!(m[0].suggestions.iter().any(|s| s == "definitely"));
    }
}
