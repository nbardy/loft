//! The authoring guide plus the public surface of the installed source library.
use crate::budget::Failure;
use loft_ir::Sources;
use loft_parse::{
    ast::{Item, Module},
    lex::{Kind, Lex, scan},
};
use std::{fmt::Write as _, fs, path::{Path, PathBuf}};

const GUIDE: &str = include_str!("../../../docs/context.md");
const GUIDE_BANDLIMIT: &str = include_str!("../../../docs/BANDLIMIT_AND_AA.md");
const GUIDE_CONTINUUM: &str = include_str!("../../../docs/CONTINUUM_MATERIALS.md");
const GUIDE_MICRO: &str = include_str!("../../../docs/TEXTURE_CRAFT_GUIDE.md");
const GUIDE_BSDF: &str = include_str!("../../../docs/SOTA_BSDF_MODULES.md");
const GUIDE_CONSUMER: &str = include_str!("../../../docs/LOFT_CONSUMER_CONTEXT.md");
const USAGE: &str = "usage: loft context [--section core|bandlimit|pbr|engines|styles|passes|geometry|sculpt|cull|motion|all] [--guide list|bandlimit|continuum|micro|bsdf|consumer]";

enum Section {
    All,
    Core,
    Bandlimit,
    Engines,
    Motion,
    Styles,
    Passes,
    Pbr,
    Geometry,
    Sculpt,
    Cull,
}

enum Command {
    Section(Section),
    Guide(&'static str),
    GuideList,
}

impl Command {
    fn parse(args: &[String]) -> Result<Self, Failure> {
        Ok(match args {
            [] => Self::Section(Section::Core),
            [flag, value] if flag == "--section" => Self::Section(match value.as_str() {
                "all" => Section::All,
                "core" => Section::Core,
                "bandlimit" => Section::Bandlimit,
                "engines" => Section::Engines,
                "motion" => Section::Motion,
                "styles" => Section::Styles,
                "passes" => Section::Passes,
                "pbr" => Section::Pbr,
                "geometry" => Section::Geometry,
                "sculpt" => Section::Sculpt,
                "cull" => Section::Cull,
                _ => return Err(Failure::Usage(USAGE.into())),
            }),
            [flag, value] if flag == "--guide" => match value.as_str() {
                "list" => Self::GuideList,
                "bandlimit" | "aa" | "moire" => Self::Guide(GUIDE_BANDLIMIT),
                "continuum" => Self::Guide(GUIDE_CONTINUUM),
                "micro" | "textures" => Self::Guide(GUIDE_MICRO),
                "bsdf" => Self::Guide(GUIDE_BSDF),
                "consumer" => Self::Guide(GUIDE_CONSUMER),
                _ => return Err(Failure::Usage(USAGE.into())),
            },
            _ => return Err(Failure::Usage(USAGE.into())),
        })
    }
}

impl Section {
    fn includes(&self, path: &Path, item: &Item) -> bool {
        let group = |dir: &str| path.starts_with(dir);
        match self {
            Self::All => true,
            Self::Core => path == Path::new("core.loft"),
            Self::Bandlimit => matches!(
                path.to_str(),
                Some("textures/bandlimit_lod.loft" | "textures/micro_filter.loft" | "materials/continuum.loft")
            ),
            Self::Engines => group("engines") || group("schedules") || group("integrators"),
            Self::Motion => group("motion") || path == Path::new("engines/act.loft")
                || path == Path::new("engines/roam.loft"),
            Self::Styles => group("styles") || group("materials") || group("post") || group("noise"),
            Self::Passes => matches!(item, Item::Schedule(_) | Item::Kernel(_)),
            Self::Pbr => path == Path::new("engines/raster_pbr.loft") || group("lighting") || group("materials") || group("noise") || group("textures"),
            Self::Geometry => group("geometry") || group("mesh") || group("foliage") || group("sdf"),
            Self::Sculpt => group("sculpt") || group("field"),
            Self::Cull => group("cull") || path == Path::new("engines/raster_pbr.loft"),
        }
    }
}

fn find_stdlib_root(cwd: &Path) -> Option<PathBuf> {
    if let Some(root) = loft_passes::source::workspace_root(cwd) {
        return Some(root);
    }
    if let Ok(exe) = std::env::current_exe() {
        let canonical = fs::canonicalize(&exe).unwrap_or(exe);
        for dir in canonical.ancestors() {
            if dir.join("stdlib/core.loft").is_file() {
                return Some(dir.to_path_buf());
            }
        }
    }
    let compile_root = Path::new(env!("CARGO_MANIFEST_DIR")).join("../..");
    if compile_root.join("stdlib/core.loft").is_file() {
        return Some(compile_root);
    }
    None
}

pub(crate) fn run(args: &[String]) -> Result<(), Failure> {
    let cmd = Command::parse(args)?;
    match cmd {
        Command::GuideList => {
            println!("Loft on-demand guides (`loft context --guide <name>`):\n\
                - bandlimit : Analytic bandlimiting, SDF inverse-gradient coverage (`mc_edge`), Gaussian periodic filtering (`bl_wave_gain`), 3D volume mips & AA matrix\n\
                - continuum : 9-mip linear-moment Continuum materials & stochastic untiling\n\
                - micro     : Micro-surface texture craft (`micro_filter`, `micro_atoms`, atlas baking)\n\
                - bsdf      : SOTA BSDF modules (`openpbr`, `glint_ggx`, `woven_cloth`, `hair_marschner`)\n\
                - consumer  : Consumer repo & agent integration map (shape_detail, Continuum, crowds, audio)");
            return Ok(());
        }
        Command::Guide(body) => {
            print!("{body}");
            return Ok(());
        }
        Command::Section(section) => {
            let cwd = std::env::current_dir().map_err(|e| Failure::Usage(e.to_string()))?;
            let root = find_stdlib_root(&cwd)
                .ok_or_else(|| Failure::Usage("cannot find the Loft workspace and its stdlib/".into()))?;
            let mut out = String::new();
            if matches!(section, Section::All | Section::Core) {
                writeln!(out, "{}\n", GUIDE.trim_end()).unwrap();
                core(&mut out);
            }
            if matches!(section, Section::All | Section::Passes) {
                writeln!(out, "Raster passes: {}\n", loft_passes::GPU_ORDER.join(" ")).unwrap();
            }
            out.push_str("## Public signatures\n\n");
            catalog(&mut out, &root.join("stdlib"), &section)?;
            if matches!(section, Section::Core) {
                out.push_str("## Explore stdlib & docs (on demand)\n\n");
                out.push_str("- Pull scoped stdlib signatures: `loft context --section bandlimit|pbr|engines|styles|passes|geometry|sculpt|cull|motion|all`\n");
                out.push_str("- Pull deep markdown guides (works from any repo): `loft context --guide list|bandlimit|continuum|micro|bsdf|consumer`\n");
                out.push_str("- Fork any module locally: `loft fork engines/realtime my_engine.loft` (or browse `stdlib/`)\n");
                out.push_str("- Deep guides on disk: `docs/BANDLIMIT_AND_AA.md`, `docs/CORE_RENDERS.md`, `docs/SOTA_BSDF_MODULES.md`, `docs/FAL_PATINA_IMPORT.md`, `docs/PHILOSOPHY.md`\n");
            }
            print!("{out}");
            Ok(())
        }
    }
}

fn core(out: &mut String) {
    use loft_passes::check::{MAP_OPS, builtin_names, builtin_types};
    let names = builtin_names().filter(|name| !name.starts_with("loft_")).collect::<Vec<_>>();
    let aliases = loft_parse::TYPE_ALIASES.iter().map(|&(short, _)| short);
    let types = builtin_types().chain(aliases).collect::<Vec<_>>();
    out.push_str("## Compiler vocabulary\n\n");
    // Builtins are listed as bare names; say they need no import. Without this, a model filed `mix_bsdf`
    // under the catalog heading it belongs to (`use stdlib::materials::bsdf::{mix_bsdf}`), an E011.
    writeln!(out, "Builtins (always in scope, never imported): {}", names.join(" ")).unwrap();
    writeln!(out, "Types: {}", types.join(" ")).unwrap();
    writeln!(out, "Units: {}", loft_parse::UNIT_SYMBOLS.join(" ")).unwrap();
    writeln!(out, "Map stages: {}\n", MAP_OPS.join(" ")).unwrap();
}

fn catalog(out: &mut String, library: &Path, section: &Section) -> Result<(), Failure> {
    let mut paths = Vec::new();
    modules(library, &mut paths).map_err(|e| Failure::Usage(format!("{}: {e}", library.display())))?;
    paths.sort();
    for path in paths {
        let relative = path.strip_prefix(library).expect("walked under stdlib");
        let name = relative.with_extension("").components()
            .map(|part| part.as_os_str().to_string_lossy().into_owned())
            .collect::<Vec<_>>().join("::");
        let source = fs::read_to_string(&path)
            .map_err(|e| Failure::Usage(format!("{}: {e}", path.display())))?;
        let mut sources = Sources::default();
        let file = sources.add(format!("stdlib::{name}"), source);
        let source = &sources.files[usize::from(file)].1;
        let report = |d: loft_ir::Diag| Failure::Compile(d.render(&sources));
        let ast = loft_parse::parse(file, source, &mut 0).map_err(report)?;
        let items = ast.items.iter()
            .filter(|item| section.includes(relative, item) && public(&ast, item))
            .collect::<Vec<_>>();
        if items.is_empty() {
            continue;
        }
        let mut tokens = Vec::new();
        scan(file, source, |t| tokens.push(t)).map_err(report)?;
        writeln!(out, "stdlib::{name}").unwrap();
        for item in items {
            signature(out, &ast, item, &tokens);
            out.push('\n');
        }
        out.push('\n');
    }
    Ok(())
}

fn modules(dir: &Path, paths: &mut Vec<PathBuf>) -> std::io::Result<()> {
    for entry in fs::read_dir(dir)? {
        let entry = entry?;
        let kind = entry.file_type()?;
        let path = entry.path();
        if kind.is_dir() {
            modules(&path, paths)?;
        } else if kind.is_file() && path.extension().is_some_and(|ext| ext == "loft") {
            paths.push(path);
        }
    }
    Ok(())
}

fn public(ast: &Module, item: &Item) -> bool {
    item.declarations().first().is_some_and(|name| ast.public.contains(&name.span))
}

fn signature(out: &mut String, ast: &Module, item: &Item, tokens: &[Lex<'_>]) {
    let names = item.declarations();
    let name = names[0].span;
    let at = |offset| tokens.partition_point(|t| t.span.lo < offset);
    let start = tokens[..at(name.lo)].iter().rposition(|t| t.text == "pub").unwrap();
    let trivia = &tokens[..start];
    let leading = trivia.iter().rposition(|t| !t.kind.is_trivia()).map_or(0, |i| {
        // A comment on the previous declaration's line belongs to that declaration.
        trivia[i..].iter().position(|t| t.kind == Kind::Newline).map_or(start, |n| i + n)
    });
    if let Some(contract) = trivia[leading..].iter().rev()
        .filter_map(|t| t.text.strip_prefix("# context "))
        .find(|s| (1..=12).contains(&s.split_whitespace().count()))
    {
        writeln!(out, "# {contract}").unwrap();
    }
    if let Item::Schedule(schedule) = item {
        let body = ast.bodies[&name];
        compact(out, &tokens[start..at(body.lo)], false);
        if schedule.params.is_empty() {
            out.push_str(" {");
            compact(out, &tokens[at(body.lo) + 1..at(body.hi) - 1], true);
            out.push('}');
        }
        return;
    }
    if let Item::Fn(f) = item
        && f.attrs.iter().any(|a| a.name.name == "lobe")
        && let Some(light) = f.params.len().checked_sub(3).map(|i| &f.params[i])
    {
        // The renderer supplies the trailing light parameters at the material call site.
        compact(out, &tokens[start..at(light.name.span.lo)], false);
        if out.ends_with(',') { out.pop(); }
        out.push(')');
        return;
    }
    let end = match item {
        Item::Space(_) => at(names.last().unwrap().span.hi),
        Item::Target(t) => at(t.span.hi),
        Item::Const(c) => at(c.range.as_ref()
            .map_or(&c.value, |r| r.hi.as_ref().unwrap_or(&r.lo)).span.hi),
        Item::TypeAlias(..) => {
            let rhs = at(name.hi);
            let eq = rhs + tokens[rhs..].iter().position(|t| t.text == "=").unwrap();
            let first = eq + 1 + tokens[eq + 1..].iter().position(|t| !t.kind.is_trivia()).unwrap();
            let mut depth = 0usize;
            first + tokens[first..].iter().position(|t| {
                let end = depth == 0 && (matches!(t.kind, Kind::Newline | Kind::End) || t.text == ";");
                match t.text { "[" => depth += 1, "]" => depth -= 1, _ => {} }
                end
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
        if t.kind.is_trivia() {
            newline |= statements && depth == 0 && t.kind == Kind::Newline;
            continue;
        }
        if started && newline { out.push_str("; "); }
        else if prev_word && word(t.kind) { out.push(' '); }
        out.push_str(t.text);
        if statements {
            match t.text { "(" | "[" | "{" => depth += 1, ")" | "]" | "}" => depth -= 1, _ => {} }
        }
        prev_word = word(t.kind) || matches!(t.text, ")" | "]" | "}");
        newline = false;
        started = true;
    }
}
