//! The libraries' things in other colors: those of the window's theme. Each color goes to the one of
//! the theme that is nearest in hue, and stays as light or dark against the others as it was; grays
//! go between the theme's darkest and lightest.

use shade_office_bridge::serde_json::{Value, json};

type Rgb = [f64; 3];

fn hex(s: &str) -> Option<Rgb> {
    let s = s.strip_prefix('#').filter(|s| s.len() == 6)?;
    let n = u32::from_str_radix(s, 16).ok()?;
    Some([n >> 16 & 255, n >> 8 & 255, n & 255].map(|v| f64::from(v) / 255.0))
}

/// Hue 0..6, saturation, lightness.
fn hsl([r, g, b]: Rgb) -> Rgb {
    let (hi, lo) = (r.max(g).max(b), r.min(g).min(b));
    let (l, d) = ((hi + lo) / 2.0, hi - lo);
    if d < 1e-6 {
        return [0.0, 0.0, l];
    }
    let h = if hi == r { ((g - b) / d).rem_euclid(6.0) } else if hi == g { (b - r) / d + 2.0 } else { (r - g) / d + 4.0 };
    [h, d / (1.0 - (2.0 * l - 1.0).abs()).max(1e-6), l]
}

fn rgb([h, s, l]: Rgb) -> Rgb {
    let c = (1.0 - (2.0 * l - 1.0).abs()) * s;
    let f = |n: f64| l + c * (((h + n).rem_euclid(6.0) - 3.0).abs() - 1.0).clamp(0.0, 1.0) - c / 2.0;
    [f(0.0), f(4.0), f(2.0)]
}

pub struct Tint {
    dark: Rgb,
    light: Rgb,
    hues: Vec<Rgb>,
}

impl Tint {
    /// `{dark, light, hues: [...]}`, each "#rrggbb".
    pub fn of(a: &Value) -> Option<Self> {
        let one = |k: &str| hex(a.get(k)?.as_str()?);
        let hues: Vec<Rgb> = a.get("hues")?.as_array()?.iter().filter_map(|h| hex(h.as_str()?)).map(hsl).collect();
        (!hues.is_empty()).then_some(Self { dark: one("dark")?, light: one("light")?, hues })
    }

    fn color(&self, c: Rgb) -> Rgb {
        let [h, s, l] = hsl(c);
        let chroma = c.iter().copied().fold(0.0, f64::max) - c.iter().copied().fold(1.0, f64::min);
        if chroma < 0.12 {
            return std::array::from_fn(|i| self.dark[i] + (self.light[i] - self.dark[i]) * l.powf(1.6));
        }
        let far = |o: f64| { let d = (o - h).abs(); d.min(6.0 - d) };
        let to = self.hues.iter().min_by(|a, b| far(a[0]).total_cmp(&far(b[0]))).copied().unwrap_or([h, s, l]);
        rgb([to[0], to[1], (to[2] + (l - 0.5) * 0.7).clamp(0.08, 0.95)])
    }

    /// Every color in it, however deep: as VectorCraft keeps them, or as "#rrggbb".
    pub fn over(&self, v: &mut Value) {
        match v {
            Value::String(s) => {
                if let Some(c) = hex(s) {
                    let [r, g, b] = self.color(c).map(|v| (v * 255.0).round() as u8);
                    *s = format!("#{r:02x}{g:02x}{b:02x}");
                }
            }
            Value::Array(l) => l.iter_mut().for_each(|v| self.over(v)),
            Value::Object(o) => {
                let n = |k: &str| o.get(k).and_then(Value::as_f64);
                match (o.get("model").and_then(Value::as_str), n("r"), n("g"), n("b")) {
                    (Some("rgb"), Some(r), Some(g), Some(b)) => {
                        let [r, g, b] = self.color([r, g, b]);
                        *v = json!({ "model": "rgb", "r": r, "g": g, "b": b });
                    }
                    _ => o.values_mut().for_each(|v| self.over(v)),
                }
            }
            _ => {}
        }
    }
}

#[test]
fn colors_go_to_the_nearest_of_the_theme() {
    let t = Tint::of(&json!({ "dark": "#101010", "light": "#f0f0f0", "hues": ["#e06c75", "#98c379", "#61afef"] })).unwrap();
    let mut v = json!({ "a": "#ff0000", "b": [{ "model": "rgb", "r": 0.0, "g": 0.0, "b": 0.0 }], "name": "Red", "c": "#808080" });
    t.over(&mut v);
    let red = hex(v["a"].as_str().unwrap()).unwrap();
    assert!(red[0] > red[1] && red[0] > red[2], "{v}");
    assert!((v["b"][0]["r"].as_f64().unwrap() - 16.0 / 255.0).abs() < 1e-3, "{v}");
    assert_eq!(v["name"], "Red");
    let there = hsl(hex("#61afef").unwrap());
    let back = rgb(there);
    assert!((back[2] - 239.0 / 255.0).abs() < 1e-6 && (back[0] - 97.0 / 255.0).abs() < 1e-6, "{back:?}");
}
