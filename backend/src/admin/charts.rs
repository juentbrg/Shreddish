//! Graphiques SVG rendus par le serveur (page Statistiques, spec 028) : aucune bibliothèque JavaScript.
//! Traits fins, grille discrète, info-bulle native (`<title>`) sur chaque point ou barre, deux séries au plus
//! (classes `s-a` bleu, `s-b` terracotta : palette validée en clair et en sombre).

use std::fmt::Write;

const WIDTH: f64 = 640.0;
const HEIGHT: f64 = 220.0;
const LEFT: f64 = 52.0;
const RIGHT: f64 = 16.0;
const TOP: f64 = 16.0;
const BOTTOM: f64 = 28.0;

pub struct Series<'a> {
    pub name: &'a str,
    /// `s-a` ou `s-b`.
    pub class: &'a str,
    pub values: Vec<f64>,
}

fn escape(text: &str) -> String {
    text.replace('&', "&amp;")
        .replace('<', "&lt;")
        .replace('>', "&gt;")
        .replace('"', "&quot;")
}

/// Graduation « ronde » au-dessus du maximum (1, 2, 2,5, 5 × 10ⁿ), 4 intervalles.
fn nice_max(max: f64) -> f64 {
    if max <= 0.0 {
        return 1.0;
    }
    let raw = max / 4.0;
    let magnitude = 10f64.powf(raw.log10().floor());
    let step = [1.0, 2.0, 2.5, 5.0, 10.0]
        .iter()
        .map(|m| m * magnitude)
        .find(|s| *s >= raw)
        .unwrap_or(raw);
    step * 4.0
}

fn frame(labels: &[String], top: f64, format: &dyn Fn(f64) -> String, aria: &str) -> (String, f64) {
    let mut svg = String::new();
    let plot_w = WIDTH - LEFT - RIGHT;
    let plot_h = HEIGHT - TOP - BOTTOM;
    let _ = write!(
        svg,
        r#"<svg class="chart" viewBox="0 0 {WIDTH} {HEIGHT}" role="img" aria-label="{}" preserveAspectRatio="xMidYMid meet">"#,
        escape(aria)
    );
    for i in 0..=4 {
        let value = top * f64::from(i) / 4.0;
        let y = TOP + plot_h - plot_h * f64::from(i) / 4.0;
        let _ = write!(
            svg,
            r#"<line class="grid{}" x1="{LEFT}" x2="{}" y1="{y:.1}" y2="{y:.1}"/><text class="axis" x="{}" y="{:.1}" text-anchor="end">{}</text>"#,
            if i == 0 { " base" } else { "" },
            WIDTH - RIGHT,
            LEFT - 8.0,
            y + 4.0,
            escape(&format(value))
        );
    }
    let step = plot_w / labels.len().max(1) as f64;
    for (i, label) in labels.iter().enumerate() {
        // Un mois sur deux si la place manque.
        if labels.len() > 8 && i % 2 == 1 && i != labels.len() - 1 {
            continue;
        }
        let x = LEFT + step * (i as f64 + 0.5);
        let _ = write!(
            svg,
            r#"<text class="axis" x="{x:.1}" y="{}" text-anchor="middle">{}</text>"#,
            HEIGHT - 8.0,
            escape(label)
        );
    }
    (svg, step)
}

/// Courbes (une ou deux séries, même unité). Série unique : aire légère sous la courbe. Dernière valeur
/// étiquetée directement.
pub fn line(
    labels: &[String],
    series: &[Series],
    format: &dyn Fn(f64) -> String,
    aria: &str,
) -> String {
    let max = series
        .iter()
        .flat_map(|s| s.values.iter().copied())
        .fold(0.0, f64::max);
    let top = nice_max(max);
    let (mut svg, step) = frame(labels, top, format, aria);
    let plot_h = HEIGHT - TOP - BOTTOM;
    let point = |i: usize, v: f64| {
        (
            LEFT + step * (i as f64 + 0.5),
            TOP + plot_h - plot_h * (v / top).clamp(0.0, 1.0),
        )
    };
    for s in series {
        let points: Vec<(f64, f64)> = s
            .values
            .iter()
            .enumerate()
            .map(|(i, v)| point(i, *v))
            .collect();
        if points.is_empty() {
            continue;
        }
        let path: String = points
            .iter()
            .map(|(x, y)| format!("{x:.1},{y:.1}"))
            .collect::<Vec<_>>()
            .join(" ");
        if series.len() == 1 {
            let (first, last) = (points[0].0, points[points.len() - 1].0);
            let base = TOP + plot_h;
            let _ = write!(
                svg,
                r#"<polygon class="area {}" points="{first:.1},{base:.1} {path} {last:.1},{base:.1}"/>"#,
                s.class
            );
        }
        let _ = write!(
            svg,
            r#"<polyline class="stroke {}" points="{path}"/>"#,
            s.class
        );
        for (i, (x, y)) in points.iter().enumerate() {
            let _ = write!(
                svg,
                r#"<g class="hit"><rect x="{:.1}" y="{TOP}" width="{step:.1}" height="{plot_h:.1}"/><circle class="dot {}" cx="{x:.1}" cy="{y:.1}" r="4"/><title>{} · {} : {}</title></g>"#,
                x - step / 2.0,
                s.class,
                escape(&labels[i]),
                escape(s.name),
                escape(&format(s.values[i]))
            );
        }
        let (x, y) = points[points.len() - 1];
        let _ = write!(
            svg,
            r#"<text class="value" x="{:.1}" y="{:.1}" text-anchor="end">{}</text>"#,
            x - 6.0,
            (y - 10.0).max(TOP + 10.0),
            escape(&format(s.values[s.values.len() - 1]))
        );
    }
    svg.push_str("</svg>");
    svg
}

/// Barres groupées (une ou deux séries), extrémités arrondies posées sur la ligne de base, 2 px d'écart.
pub fn bars(
    labels: &[String],
    series: &[Series],
    format: &dyn Fn(f64) -> String,
    aria: &str,
) -> String {
    let max = series
        .iter()
        .flat_map(|s| s.values.iter().copied())
        .fold(0.0, f64::max);
    let top = nice_max(max);
    let (mut svg, step) = frame(labels, top, format, aria);
    let plot_h = HEIGHT - TOP - BOTTOM;
    let base = TOP + plot_h;
    let group = (step * 0.62).min(44.0);
    let width = (group - 2.0 * (series.len() as f64 - 1.0)) / series.len().max(1) as f64;
    for (i, label) in labels.iter().enumerate() {
        let start = LEFT + step * (i as f64 + 0.5) - group / 2.0;
        for (k, s) in series.iter().enumerate() {
            let value = s.values.get(i).copied().unwrap_or(0.0);
            let h = plot_h * (value / top).clamp(0.0, 1.0);
            let x = start + k as f64 * (width + 2.0);
            let r = 4f64.min(width / 2.0).min(h);
            let y = base - h;
            let shape = if h > 0.0 {
                format!(
                    "M{x:.1},{base:.1}V{:.1}Q{x:.1},{y:.1} {:.1},{y:.1}H{:.1}Q{:.1},{y:.1} {:.1},{:.1}V{base:.1}Z",
                    y + r,
                    x + r,
                    x + width - r,
                    x + width,
                    x + width,
                    y + r
                )
            } else {
                String::new()
            };
            let _ = write!(
                svg,
                r#"<g class="hit"><rect x="{:.1}" y="{TOP}" width="{:.1}" height="{plot_h:.1}"/><path class="bar {}" d="{shape}"/><title>{} · {} : {}</title></g>"#,
                x - 1.0,
                width + 2.0,
                s.class,
                escape(label),
                escape(s.name),
                escape(&format(value))
            );
        }
    }
    svg.push_str("</svg>");
    svg
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn nice_scale_rounds_up() {
        assert_eq!(nice_max(0.0), 1.0);
        assert_eq!(nice_max(37.0), 40.0);
        assert_eq!(nice_max(9.0), 10.0);
        assert_eq!(nice_max(0.3), 0.4);
    }

    #[test]
    fn labels_are_escaped() {
        let svg = line(
            &["<x>".into()],
            &[Series {
                name: "a&b",
                class: "s-a",
                values: vec![1.0],
            }],
            &|v| v.to_string(),
            "t",
        );
        assert!(svg.contains("&lt;x&gt;") && svg.contains("a&amp;b"));
        assert!(!svg.contains("<x>"));
    }
}
