//! Token-budgeted `loft spec [TOPIC] [--json] [--tokens]` plus backward-compatible
//! `loft context` / `loft docs` aliases and live `stdlib/` public signature catalog.
use crate::budget::Failure;
use loft_ir::Sources;
use loft_parse::{ast::{Item, Module}, lex::{Kind, Lex, scan}};
use serde_json::{Value, json};
use std::{fmt::Write as _, fs, path::{Path, PathBuf}};

const SPEC_BUDGET: usize = 1000;
const SPEC_USAGE: &str = "usage: loft spec [core|schedule|lighting|sdf|materials|audio|neural|cli|list] [--json] [--tokens]";
const USAGE: &str = "usage: loft spec [TOPIC] [--json] [--tokens]\n       loft context [--section core|bandlimit|pbr|engines|styles|passes|geometry|sculpt|cull|motion|all] [--guide TOPIC]\n       loft docs [TOPIC]  List spec cards or read one. Try loft spec or loft spec schedule.";

const SPEC_CARDS: &[(&str, &str, &str)] = &[
    ("core", "Core syntax, orbit/t=0 camera, 4 Lipschitz rules, Execution v4, router & exit codes", include_str!("../../../docs/spec_cards/core.md")),
    ("schedule", "Schedule algebra, loops, triggers, capability tiers, determinism & WGSL ABI", include_str!("../../../docs/spec_cards/schedule.md")),
    ("lighting", "Direct light, shadows, GI/radiance cascades, sky, atmosphere & film", include_str!("../../../docs/spec_cards/lighting.md")),
    ("sdf", "Kinds, unified shape(q,n), SDF primitives, volumes, Lipschitz & L1 spatial checks", include_str!("../../../docs/spec_cards/sdf.md")),
    ("materials", "Composable BSDF lobes, OpenPBR, Continuum PBR, noise, AA & importers", include_str!("../../../docs/spec_cards/materials.md")),
    ("audio", "Deterministic audio bus, modal synthesis, spatial listen & 3D FDTD", include_str!("../../../docs/spec_cards/audio.md")),
    ("neural", "In-shader neural schedules, slabbed weights, ReadbackRing & ML interop", include_str!("../../../docs/spec_cards/neural.md")),
    ("cli", "CLI commands, flags, build targets, check --json schema & exit codes", include_str!("../../../docs/spec_cards/cli.md")),
];

pub(crate) fn approx_tokens(text: &str) -> usize { ((text.len() as f64) / 3.8).ceil() as usize }

fn card_json(name: &str, summary: &str, body: &str, include_content: bool) -> Value {
    let tokens = approx_tokens(body);
    let mut v = json!({ "topic": name, "summary": summary, "bytes": body.len(), "tokens": tokens, "within_budget": tokens <= SPEC_BUDGET });
    if include_content { v["content"] = json!(body); }
    v
}

fn resolve_card(topic: &str) -> Option<(&'static str, &'static str, &'static str)> {
    let key = match topic {
        "quickstart" | "consumer" => "core",
        "engines" | "web" | "passes" => "schedule",
        "studies" | "bandlimit" | "aa" | "moire" | "continuum" | "micro" | "textures" | "bsdf"
        | "continuum-pbr-craft" | "multi-scale-material-study" => "materials",
        "sdf-character-craft" | "geometry" | "sculpt" => "sdf",
        "audio-sound-direction" | "physical-3d-audio-craft" | "volcanic-acoustics" => "audio",
        "visual-studies" | "game-view-study" | "motion-craft" => "cli",
        other => other,
    };
    SPEC_CARDS.iter().copied().find(|(k, _, _)| *k == key)
}

pub(crate) fn run_spec(args: &[String]) -> Result<(), Failure> {
    let (mut as_json, mut show_tokens, mut topic) = (false, false, None);
    for arg in args {
        match arg.as_str() {
            "--json" => as_json = true,
            "--tokens" => show_tokens = true,
            "--help" | "-h" | "list" => topic = Some("list"),
            s if s.starts_with('-') || topic.is_some() => return Err(Failure::Usage(SPEC_USAGE.into())),
            s => topic = Some(s),
        }
    }
    if topic == Some("list") || (show_tokens && topic.is_none()) {
        if as_json {
            let cards: Vec<_> = SPEC_CARDS.iter().map(|&(n, s, b)| card_json(n, s, b, false)).collect();
            let all_ok = SPEC_CARDS.iter().all(|&(_, _, b)| approx_tokens(b) <= SPEC_BUDGET);
            println!("{}", serde_json::to_string_pretty(&json!({ "budget_tokens": SPEC_BUDGET, "all_within_budget": all_ok, "cards": cards }))
                .map_err(|e| Failure::Usage(e.to_string()))?);
        } else {
            println!("{SPEC_USAGE}\n");
            for &(name, summary, body) in SPEC_CARDS {
                let tok = approx_tokens(body);
                if show_tokens { println!("  {name:<12} {:>5} B  {tok:>4} tok  (<= {SPEC_BUDGET}: {})  {summary}", body.len(), tok <= SPEC_BUDGET); }
                else { println!("  {name:<12} ({tok:>3} tok)  {summary}"); }
            }
        }
        return Ok(());
    }
    let req = topic.unwrap_or("core");
    let (name, summary, body) = resolve_card(req).ok_or_else(|| {
        Failure::Usage(format!("unknown spec topic {req:?}; expected core|schedule|lighting|sdf|materials|audio|neural|cli|list"))
    })?;
    if as_json {
        println!("{}", serde_json::to_string_pretty(&card_json(name, summary, body, !show_tokens)).map_err(|e| Failure::Usage(e.to_string()))?);
    } else if show_tokens {
        let tok = approx_tokens(body);
        println!("{name}: {} bytes, {tok} tokens (<= {SPEC_BUDGET}: {})", body.len(), tok <= SPEC_BUDGET);
    } else {
        print!("{body}");
    }
    Ok(())
}

enum Section { All, Core, Bandlimit, Engines, Motion, Styles, Passes, Pbr, Geometry, Sculpt, Cull }
enum Command { Section(Section), Guide(&'static str), GuideList }

impl Command {
    fn guide(topic: &str) -> Result<Self, Failure> {
        if matches!(topic, "list" | "--help" | "-h") { return Ok(Self::GuideList); }
        resolve_card(topic).map(|(_, _, b)| Self::Guide(b))
            .ok_or_else(|| Failure::Usage(format!("Unknown Loft topic {topic:?}. Run `loft spec list` or `loft docs`.")))
    }

    fn parse(args: &[String]) -> Result<Self, Failure> {
        Ok(match args {
            [] => Self::Section(Section::Core),
            [f, v] if f == "--section" => Self::Section(match v.as_str() {
                "all" => Section::All, "core" => Section::Core, "bandlimit" => Section::Bandlimit,
                "engines" => Section::Engines, "motion" => Section::Motion, "styles" => Section::Styles,
                "passes" => Section::Passes, "pbr" => Section::Pbr, "geometry" => Section::Geometry,
                "sculpt" => Section::Sculpt, "cull" => Section::Cull,
                _ => return Err(Failure::Usage(USAGE.into())),
            }),
            [f, v] if f == "--guide" => Self::guide(v)?,
            [f] if matches!(f.as_str(), "--help" | "-h") => Self::GuideList,
            _ => return Err(Failure::Usage(USAGE.into())),
        })
    }
}

impl Section {
    fn includes(&self, path: &Path, item: &Item) -> bool {
        let g = |dir: &str| path.starts_with(dir);
        match self {
            Self::All => true,
            Self::Core => path == Path::new("core.loft"),
            Self::Bandlimit => matches!(path.to_str(), Some("textures/bandlimit_lod.loft" | "textures/micro_filter.loft" | "materials/continuum.loft")),
            Self::Engines => g("engines") || g("render") || g("schedules") || g("integrators"),
            Self::Motion => g("motion") || matches!(path.to_str(), Some("engines/act.loft" | "engines/roam.loft")),
            Self::Styles => g("styles") || g("materials") || g("post") || g("noise"),
            Self::Passes => matches!(item, Item::Schedule(_) | Item::Kernel(_)),
            Self::Pbr => path == Path::new("engines/raster_pbr.loft") || g("lighting") || g("materials") || g("noise") || g("textures"),
            Self::Geometry => g("geometry") || g("mesh") || g("foliage") || g("sdf"),
            Self::Sculpt => g("sculpt") || g("field"),
            Self::Cull => g("cull") || path == Path::new("engines/raster_pbr.loft"),
        }
    }

    fn includes_wgsl(&self, rel: &Path) -> bool {
        let g = |dir: &str| rel.starts_with(dir);
        match self {
            Self::All | Self::Passes => true,
            Self::Core => g("core"),
            Self::Bandlimit => g("textures") || g("materials"),
            Self::Engines => g("engines") || g("render") || g("schedules") || g("integrators"),
            Self::Motion => g("motion"),
            Self::Styles => g("styles") || g("materials") || g("post") || g("noise"),
            Self::Pbr => g("lighting") || g("materials") || g("noise") || g("textures"),
            Self::Geometry => g("geometry") || g("mesh") || g("foliage") || g("sdf"),
            Self::Sculpt => g("sculpt") || g("field"),
            Self::Cull => g("cull"),
        }
    }
}

fn find_stdlib_root(cwd: &Path) -> Option<PathBuf> {
    loft_passes::source::workspace_root(cwd).or_else(|| {
        std::env::current_exe().ok().and_then(|exe| {
            fs::canonicalize(&exe).unwrap_or(exe).ancestors().find(|d| d.join("stdlib/core.loft").is_file()).map(Path::to_path_buf)
        })
    }).or_else(|| {
        let r = Path::new(env!("CARGO_MANIFEST_DIR")).join("../..");
        r.join("stdlib/core.loft").is_file().then_some(r)
    })
}

pub(crate) fn run(args: &[String]) -> Result<(), Failure> {
    let cmd = match args {
        [c, tail @ ..] if c == "context" => Command::parse(tail)?,
        [c] if c == "docs" => Command::GuideList,
        [c, topic] if c == "docs" => Command::guide(topic)?,
        _ => return Err(Failure::Usage(USAGE.into())),
    };
    match cmd {
        Command::GuideList => {
            println!("{USAGE}\n\nSpec cards (loft spec TOPIC, loft docs TOPIC, or loft context --guide TOPIC):");
            for &(name, summary, body) in SPEC_CARDS { println!("  {name:<12} ({:>3} tok)  {summary}", approx_tokens(body)); }
            Ok(())
        }
        Command::Guide(body) => { print!("{body}"); Ok(()) }
        Command::Section(section) => {
            let cwd = std::env::current_dir().map_err(|e| Failure::Usage(e.to_string()))?;
            let mut out = String::new();
            if matches!(section, Section::All | Section::Core) {
                writeln!(out, "{}\n", SPEC_CARDS[0].2.trim_end()).unwrap();
                core(&mut out);
            }
            let Some(root) = find_stdlib_root(&cwd) else {
                if matches!(section, Section::Core) {
                    println!("{out}Public signatures unavailable because Loft could not find stdlib/. Run `loft spec list` for embedded spec cards.");
                    return Ok(());
                }
                return Err(Failure::Usage("cannot find the Loft workspace and its stdlib/".into()));
            };
            if matches!(section, Section::All | Section::Passes) { writeln!(out, "Raster passes: {}\n", loft_passes::GPU_ORDER.join(" ")).unwrap(); }
            out.push_str("## Public signatures\n\n");
            let stdlib_dir = root.join("stdlib");
            catalog(&mut out, &stdlib_dir, &section)?;
            wgsl_catalog(&mut out, &stdlib_dir, &section)?;
            if matches!(section, Section::Core) {
                out.push_str("## Explore spec cards & stdlib (on demand)\n\n\
                    - Token-budgeted spec cards: `loft spec [core|schedule|lighting|sdf|materials|audio|neural|cli] [--json] [--tokens]`\n\
                    - Scoped stdlib signatures: `loft context --section bandlimit|pbr|engines|styles|passes|geometry|sculpt|cull|motion|all`\n\
                    - Fork any stdlib module locally: `loft fork engines/realtime my_engine.loft`\n");
            }
            print!("{out}");
            Ok(())
        }
    }
}

fn core(out: &mut String) {
    use loft_passes::check::{MAP_OPS, builtin_names, builtin_types};
    let names: Vec<_> = builtin_names().filter(|n| !n.starts_with("loft_")).collect();
    let types: Vec<_> = builtin_types().chain(loft_parse::TYPE_ALIASES.iter().map(|&(s, _)| s)).collect();
    writeln!(out, "## Compiler vocabulary\n\nBuiltins (always in scope, never imported): {}\nTypes: {}\nUnits: {}\nMap stages: {}\n",
        names.join(" "), types.join(" "), loft_parse::UNIT_SYMBOLS.join(" "), MAP_OPS.join(" ")).unwrap();
}

fn catalog(out: &mut String, library: &Path, section: &Section) -> Result<(), Failure> {
    let mut paths = Vec::new();
    files_with_ext(library, "loft", &mut paths).map_err(|e| Failure::Usage(format!("{}: {e}", library.display())))?;
    paths.sort();
    for path in paths {
        let rel = path.strip_prefix(library).expect("walked under stdlib");
        let name = rel.with_extension("").components().map(|c| c.as_os_str().to_string_lossy().into_owned()).collect::<Vec<_>>().join("::");
        let source = fs::read_to_string(&path).map_err(|e| Failure::Usage(format!("{}: {e}", path.display())))?;
        let mut sources = Sources::default();
        let file = sources.add(format!("stdlib::{name}"), source);
        let text = &sources.files[usize::from(file)].1;
        let report = |d: loft_ir::Diag| Failure::Compile(d.render(&sources));
        let ast = loft_parse::parse(file, text, &mut 0).map_err(report)?;
        let items: Vec<_> = ast.items.iter().filter(|it| section.includes(rel, it) && it.declarations().first().is_some_and(|n| ast.public.contains(&n.span))).collect();
        if items.is_empty() { continue; }
        let mut tokens = Vec::new();
        scan(file, text, |t| tokens.push(t)).map_err(report)?;
        writeln!(out, "stdlib::{name}").unwrap();
        for item in items { signature(out, &ast, item, &tokens); out.push('\n'); }
        out.push('\n');
    }
    Ok(())
}

fn wgsl_catalog(out: &mut String, library: &Path, section: &Section) -> Result<(), Failure> {
    let mut paths = Vec::new();
    files_with_ext(library, "wgsl", &mut paths).map_err(|e| Failure::Usage(format!("{}: {e}", library.display())))?;
    paths.sort();
    let mut wrote_header = false;
    for path in paths {
        let rel = path.strip_prefix(library).expect("walked under stdlib");
        if !section.includes_wgsl(rel) { continue; }
        let source = fs::read_to_string(&path).map_err(|e| Failure::Usage(format!("{}: {e}", path.display())))?;
        if loft_passes::legacy_holes::has_holes(&source) || source.contains("//@import") { continue; }
        let Ok(reflected) = loft_passes::naga_reflect::reflect_wgsl_summary(&source, loft_ir::GpuFeatures::all()) else { continue };
        let lines = loft_passes::naga_reflect::format_summary_lines(&reflected);
        if lines.is_empty() { continue; }
        if !wrote_header {
            out.push_str("## WGSL stdlib signatures\n\n");
            wrote_header = true;
        }
        writeln!(out, "stdlib/{}", rel.display()).unwrap();
        for line in lines {
            writeln!(out, "  {line}").unwrap();
        }
        out.push('\n');
    }
    Ok(())
}

fn files_with_ext(dir: &Path, ext: &str, paths: &mut Vec<PathBuf>) -> std::io::Result<()> {
    for entry in fs::read_dir(dir)? {
        let (entry, path) = { let e = entry?; let p = e.path(); (e, p) };
        let ft = entry.file_type()?;
        if ft.is_dir() { files_with_ext(&path, ext, paths)?; }
        else if ft.is_file() && path.extension().is_some_and(|e| e == ext) { paths.push(path); }
    }
    Ok(())
}

fn signature(out: &mut String, ast: &Module, item: &Item, tokens: &[Lex<'_>]) {
    let names = item.declarations();
    let name = names[0].span;
    let at = |offset| tokens.partition_point(|t| t.span.lo < offset);
    let start = tokens[..at(name.lo)].iter().rposition(|t| t.text == "pub").unwrap();
    let trivia = &tokens[..start];
    let leading = trivia.iter().rposition(|t| !t.kind.is_trivia())
        .map_or(0, |i| trivia[i..].iter().position(|t| t.kind == Kind::Newline).map_or(start, |n| i + n));
    if let Some(c) = trivia[leading..].iter().rev().filter_map(|t| t.text.strip_prefix("# context ")).find(|s| (1..=12).contains(&s.split_whitespace().count())) {
        writeln!(out, "# {c}").unwrap();
    }
    if let Item::Schedule(schedule) = item {
        let body = ast.bodies[&name];
        compact(out, &tokens[start..at(body.lo)], false);
        if schedule.params.is_empty() { out.push_str(" {"); compact(out, &tokens[at(body.lo) + 1..at(body.hi) - 1], true); out.push('}'); }
        return;
    }
    if let Item::Fn(f) = item && f.attrs.iter().any(|a| a.name.name == "lobe")
        && let Some(light) = f.params.len().checked_sub(3).map(|i| &f.params[i])
    {
        compact(out, &tokens[start..at(light.name.span.lo)], false);
        if out.ends_with(',') { out.pop(); }
        out.push(')');
        return;
    }
    let end = match item {
        Item::Space(_) => at(names.last().unwrap().span.hi),
        Item::Target(t) => at(t.span.hi),
        Item::Const(c) => at(c.range.as_ref().map_or(&c.value, |r| r.hi.as_ref().unwrap_or(&r.lo)).span.hi),
        Item::TypeAlias(..) => {
            let rhs = at(name.hi);
            let eq = rhs + tokens[rhs..].iter().position(|t| t.text == "=").unwrap();
            let first = eq + 1 + tokens[eq + 1..].iter().position(|t| !t.kind.is_trivia()).unwrap();
            let mut depth = 0usize;
            first + tokens[first..].iter().position(|t| {
                let done = depth == 0 && (matches!(t.kind, Kind::Newline | Kind::End) || t.text == ";");
                match t.text { "[" => depth += 1, "]" => depth -= 1, _ => {} }
                done
            }).unwrap()
        }
        Item::Struct(..) | Item::World(..) => at(ast.bodies[&name].hi),
        Item::Fn(_) | Item::Kind(_) | Item::Scan(_) | Item::Law(_) | Item::Kernel(_)
        | Item::Check(_) | Item::Camera(_) | Item::Bake(_) => at(ast.bodies[&name].lo),
        Item::Schedule(_) | Item::Use(_) | Item::Build(_) => unreachable!("handled or unnamed"),
    };
    compact(out, &tokens[start..end], false);
}

fn compact(out: &mut String, tokens: &[Lex<'_>], statements: bool) {
    let word = |k| matches!(k, Kind::Word | Kind::Number | Kind::Grid | Kind::String);
    let (mut depth, mut newline, mut prev_word, mut started) = (0usize, false, false, false);
    for t in tokens {
        if t.kind.is_trivia() { newline |= statements && depth == 0 && t.kind == Kind::Newline; continue; }
        if started && newline { out.push_str("; "); } else if prev_word && word(t.kind) { out.push(' '); }
        out.push_str(t.text);
        if statements { match t.text { "(" | "[" | "{" => depth += 1, ")" | "]" | "}" => depth -= 1, _ => {} } }
        (prev_word, newline, started) = (word(t.kind) || matches!(t.text, ")" | "]" | "}"), false, true);
    }
}
