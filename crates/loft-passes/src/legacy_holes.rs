//! Legacy `{{HOLE}}` WGSL template marker scanning and recursive expansion.
//! Comments (`//` and nested `/* ... */`) are skipped so commented markers never trigger errors.
use loft_ir::{Code, Diag, Res, Span};
use std::collections::{BTreeMap, BTreeSet};

pub const MAX_NESTING: u32 = 8;

/// Advance past a `//` line comment (stopping before `\n`) or one step inside nested `/* ... */`.
pub(crate) fn skip_comment(b: &[u8], i: &mut usize, depth: &mut usize) -> bool {
    if *depth > 0 {
        if b[*i..].starts_with(b"/*") { *depth += 1; *i += 2; }
        else if b[*i..].starts_with(b"*/") { *depth -= 1; *i += 2; }
        else { *i += 1; }
        return true;
    }
    if b[*i..].starts_with(b"//") { while *i < b.len() && b[*i] != b'\n' { *i += 1; } return true; }
    if b[*i..].starts_with(b"/*") { *depth = 1; *i += 2; return true; }
    false
}

/// Collect all `{{KEY}}` hole names outside `//` and nested `/* ... */` comments.
pub fn scan_holes(source: &str, out: &mut BTreeSet<String>) {
    let (b, mut i, mut depth) = (source.as_bytes(), 0usize, 0usize);
    while i < b.len() {
        if skip_comment(b, &mut i, &mut depth) { continue; }
        if b[i..].starts_with(b"{{") {
            let Some(rel) = source[i + 2..].find("}}") else { break };
            out.insert(source[i + 2..i + 2 + rel].to_owned());
            i += 4 + rel;
        } else { i += 1; }
    }
}

/// Return whether `source` contains any non-comment `{{...}}` template markers.
pub fn has_holes(source: &str) -> bool {
    let mut holes = BTreeSet::new();
    scan_holes(source, &mut holes);
    !holes.is_empty()
}

/// Reject any source containing non-comment `{{...}}` template markers.
pub fn check_forbid_holes(source: &str, path_label: &str, span: Span) -> Res<()> {
    let mut holes = BTreeSet::new();
    scan_holes(source, &mut holes);
    if holes.is_empty() { return Ok(()); }
    let list = holes.into_iter().collect::<Vec<_>>().join(", ");
    Err(Diag::new(Code::E520, span, format!("legacy {{{{HOLE}}}} template markers forbidden in `{path_label}`: {list}"), "migrate template holes to `use wgsl`, `//@import`, or WGSL `override` constants"))
}

/// Recursively expand non-comment `{{KEY}}` markers in `source` using `values`.
pub fn fill(source: &str, values: &BTreeMap<&str, String>, depth: u32, label: &str, span: Span, out: &mut String, used_keys: &mut BTreeSet<String>) -> Res<()> {
    let (b, mut i, mut chunk, mut cdepth) = (source.as_bytes(), 0usize, 0usize, 0usize);
    while i < b.len() {
        if skip_comment(b, &mut i, &mut cdepth) { continue; }
        if b[i..].starts_with(b"{{") {
            let Some(rel) = source[i + 2..].find("}}") else {
                return Err(Diag::new(Code::E520, span, "an unclosed `{{` in the template", "close the hole with `}}`"));
            };
            let key = &source[i + 2..i + 2 + rel];
            let value = values.get(key).ok_or_else(|| {
                let known: Vec<&str> = values.keys().copied().collect();
                Diag::new(Code::E520, span, format!("pass `{label}` template hole `{key}` has no matching `bind`"), format!("add `bind {key} = ...` (known: {})", known.join(", ")))
            })?;
            used_keys.insert(key.to_owned());
            out.push_str(&source[chunk..i]);
            if depth >= MAX_NESTING {
                return Err(Diag::new(Code::E520, span, format!("template expansion in pass `{label}` exceeded max nesting depth {MAX_NESTING}"), "break the cyclic or overly deep template hole reference"));
            }
            if has_holes(value) { fill(value, values, depth + 1, label, span, out, used_keys)?; }
            else { out.push_str(value); }
            i += 4 + rel;
            chunk = i;
        } else { i += 1; }
    }
    out.push_str(&source[chunk..]);
    Ok(())
}
