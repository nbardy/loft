//! Texture dimensions, launch geometry and sampling code for WGSL emission.
use loft_check::Prog;
use loft_ir::{Code, Diag, Res};
use loft_parse::ast::{BakeClock, BakeDecl, TexDim};
use std::{collections::BTreeSet, fmt::Write};

#[derive(Clone, Debug, serde::Serialize, serde::Deserialize)]
pub enum Clock { Load, Dirty(Vec<usize>) }

pub(crate) fn clock(p: &Prog<'_>, clock: &BakeClock) -> Res<Clock> {
    match clock {
        BakeClock::Load => Ok(Clock::Load),
        BakeClock::Dirty(names) => {
            let (mut words, mut has_v4_dep) = (BTreeSet::new(), false);
            for name in names {
                let s = name.name.as_str();
                if let Some(w) = p.param_word(s) {
                    if !words.insert(w) { return Err(Diag::new(Code::E011, name.span, "duplicate dirty parameter", "watch each parameter once")); }
                } else if matches!(s, "viewport" | "camera" | "Casters" | "cut" | "first_frame")
                    || p.targets.contains_key(s) || p.bakes.contains_key(s) || p.kinds.contains_key(s)
                {
                    has_v4_dep = true;
                } else {
                    return Err(Diag::new(Code::E011, name.span, "dirty bake watches an unknown live parameter", "name a live scalar param"));
                }
            }
            if words.is_empty() && has_v4_dep { Ok(Clock::Load) } else { Ok(Clock::Dirty(words.into_iter().collect())) }
        }
    }
}

pub const SAMPLE_TEXTURE_PREFIX: &str = "loft_bake_texture_";
const SAMPLE_SAMPLER: &str = "loft_bake_sampler";

pub fn size(dim: TexDim) -> [u32; 3] { match dim { TexDim::D2(w, h) => [w, h, 1], TexDim::D3(w, h, d) => [w, h, d], TexDim::Cube(n) => [n, n, 6] } }
pub fn workgroup(dim: TexDim) -> [u32; 3] { match dim { TexDim::D2(..) => [8, 8, 1], TexDim::Cube(_) => [8, 8, 6], TexDim::D3(..) => [4, 4, 4] } }
fn filterable(bake: &BakeDecl) -> bool { bake.format.name != "r32float" }

pub(crate) fn sample_expression(bake: &BakeDecl, coord: &str, lod: &str, kernel: bool) -> String {
    let name = &bake.texel.name.name;
    let swizzle = if matches!(bake.format.name.as_str(), "r8unorm" | "r16float" | "r32float") { ".x" } else { "" };
    if filterable(bake) && !kernel { format!("textureSampleLevel({SAMPLE_TEXTURE_PREFIX}{name}, {SAMPLE_SAMPLER}, {coord}, {lod}){swizzle}") }
    else { format!("loft_bake_load_{name}({coord}, {lod}){swizzle}") }
}

pub(crate) fn sampled_declarations(p: &Prog<'_>, used: &BTreeSet<String>, kernel: bool) -> String {
    let mut out = String::new();
    if !kernel && used.iter().any(|name| filterable(p.bakes[name.as_str()])) { let _ = writeln!(out, "@group(3) @binding(2) var {SAMPLE_SAMPLER}: sampler;"); }
    for (index, (&name, bake)) in p.bakes.iter().enumerate() {
        if !used.contains(name) { continue; }
        let dim = match bake.dim { TexDim::D2(..) => "2d", TexDim::D3(..) => "3d", TexDim::Cube(_) => "cube" };
        let (texture, lanes) = (format!("{SAMPLE_TEXTURE_PREFIX}{name}"), if matches!(bake.dim, TexDim::D3(..)) { 3 } else { 2 });
        let _ = writeln!(out, "@group(3) @binding({}) var {texture}: texture_{dim}<f32>;", index + 3);
        if !filterable(bake) {
            let _ = writeln!(out, "\nfn loft_bake_load_{name}(uv: vec{lanes}f, lod: f32) -> vec4f {{\nlet level = i32(clamp(round(lod), 0.0, f32(textureNumLevels({texture}) - 1u)));\nlet size = vec{lanes}i(textureDimensions({texture}, level));\nlet pixel = clamp(vec{lanes}i(floor(uv * vec{lanes}f(size))), vec{lanes}i(0), size - 1);\nreturn textureLoad({texture}, pixel, level);\n}}");
        } else if kernel {
            let (offsets, weights) = if lanes == 2 { ("i & 1, (i >> 1) & 1", "w.x * w.y") } else { ("i & 1, (i >> 1) & 1, (i >> 2) & 1", "w.x * w.y * w.z") };
            let _ = writeln!(out, "\nfn loft_bake_level_{name}(uv: vec{lanes}f, level: i32) -> vec4f {{\nlet size = vec{lanes}i(textureDimensions({texture}, level));\nlet p = clamp(uv, vec{lanes}f(0.0), vec{lanes}f(1.0)) * vec{lanes}f(size) - 0.5;\nlet origin = vec{lanes}i(floor(p));\nlet f = fract(p);\nvar sum = vec4f(0.0);\nfor (var i = 0; i < {}; i++) {{\nlet offset = vec{lanes}i({offsets});\nlet w = mix(1.0 - f, f, vec{lanes}f(offset));\nlet pixel = clamp(origin + offset, vec{lanes}i(0), size - 1);\nsum += {weights} * textureLoad({texture}, pixel, level);\n}}\nreturn sum;\n}}\nfn loft_bake_load_{name}(uv: vec{lanes}f, lod: f32) -> vec4f {{\nlet last = i32(textureNumLevels({texture}) - 1u);\nlet level = clamp(lod, 0.0, f32(last));\nlet base = i32(level);\nlet a = loft_bake_level_{name}(uv, base);\nif base == last || fract(level) == 0.0 {{ return a; }}\nreturn mix(a, loft_bake_level_{name}(uv, base + 1), fract(level));\n}}", 1 << lanes);
        }
    }
    out
}
