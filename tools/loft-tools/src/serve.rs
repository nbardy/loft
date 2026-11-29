//! Persistent zero-recompile hot-param GPU render server (`loft-tools serve`).
//! Keeps compiled wgpu pipelines hot in VRAM and serves 4-view sculpt sheets / stills / AOVs
//! over local HTTP in ~30-100 ms per live parameter nudge, with an automatic idle watchdog.

use crate::dag::{Session, StepSpec};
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

fn read_request(stream: &mut TcpStream) -> Result<(String, String, Vec<u8>), String> {
    stream.set_read_timeout(Some(Duration::from_secs(10))).map_err(|e| e.to_string())?;
    let mut reader = BufReader::new(stream.try_clone().map_err(|e| e.to_string())?);
    let mut first = String::new();
    reader.read_line(&mut first).map_err(|e| e.to_string())?;
    let mut parts = first.split_whitespace();
    let method = parts.next().unwrap_or("").to_owned();
    let path = parts.next().unwrap_or("").to_owned();
    let mut content_len = 0usize;
    loop {
        let mut line = String::new();
        let n = reader.read_line(&mut line).map_err(|e| e.to_string())?;
        if n == 0 || line == "\r\n" || line == "\n" { break; }
        if let Some((k, v)) = line.split_once(':') && k.trim().eq_ignore_ascii_case("content-length") {
            content_len = v.trim().parse().unwrap_or(0);
        }
    }
    let mut body = vec![0u8; content_len];
    if content_len > 0 {
        reader.read_exact(&mut body).map_err(|e| e.to_string())?;
    }
    Ok((method, path, body))
}

fn parse_size_str(s: &str) -> Result<(u32, u32), String> {
    let (w, h) = s.split_once('x').ok_or_else(|| format!("size `{s}` must be WxH"))?;
    let w = w.parse::<u32>().map_err(|_| format!("invalid width `{w}`"))?;
    let h = h.parse::<u32>().map_err(|_| format!("invalid height `{h}`"))?;
    Ok((w.max(64), h.max(64)))
}

fn push_word(dst: &mut Vec<u8>, v: &Value) -> Result<(), String> {
    if let Some(f) = v.as_f64() {
        dst.extend_from_slice(&(f as f32).to_le_bytes());
        return Ok(());
    }
    if let Some(obj) = v.as_object() {
        if let Some(u) = obj.get("u32").and_then(Value::as_u64) {
            let n = u32::try_from(u).map_err(|_| format!("u32 out of range: {u}"))?;
            dst.extend_from_slice(&n.to_le_bytes());
            return Ok(());
        }
        if let Some(i) = obj.get("i32").and_then(Value::as_i64) {
            let n = i32::try_from(i).map_err(|_| format!("i32 out of range: {i}"))?;
            dst.extend_from_slice(&n.to_le_bytes());
            return Ok(());
        }
    }
    Err(format!("unsupported table word `{v}` (expected number, {{\"u32\": n}}, or {{\"i32\": n}})"))
}

fn parse_table_bytes(args: &Value) -> Result<(String, u64, Vec<u8>), String> {
    let table = args.get("table").and_then(Value::as_str).ok_or("table upload requires `table` name")?.to_owned();
    let offset = args.get("offset").and_then(Value::as_u64).unwrap_or(0);
    let mut bytes = Vec::new();
    if let Some(words) = args.get("words").and_then(Value::as_array) {
        bytes.reserve(words.len() * 4);
        for w in words { push_word(&mut bytes, w)?; }
    } else if let Some(rows) = args.get("rows").and_then(Value::as_array) {
        for row in rows {
            let arr = row.as_array().ok_or("each item in `rows` must be an array of words")?;
            for w in arr { push_word(&mut bytes, w)?; }
        }
    } else {
        return Err("table upload requires `words` or `rows` array".into());
    }
    Ok((table, offset, bytes))
}

pub fn run(scene: &Path, out_dir: &Path, port: u16, warm_size: &str, idle_secs: u64) -> Result<(), String> {
    let mut session = Session::new(out_dir.to_path_buf())?;
    let size = parse_size_str(warm_size)?;
    let t0 = Instant::now();
    session.load(scene, &[], Aov::Beauty, size)?;
    session.load(scene, &[], Aov::Normal, size)?;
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
                last_active = Instant::now();
                let Ok((method, path, body)) = read_request(&mut stream) else {
                    write_json(&mut stream, "400 Bad Request", &json!({ "error": "malformed request" }));
                    continue;
                };
                match (method.as_str(), path.as_str()) {
                    ("GET", "/health") => write_json(&mut stream, "200 OK", &json!({ "ok": true, "scene": scene.display().to_string() })),
                    ("GET", "/tables") => write_json(&mut stream, "200 OK", &json!({ "tables": session.table_names(scene) })),
                    ("POST", "/quit") => {
                        write_json(&mut stream, "200 OK", &json!({ "quit": true }));
                        break;
                    }
                    ("POST", "/table") => {
                        let tr = Instant::now();
                        let args: Value = match serde_json::from_slice(&body) {
                            Ok(v) => v,
                            Err(e) => {
                                write_json(&mut stream, "400 Bad Request", &json!({ "error": format!("invalid json: {e}") }));
                                continue;
                            }
                        };
                        match parse_table_bytes(&args).and_then(|(table, offset, bytes)| {
                            let n_bytes = bytes.len();
                            let instances = session.write_table_all(scene, &table, offset, &bytes)?;
                            Ok((table, offset, n_bytes, instances))
                        }) {
                            Ok((table, offset, n_bytes, instances)) => write_json(&mut stream, "200 OK", &json!({
                                "ok": true, "table": table, "offset": offset, "bytes": n_bytes,
                                "instances": instances, "elapsed_ms": (tr.elapsed().as_secs_f64() * 1e3 * 10.0).round() / 10.0
                            })),
                            Err(e) => write_json(&mut stream, "400 Bad Request", &json!({ "error": e })),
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
                        session.invalidate_scene(scene);
                        match session.load(scene, &[], Aov::Beauty, size).and_then(|_| session.load(scene, &[], Aov::Normal, size)) {
                            Ok(_) => write_json(&mut stream, "200 OK", &json!({ "reloaded": true, "elapsed_ms": (tr.elapsed().as_secs_f64() * 1e3 * 10.0).round() / 10.0 })),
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
                        let tool = if path == "/clip" { "clip" } else { "render" };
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
