//! Auto-generated HTML look-dev dashboard (`trail`) summarizing all upstream DAG step outputs & metrics.
use crate::dag::{Session, StepOutcome, StepSpec};
use serde_json::{Value, json};
use std::{fs, path::Path};

pub fn run(session: &mut Session, scene: &Path, step: &StepSpec) -> Result<StepOutcome, String> {
    let out_rel = step.args.get("out").and_then(Value::as_str).unwrap_or("trail.html");
    let title = step.args.get("title").and_then(Value::as_str).unwrap_or("Loft Tools — Pipeline Look-Dev Report");
    let out_path = session.resolve_out(out_rel);
    let out_dir = out_path.parent().unwrap_or(session.out_dir.as_path());

    let mut body = String::new();
    for o in &session.outcomes {
        body.push_str(&format!(
            "<section class='card'><div class='head'><h2>{} <span class='tag'>{}</span></h2><span class='st {}'>{} · {:.1} ms</span></div>",
            o.id, o.tool, o.status, o.status, o.elapsed_ms
        ));
        if let Some(msg) = &o.message {
            body.push_str(&format!("<p class='msg'>{msg}</p>"));
        }
        if !o.artifacts.is_empty() {
            body.push_str("<div class='media'>");
            for art in &o.artifacts {
                let rel = Path::new(art).strip_prefix(out_dir).unwrap_or(Path::new(art)).display().to_string();
                if rel.ends_with(".mp4") {
                    body.push_str(&format!("<figure><video controls autoplay loop muted playsinline src='{rel}'></video><figcaption>{rel}</figcaption></figure>"));
                } else if rel.ends_with(".png") || crate::render::is_webp(Path::new(art)) {
                    body.push_str(&format!("<figure><a href='{rel}'><img src='{rel}' /></a><figcaption>{rel}</figcaption></figure>"));
                }
            }
            body.push_str("</div>");
        }
        let metrics = serde_json::to_string_pretty(&o.metrics).unwrap_or_default();
        body.push_str(&format!("<details><summary>metrics</summary><pre>{metrics}</pre></details></section>"));
    }

    let html = format!(
        "<!doctype html><html><head><meta charset='utf-8'><title>{title}</title><style>\
        :root{{color-scheme:dark}}body{{margin:0;padding:24px 32px;background:#0c0f16;color:#e4e8f0;font-family:-apple-system,system-ui,sans-serif}}\
        h1{{margin:0 0 6px;font-size:22px}}.sub{{color:#8e9bb4;margin:0 0 24px;font-size:13px}}\
        .card{{background:#131826;border:1px solid #222b40;border-radius:12px;padding:16px 18px;margin-bottom:18px}}\
        .head{{display:flex;justify-content:space-between;align-items:baseline;gap:12px;margin-bottom:10px}}\
        .head h2{{margin:0;font-size:16px}}.tag{{font-size:11px;padding:2px 8px;border-radius:999px;background:#1d2740;color:#93c5fd;margin-left:6px}}\
        .st{{font-family:ui-monospace,Menlo,monospace;font-size:12px}}.st.ok{{color:#6ee7b7}}.st.fail{{color:#fca5a5}}.st.cached{{color:#fcd34d}}\
        .msg{{color:#fca5a5;margin:0 0 10px;font-size:13px}}.media{{display:grid;grid-template-columns:repeat(auto-fit,minmax(320px,1fr));gap:12px;margin-bottom:10px}}\
        figure{{margin:0;background:#090b10;border:1px solid #1e2638;border-radius:8px;overflow:hidden}}\
        figure img,figure video{{width:100%;display:block}}figcaption{{padding:6px 10px;font-size:11px;color:#94a0b8}}\
        pre{{background:#090b10;padding:10px;border-radius:8px;overflow:auto;font-size:11px;max-height:260px}}summary{{cursor:pointer;font-size:12px;color:#93c5fd}}\
        </style></head><body><h1>{title}</h1><p class='sub'>scene: <code>{}</code></p>{body}</body></html>",
        scene.display()
    );
    fs::write(&out_path, html).map_err(|e| format!("{}: {e}", out_path.display()))?;
    Ok(StepOutcome {
        id: step.id.clone(),
        tool: step.tool.clone(),
        status: "ok".into(),
        elapsed_ms: 0.0,
        artifacts: vec![out_path.display().to_string()],
        metrics: json!({ "steps_included": session.outcomes.len() }),
        message: None,
    })
}
