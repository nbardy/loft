fn study_granite_face(p: vec2f, fp_m: f32, finish: u32) -> GraniteStudyFace {
    if finish == 1u { return chiselled_aji_granite_face(vec3f(p,0),fp_m); }
    return weathered_coastal_granite_face(vec3f(p,0),fp_m);
}
fn study_rock_height(f: GraniteStudyFace) -> f32 {
    return f.finish.height+f.finish.grain_gain*f.fabric.relief;
}
// Retain the original mineral contacts and weathered/chiselled face, including
// their grain relief. A physical chart step replaces the old screen-height
// differential; this exact observation also feeds the uncached control.
fn study_granite_texel(uv_m: vec2f, fp_m: f32, finish: u32) -> StudyObservation {
    let step_m = max(.000042,.42*fp_m);
    let step = step_m*1000.;
    let f = study_granite_face(uv_m,fp_m,finish);
    let hx = study_rock_height(study_granite_face(uv_m+vec2f(step_m,0),fp_m,finish));
    let hy = study_rock_height(study_granite_face(uv_m+vec2f(0,step_m),fp_m,finish));
    let jet = mc_microrelief_differentials(uv_m*(1000./.69),1.,fp_m/step_m,
        vec2f(step/.69,0),vec2f(0,step/.69),vec3f(step,0,0),vec3f(0,step,0),vec2f(0));
    let h = study_rock_height(f);
    let slope = (vec2f(hx,hy)-h+f.finish.micro_mm*jet.yz)/step;
    return StudyObservation(f.finish.color,slope,.001*(h+f.finish.micro_mm*jet.x),
        pow(f.finish.rough,4.)+f.finish.micro_mm*f.finish.micro_mm*jet.w
        +f.fabric.grain_var*f.finish.grain_gain*f.finish.grain_gain,vec2f(f.fabric.mica,f.fabric.quartz));
}

fn study_native_texel(q: vec2f,fp: f32,finish: u32) -> StudyObservation {
    return study_granite_texel(q,fp,finish);
}

fn study_fine_origin() -> vec2f { return vec2f(.089,.149); }
