fn study_bark_texel_raw(uv_m: vec2f, fp_m: f32, wood_id: u32) -> StudyObservation {
    let o = wood_observe(uv_m,fp_m,wood_id);
    return StudyObservation(o.color,o.slope,o.height_m,o.r4,o.phase);
}

// The legacy three-finish sheet labels variant 2 as split timber. Ash is
// row 2 in the underlying wood study and remains available via the raw API.
fn study_bark_texel(uv_m: vec2f, fp_m: f32, finish: u32) -> StudyObservation {
    return study_bark_texel_raw(uv_m,fp_m,select(finish,3u,finish==2u));
}

fn study_native_texel(q: vec2f,fp: f32,finish: u32) -> StudyObservation {
    return study_bark_texel(q,fp,finish);
}

fn study_fine_origin() -> vec2f { return vec2f(0); }
