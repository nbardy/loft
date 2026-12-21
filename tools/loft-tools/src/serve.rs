//! Persistent zero-recompile hot-param GPU render server (`loft-tools serve`).
//! Keeps compiled wgpu pipelines hot in VRAM and serves 4-view sculpt sheets / stills / AOVs
//! over local HTTP in ~30-100 ms per live parameter nudge, with an automatic idle watchdog.

use crate::dag::{Session, StepSpec, Warnings, parse_omit_passes, resolve_omit_waves};
use crate::render;
use loft_passes::emit::Aov;
use serde_json::{Value, json};
use std::{
    io::{BufRead, BufReader, Read, Write},
    net::{TcpListener, TcpStream},
    path::Path,
    time::{Duration, Instant},
};

fn write_json(stream: &mut TcpStream, status: &str, body: &Value) {
    let payload = body.to_string();
    let resp = format!(
        "HTTP/1.1 {status}\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{payload}",
        payload.len()
    );
    let _ = stream.write_all(resp.as_bytes());
    let _ = stream.flush();
}

fn write_bytes(stream: &mut TcpStream, status: &str, bytes: &[u8]) {
    let head = format!(
        "HTTP/1.1 {status}\r\nContent-Type: application/octet-stream\r\nContent-Length: {}\r\nConnection: close\r\n\r\n",
        bytes.len()
    );
    let _ = stream.write_all(head.as_bytes());
    let _ = stream.write_all(bytes);
    let _ = stream.flush();
}

fn read_request(stream: &mut TcpStream) -> Result<(String, String, Option<String>, Vec<u8>), String> {
    stream.set_read_timeout(Some(Duration::from_secs(10))).map_err(|e| e.to_string())?;
    let mut reader = BufReader::new(stream.try_clone().map_err(|e| e.to_string())?);
    let mut first = String::new();
    reader.read_line(&mut first).map_err(|e| e.to_string())?;
    let mut parts = first.split_whitespace();
    let method = parts.next().unwrap_or("").to_owned();
    let path = parts.next().unwrap_or("").to_owned();
    let mut content_len = 0usize;
    let mut content_type: Option<String> = None;
    loop {
        let mut line = String::new();
        let n = reader.read_line(&mut line).map_err(|e| e.to_string())?;
        if n == 0 || line == "\r\n" || line == "\n" { break; }
        if let Some((k, v)) = line.split_once(':') {
            if k.trim().eq_ignore_ascii_case("content-length") {
                content_len = v.trim().parse().unwrap_or(0);
            } else if k.trim().eq_ignore_ascii_case("content-type") {
                let ct = v.split(';').next().unwrap_or("").trim();
                if !ct.is_empty() {
                    content_type = Some(ct.to_owned());
                }
            }
        }
    }
    let mut body = vec![0u8; content_len];
    if content_len > 0 {
        reader.read_exact(&mut body).map_err(|e| e.to_string())?;
    }
    Ok((method, path, content_type, body))
}

fn decode_query_component(s: &str) -> String {
    let bytes = s.as_bytes();
    let mut out = Vec::with_capacity(bytes.len());
    let mut i = 0;
    while i < bytes.len() {
        if bytes[i] == b'+' {
            out.push(b' ');
            i += 1;
        } else if bytes[i] == b'%' && i + 2 < bytes.len() {
            if let Ok(hex) = std::str::from_utf8(&bytes[i + 1..i + 3])
                && let Ok(byte) = u8::from_str_radix(hex, 16)
            {
                out.push(byte);
                i += 3;
                continue;
            }
            out.push(bytes[i]);
            i += 1;
        } else {
            out.push(bytes[i]);
            i += 1;
        }
    }
    String::from_utf8_lossy(&out).into_owned()
}

fn query_param(query: &str, key: &str) -> Option<String> {
    for pair in query.split('&') {
        if pair.is_empty() { continue; }
        let (k, v) = pair.split_once('=').unwrap_or((pair, ""));
        if decode_query_component(k) == key {
            return Some(decode_query_component(v));
        }
    }
    None
}

fn parse_size_str(s: &str) -> Result<(u32, u32), String> {
    let (w, h) = s.split_once('x').ok_or_else(|| format!("size `{s}` must be WxH"))?;
    let w = w.parse::<u32>().map_err(|_| format!("invalid width `{w}`"))?;
    let h = h.parse::<u32>().map_err(|_| format!("invalid height `{h}`"))?;
    Ok((w.max(64), h.max(64)))
}

fn upload_table(session: &mut Session, scene: &Path, args: &Value) -> Result<(String, u64, usize, usize), String> {
    let table = args.get("table").and_then(Value::as_str).ok_or("table upload requires `table` name")?;
    let offset = args.get("offset").and_then(Value::as_u64).unwrap_or(0);
    let replace = args.get("replace").map(|v| v.as_bool().ok_or("`replace` must be a boolean")).transpose()?.unwrap_or(false);
    let src = args.get("words").or_else(|| args.get("rows")).ok_or("table upload requires `words` or `rows` array")?;
    let bytes = render::pack_table_rows(src)?;
    if replace {
        if args.get("offset").is_some_and(|v| v.as_u64() != Some(0)) {
            return Err("table replacement requires offset 0".into());
        }
        let (n_bytes, instances) = render::replace_table_bytes(session, scene, table, bytes)?;
        return Ok((table.to_owned(), 0, n_bytes, instances));
    }
    let n_bytes = bytes.len();
    let instances = session.write_table_all(scene, table, offset, &bytes)?;
    Ok((table.to_owned(), offset, n_bytes, instances))
}

fn upload_table_binary(
    session: &mut Session,
    scene: &Path,
    query: &str,
    body: Vec<u8>,
) -> Result<(String, u64, usize, usize), String> {
    let table = query_param(query, "table")
        .filter(|s| !s.is_empty())
        .ok_or("binary POST /table requires `?table=NAME` query parameter")?;
    let offset = match query_param(query, "offset_bytes").or_else(|| query_param(query, "offset")) {
        Some(s) => s.parse::<u64>().map_err(|_| format!("invalid offset_bytes `{s}`"))?,
        None => 0,
    };
    let replace = match query_param(query, "replace").as_deref() {
        Some("1" | "true" | "yes") => true,
        Some("0" | "false" | "no") | None => false,
        Some(other) => return Err(format!("invalid replace `{other}`")),
    };
    if !offset.is_multiple_of(4) || !(body.len() as u64).is_multiple_of(4) {
        return Err("binary table upload offset_bytes and body length must be multiples of 4".into());
    }
    if replace {
        if offset != 0 {
            return Err("table replacement requires offset_bytes=0".into());
        }
        let (n_bytes, instances) = render::replace_table_bytes(session, scene, &table, body)?;
        return Ok((table, 0, n_bytes, instances));
    }
    let n_bytes = body.len();
    let instances = session.write_table_all(scene, &table, offset, &body)?;
    Ok((table, offset, n_bytes, instances))
}

fn dump_table(session: &mut Session, scene: &Path, args: &Value) -> Result<(String, bool, Vec<u8>, Vec<f32>), String> {
    let table = args.get("table").and_then(Value::as_str).ok_or("table dump requires `table` name")?;
    let format = args.get("format").and_then(Value::as_str).unwrap_or("json");
    let raw = match format {
        "json" => false,
        "raw" | "bytes" | "f32" | "bin" => true,
        other => return Err(format!("unknown dump format `{other}` (expected: json, raw, bytes, f32)")),
    };
    if let Some(t_val) = args.get("t").and_then(Value::as_f64) {
        let loaded = session
            .loaded_for(scene)
            .ok_or_else(|| format!("no loaded instance for `{}`", scene.display()))?;
        if let Some(live_obj) = args.get("live").and_then(Value::as_object) {
            let live: Vec<(String, f32)> = live_obj
                .iter()
                .filter_map(|(k, v)| v.as_f64().map(|n| (k.clone(), n as f32)))
                .collect();
            let entry = session.compile(scene, &[], Aov::Beauty)?;
            let mut warnings = Warnings::default();
            for (word, value) in warnings.live_words(&entry, &live)? {
                loaded.set_param_word(word, value)?;
            }
        }
        let skip_render = args.get("skip_render").and_then(Value::as_bool).unwrap_or(false);
        let omit_passes = parse_omit_passes(args.get("omit_pass"))?;
        let omit_waves = resolve_omit_waves(loaded.pass_waves(), skip_render, &omit_passes)?;
        let gpu = session.gpu()?;
        if omit_waves.is_empty() {
            loaded.try_frame_samples(gpu, t_val as f32, 1)?;
        } else {
            loaded.try_frame_omitting(gpu, t_val as f32, 1, &omit_waves)?;
        }
    }
    if raw {
        let bytes = session.read_table_bytes(scene, table)?;
        Ok((table.to_owned(), true, bytes, Vec::new()))
    } else {
        let values = session.read_table_f32(scene, table)?;
        if values.iter().any(|v| !v.is_finite()) {
            return Err(format!("table `{table}` contains non-finite f32 words; request `format: \"raw\"`"));
        }
        Ok((table.to_owned(), false, Vec::new(), values))
    }
}

pub fn run(scene: &Path, out_dir: &Path, port: u16, warm_size: &str, idle_secs: u64) -> Result<(), String> {
    let mut session = Session::new(out_dir.to_path_buf())?;
    let size = parse_size_str(warm_size)?;
    let t0 = Instant::now();
    session.load(scene, &[], Aov::Beauty, size)?;
    let compile_ms = (t0.elapsed().as_secs_f64() * 1e3 * 10.0).round() / 10.0;

    let listener = TcpListener::bind(("127.0.0.1", port)).map_err(|e| format!("bind 127.0.0.1:{port}: {e}"))?;
    listener.set_nonblocking(true).map_err(|e| e.to_string())?;
    println!("{}", json!({
        "ready": true, "port": port, "scene": scene.display().to_string(),
        "warm_size": [size.0, size.1], "compile_ms": compile_ms, "idle_timeout_s": idle_secs
    }));
    let _ = std::io::stdout().flush();

    let mut last_active = Instant::now();
    let mut req_id = 0u64;
    loop {
        if last_active.elapsed() >= Duration::from_secs(idle_secs) {
            eprintln!("loft-tools serve: idle timeout ({idle_secs}s), releasing GPU.");
            break;
        }
        match listener.accept() {
            Ok((mut stream, _)) => {
                // On macOS, accepted sockets can inherit O_NONBLOCK from a non-blocking listener;
                // force blocking mode + read timeout so bodyless POST /quit or /reload never flakes.
                let _ = stream.set_nonblocking(false);
                let _ = stream.set_read_timeout(Some(Duration::from_secs(10)));
                last_active = Instant::now();
                let Ok((method, path, content_type, body)) = read_request(&mut stream) else {
                    write_json(&mut stream, "400 Bad Request", &json!({ "error": "malformed request" }));
                    continue;
                };
                let (route, query) = path.split_once('?').unwrap_or((path.as_str(), ""));
                match (method.as_str(), route) {
                    ("GET", "/health") => write_json(&mut stream, "200 OK", &json!({ "ok": true, "scene": scene.display().to_string() })),
                    ("GET", "/tables") => write_json(&mut stream, "200 OK", &json!({ "tables": session.table_names(scene) })),
                    ("GET", "/passes") => {
                        let passes: Vec<Value> = session
                            .pass_waves(scene)
                            .into_iter()
                            .map(|(name, wave, is_render)| json!({ "name": name, "wave": wave, "is_render": is_render }))
                            .collect();
                        write_json(&mut stream, "200 OK", &json!({ "passes": passes }));
                    }
                    ("POST", "/dump") => {
                        let tr = Instant::now();
                        let args: Value = match serde_json::from_slice(&body) {
                            Ok(v) => v,
                            Err(e) => {
                                write_json(&mut stream, "400 Bad Request", &json!({ "error": format!("invalid json: {e}") }));
                                continue;
                            }
                        };
                        match dump_table(&mut session, scene, &args) {
                            Ok((_, true, bytes, _)) => write_bytes(&mut stream, "200 OK", &bytes),
                            Ok((table, false, _, values)) => write_json(&mut stream, "200 OK", &json!({
                                "ok": true, "table": table, "count": values.len(), "values": values,
                                "elapsed_ms": (tr.elapsed().as_secs_f64() * 1e3 * 10.0).round() / 10.0
                            })),
                            Err(e) => write_json(&mut stream, "400 Bad Request", &json!({ "error": e })),
                        }
                    }
                    ("POST", "/quit") => {
                        write_json(&mut stream, "200 OK", &json!({ "quit": true }));
                        break;
                    }
                    ("POST", "/table") => {
                        let tr = Instant::now();
                        let is_binary = content_type
                            .as_deref()
                            .is_some_and(|ct| ct.eq_ignore_ascii_case("application/octet-stream"))
                            || query_param(query, "format")
                                .as_deref()
                                .is_some_and(|f| matches!(f, "raw" | "bin" | "bytes" | "f32"));
                        if is_binary {
                            match upload_table_binary(&mut session, scene, query, body) {
                                Ok((table, offset, n_bytes, instances)) => write_json(&mut stream, "200 OK", &json!({
                                    "ok": true, "table": table, "offset": offset, "bytes": n_bytes,
                                    "instances": instances, "binary": true,
                                    "elapsed_ms": (tr.elapsed().as_secs_f64() * 1e3 * 10.0).round() / 10.0
                                })),
                                Err(e) => write_json(&mut stream, "400 Bad Request", &json!({ "error": e })),
                            }
                        } else {
                            let args: Value = match serde_json::from_slice(&body) {
                                Ok(v) => v,
                                Err(e) => {
                                    write_json(&mut stream, "400 Bad Request", &json!({ "error": format!("invalid json: {e}") }));
                                    continue;
                                }
                            };
                            match upload_table(&mut session, scene, &args) {
                                Ok((table, offset, n_bytes, instances)) => write_json(&mut stream, "200 OK", &json!({
                                    "ok": true, "table": table, "offset": offset, "bytes": n_bytes,
                                    "instances": instances,
                                    "elapsed_ms": (tr.elapsed().as_secs_f64() * 1e3 * 10.0).round() / 10.0
                                })),
                                Err(e) => write_json(&mut stream, "400 Bad Request", &json!({ "error": e })),
                            }
                        }
                    }
                    ("POST", "/pick") => {
                        let tr = Instant::now();
                        let args: Value = match serde_json::from_slice(&body) {
                            Ok(v) => v,
                            Err(e) => {
                                write_json(&mut stream, "400 Bad Request", &json!({ "error": format!("invalid json: {e}") }));
                                continue;
                            }
                        };
                        match render::run_pick(&mut session, scene, &args, size) {
                            Ok(mut res) => {
                                if let Some(obj) = res.as_object_mut() {
                                    obj.insert("elapsed_ms".into(), json!((tr.elapsed().as_secs_f64() * 1e3 * 10.0).round() / 10.0));
                                }
                                write_json(&mut stream, "200 OK", &res);
                            }
                            Err(e) => write_json(&mut stream, "500 Internal Server Error", &json!({ "error": e })),
                        }
                    }
                    ("POST", "/reload") => {
                        let tr = Instant::now();
                        let eager_normal = query_param(query, "normal")
                            .as_deref()
                            .is_some_and(|v| matches!(v, "1" | "true"));
                        session.invalidate_scene(scene);
                        let res = session.load(scene, &[], Aov::Beauty, size).and_then(|_| {
                            if eager_normal {
                                session.load(scene, &[], Aov::Normal, size).map(|_| ())
                            } else {
                                Ok(())
                            }
                        });
                        match res {
                            Ok(()) => write_json(&mut stream, "200 OK", &json!({
                                "reloaded": true,
                                "normal_loaded": eager_normal,
                                "elapsed_ms": (tr.elapsed().as_secs_f64() * 1e3 * 10.0).round() / 10.0
                            })),
                            Err(e) => write_json(&mut stream, "500 Internal Server Error", &json!({ "error": e })),
                        }
                    }
                    ("POST", "/render") | ("POST", "/clip") => {
                        req_id += 1;
                        let tr = Instant::now();
                        let args: Value = match serde_json::from_slice(&body) {
                            Ok(v) => v,
                            Err(e) => {
                                write_json(&mut stream, "400 Bad Request", &json!({ "error": format!("invalid json: {e}") }));
                                continue;
                            }
                        };
                        let tool = if route == "/clip" { "clip" } else { "render" };
                        let step = StepSpec {
                            id: format!("srv_{req_id}"), tool: tool.into(), scene: None,
                            after: vec![], gate: false, cache: false, args,
                        };
                        let res = if tool == "clip" {
                            render::run_clip(&mut session, scene, &step)
                        } else {
                            render::run_render(&mut session, scene, &step)
                        };
                        match res {
                            Ok(mut out) => {
                                out.elapsed_ms = (tr.elapsed().as_secs_f64() * 1e3 * 10.0).round() / 10.0;
                                write_json(&mut stream, "200 OK", &json!(out));
                            }
                            Err(e) => write_json(&mut stream, "500 Internal Server Error", &json!({ "error": e })),
                        }
                    }
                    _ => write_json(&mut stream, "404 Not Found", &json!({ "error": format!("unknown route {method} {path}") })),
                }
            }
            Err(e) if e.kind() == std::io::ErrorKind::WouldBlock => {
                std::thread::sleep(Duration::from_millis(8));
            }
            Err(e) => return Err(format!("accept: {e}")),
        }
    }
    Ok(())
}
