//! Bake the first clip into world-space float4 positions and shared float32 triangle indices.
use loft_gltf::{AnimatedScene, PbrScenePack};
use std::{env, error::Error, fs, path::PathBuf};

fn world_positions(pack: &PbrScenePack) -> Result<Vec<[f32; 4]>, String> {
    // AnimatedScene materializes one mesh per node. Each packed vertex has a single draw.
    let mut rows = vec![[0.; 4]; pack.vertices.len()];
    for c in &pack.corners {
        let i = c.vertex as usize;
        let [x, y, z, _] = pack.vertices[i].position_normal_x;
        let m = pack.draws[c.draw_index as usize].model;
        rows[i] = std::array::from_fn(|k| m[0][k] * x + m[1][k] * y + m[2][k] * z + m[3][k]);
    }
    if rows.is_empty() || rows.iter().any(|p| p[3] != 1. || p.iter().any(|x| !x.is_finite())) {
        return Err("expected finite affine positions with all vertices referenced".into());
    }
    Ok(rows)
}

fn main() -> Result<(), Box<dyn Error>> {
    let mut args = env::args_os().skip(1).map(PathBuf::from);
    let path = args.next().ok_or("supply a GLB and output directory")?;
    let out = args.next().ok_or("missing output directory")?;
    let mut actor = AnimatedScene::from_bytes(&fs::read(&path)?, path.parent())?;
    let (_, end) = actor.clips().next().ok_or("no clip in supplied GLB")?;
    let first = PbrScenePack::pack_single(actor.sample(0, 0.)?)?;
    if first.vertices.len() > 1 << 24 {
        return Err("float32 index capacity exceeded".into());
    }
    let indices: Vec<u8> = first.corners.iter().flat_map(|c| (c.vertex as f32).to_le_bytes()).collect();
    let origin = world_positions(&first)?;
    let mut pos = Vec::new();
    let mut lo = [f32::INFINITY; 3];
    let mut hi = [f32::NEG_INFINITY; 3];
    let mut travel = 0.0_f32;
    const FRAMES: usize = 31;
    for i in 0..FRAMES {
        let time = end * (i as f32 / (FRAMES - 1) as f32);
        let pack = PbrScenePack::pack_single(actor.sample(0, time)?)?;
        if pack.corners != first.corners || pack.vertices.len() != origin.len() {
            return Err("topology changed".into());
        }
        for (p, start) in world_positions(&pack)?.iter().zip(&origin) {
            pos.extend(p.iter().flat_map(|v| v.to_le_bytes()));
            for k in 0..3 {
                lo[k] = lo[k].min(p[k]);
                hi[k] = hi[k].max(p[k]);
            }
            travel = travel.max((0..3).map(|k| (p[k] - start[k]).powi(2)).sum::<f32>().sqrt());
        }
    }
    let repeat = world_positions(&PbrScenePack::pack_single(actor.sample(0, 0.)?)?)?;
    if !repeat.iter().flatten().flat_map(|v| v.to_le_bytes()).eq(pos[..origin.len() * 16].iter().copied()) {
        return Err("frame zero changed after seek".into());
    }
    let report = serde_json::to_string_pretty(&serde_json::json!({
        "clip":0,"duration_s":end,"frames":FRAMES,"vertices":origin.len(),"triangles":first.corners.len()/3,
        "min_m":lo,"max_m":hi,"max_distance_from_frame_zero_m":travel,"repeat_frame_zero_exact":true
    }))?;
    fs::create_dir_all(&out)?;
    fs::write(out.join("positions.f32"), pos)?;
    fs::write(out.join("corners.f32"), indices)?;
    fs::write(out.join("bake.json"), &report)?;
    println!("{report}");
    Ok(())
}
