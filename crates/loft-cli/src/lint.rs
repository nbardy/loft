use crate::budget::Failure;
use loft_parse::lex::{Kind, scan};
use std::{collections::HashMap, fs, path::Path};

const TOKEN_CAP: usize = 10_000;
const BLOCK_TOKENS: usize = 32;
const BLOCK_REPEATS: usize = 8;

pub(crate) fn run(args: &[String]) -> Result<(), Failure> {
    let (strict, inputs): (bool, Vec<_>) = (args.iter().any(|a| a == "--strict"), args.iter().filter(|a| *a != "--strict").collect());
    if inputs.is_empty() || inputs.iter().any(|a| a.starts_with('-')) { return Err(Failure::Usage("usage: loft lint [--strict] SCENE.loft ...".into())); }
    let warnings: usize = inputs.into_iter().try_fold(0, |acc, input| Ok::<_, Failure>(acc + lint(Path::new(input))?))?;
    if strict && warnings != 0 { Err(Failure::Budget(format!("{warnings} lint warnings"))) } else { Ok(()) }
}

fn lint(path: &Path) -> Result<usize, Failure> {
    let source = fs::read_to_string(path).map_err(|e| Failure::Usage(format!("{}: {e}", path.display())))?;
    let mut tokens = Vec::new();
    scan(0, &source, |t| if !t.kind.is_trivia() && t.kind != Kind::End { tokens.push(t); }).map_err(|e| Failure::Usage(format!("{}: {}", path.display(), e.msg)))?;
    let mut warnings = 0;
    if tokens.len() > TOKEN_CAP { eprintln!("{}: warning: {} Loft tokens exceeds the {TOKEN_CAP} token budget", path.display(), tokens.len()); warnings += 1; }
    let keys: Vec<_> = tokens.iter().map(|t| if t.kind == Kind::Number { "#" } else { t.text }).collect();
    let mut blocks = HashMap::new();
    for (start, block) in keys.windows(BLOCK_TOKENS).enumerate() {
        if block[0] != "#" || block.iter().filter(|&&k| k == "#").count() < 6 { continue; }
        let (end, count) = blocks.entry(block).or_insert((0, 0));
        if start >= *end { *end = start + BLOCK_TOKENS; *count += 1; }
        if *count == BLOCK_REPEATS {
            let line = source.as_bytes()[..tokens[start].span.lo as usize].iter().filter(|&&b| b == b'\n').count() + 1;
            eprintln!("{}:{line}: warning: repeated {BLOCK_TOKENS}-token literal block; consider a build loop or binary sampled table", path.display());
            warnings += 1; break;
        }
    }
    Ok(warnings)
}
