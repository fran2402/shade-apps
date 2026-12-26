//! The order of a clip's effects, which is the order they work in. FilmCraft applies them from the
//! first to the last but has no command to change that; this is one step of its undo like any other.

use filmcraft_engine::{EffectSel, EngineError, Session};
use filmcraft_project::{ClipId, EffectInstance, EffectKind, graphic};

/// Motion, opacity, volume and the layers of a title keep their places.
fn free(e: &EffectInstance) -> bool {
    !graphic::is_layer(e) && e.def().is_none_or(|d| !d.intrinsic)
}

fn sounds(e: &EffectInstance) -> bool {
    e.def().is_some_and(|d| d.kind == EffectKind::Audio)
}

/// Puts the effect at `from` where the one at `to` is, and that one after or before it.
pub fn shift(s: &mut Session, clip: ClipId, from: usize, to: usize) -> Result<(), String> {
    if from == to {
        return Ok(());
    }
    let had = s.active_sequence().and_then(|q| q.find_item(clip)).map(|(_, it)| it.effects.clone()).unwrap_or_default();
    let chosen = s.state.selected_effect.clone().filter(|e| e.clip == clip).and_then(|e| e.index(&had));
    let now = s
        .edit_sequence("Reorder Effects", |q, _, _| {
            let (_, it) = q.find_item_mut(clip).ok_or(EngineError::Other("that clip is gone".into()))?;
            let (Some(a), Some(b)) = (it.effects.get(from), it.effects.get(to)) else { return Err(EngineError::Other("that effect is gone".into())) };
            if !free(a) || !free(b) || sounds(a) != sounds(b) {
                return Err(EngineError::Other("this effect can't be moved there".into()));
            }
            let e = it.effects.remove(from);
            it.effects.insert(to, e);
            Ok(it.effects.clone())
        })
        .map_err(|e| e.to_string())?;
    s.state.selected_mask = s.state.selected_mask.filter(|m| m.clip != clip);
    // what was chosen stays chosen, wherever it went
    if let Some(i) = chosen {
        let gone = i - usize::from(i > from);
        let i = if i == from { to } else { gone + usize::from(gone >= to) };
        s.state.selected_effect = EffectSel::of(clip, &now, i);
    }
    Ok(())
}
