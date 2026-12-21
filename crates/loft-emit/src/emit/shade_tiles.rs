//! Lower the shade callback against the existing raster and World contracts.
use super::{Emitter, KindModule, LutRef, fn_symbol, paths, reachable, tpl};
use loft_check::{Prog, program::KindTable};
use loft_ir::Res;
use loft_parse::ast::Ty;
use std::collections::{BTreeMap, BTreeSet};

#[derive(Clone, Copy)] pub enum Visibility { Center, SubpixelEdges, Coverage }
#[derive(Clone, Copy)] pub struct BsdfLight<'a> { pub callback: &'a str, pub contact: bool }
#[derive(Clone, Copy)] pub enum Lighting<'a> { Bsdf(BsdfLight<'a>, Visibility), World { callback: &'a str, visibility: Visibility } }
pub struct WorldSource { source: String, emitted_structs: BTreeSet<String>, sampled_bakes: BTreeSet<String> }

pub fn world_source(p: &Prog, types: &[Ty], kinds: &[KindTable], queries: &[KindModule], fixed: &BTreeMap<(String, String), String>, (callback, sky): (&str, &str)) -> Res<WorldSource> {
    let mut em = Emitter::new(p, types); em.fixed = fixed;
    paths::emit_world(&mut em, kinds, queries, false, paths::WorldStorage::Tiled, &[p.fns[callback], p.fns[sky]], p.fns[callback].name.span)?;
    Ok(WorldSource { source: em.out, emitted_structs: em.emitted_structs, sampled_bakes: em.sampled_bakes })
}

pub fn module<'p>(mut em: Emitter<'p, '_>, luts: &'p [LutRef], kind: &KindModule, world: &WorldSource, (callback, sky): (&str, &str), visibility: Visibility, primary_world: u32) -> String {
    let ((functions, constants), symbols) = (reachable(em.p, &[], &[sky, callback]), paths::declarations(&kind.queries));
    let functions: Vec<_> = functions.into_iter().filter(|f| !symbols.contains(fn_symbol(&f.name.name).as_str())).collect();
    let constants = constants.into_iter().filter(|n| !symbols.contains(format!("loft_const_{n}").as_str())).collect();
    // The callback and world share one WGSL module despite using separate emitters.
    em.emitted_structs.extend(world.emitted_structs.iter().cloned());
    em.luts = luts; em.library(&functions, &constants); em.sampled_bakes.extend(world.sampled_bakes.iter().cloned()); em.sampled_textures();
    let mut out = tpl(include_str!("../../../../stdlib/core/tiled_hit.wgsl"), &[("HEAD", &format!("{}{}{}", kind.raster_prefix, kind.queries, kind.raster_bindings)), ("WORLD", &world.source), ("LIBRARY", &em.out), ("CALLBACK", &fn_symbol(callback))]);
    let (shade, alpha) = match visibility {
        Visibility::Center => (include_str!("../../../../stdlib/render/shade_world_center.wgsl").to_owned(), "1.0"),
        Visibility::SubpixelEdges => { out.push_str(NEIGHBORS); out += &tpl(include_str!("../../../../stdlib/render/shade_edges.wgsl"), &[("PRIMARY_WORLD", &primary_world.to_string()), ("SKY", &fn_symbol(sky))]); (include_str!("../../../../stdlib/render/shade_world_taps.wgsl").to_owned(), "1.0") }
        Visibility::Coverage => {
            out.push_str(NEIGHBORS); out += &tpl(COVERAGE, &[("USABLE", "true"), ("SETUP", "  let leaf = LoftLeafRef(key >> 24u, key & 0xffffffu);\n  let at = world_at(leaf);"), ("FIELD", "world_field(leaf.kind_id, at, x)")]);
            (format!("{COVERAGE_OWNER}{}", include_str!("../../../../stdlib/render/shade_world_hit.wgsl")), "loft_alpha")
        }
    };
    out + &tpl(include_str!("../../../../stdlib/render/tiled_shade.wgsl"), &[("SHADE", &shade), ("ALPHA", alpha), ("TWIN", &kind.twin)])
}

pub(super) fn bsdf_coverage() -> String { format!("{NEIGHBORS}{}", tpl(COVERAGE, &[("USABLE", "(key >> 24u) == kp.kind_id"), ("SETUP", "  let row = load_row(key & 0xffffffu);\n  let xf = loft_xf_inv(loft_pose(row));"), ("FIELD", "q_trace(row, loft_xf_pt(xf, x))")])) }

const NEIGHBORS: &str = include_str!("../../../../stdlib/core/vis_neighbors.wgsl");
const COVERAGE: &str = include_str!("../../../../stdlib/render/shade_coverage.wgsl");
pub(super) const COVERAGE_OWNER: &str = include_str!("../../../../stdlib/render/shade_coverage_owner.wgsl");
