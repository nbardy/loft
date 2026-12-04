fn study_granite_face(p: vec2f, fp_m: f32, finish: u32, landmark: bool) -> GraniteStudyFace {
    if finish == 1u { return aji_granite_face(vec3f(p,0),fp_m,landmark); }
    if !landmark {
        // Undressed land exposes the original interlocking coastal crystals.
        // No fragment of the photographed ledge may enter the repeating bank.
        let g = stone_fabric(1000.*p,3.2,1000.*fp_m);
        return GraniteStudyFace(g,StoneState(.84*g.pigment,0.,.62-.22*g.mica,
            .030-.013*g.mica,.66,0.));
    }
    return weathered_coastal_granite_face(vec3f(p,0),fp_m);
}
fn study_rock_height(f: GraniteStudyFace) -> f32 {
    return f.finish.height+f.finish.grain_gain*f.fabric.relief;
}
// Retain the original mineral contacts and weathered/chiselled face, including
// their grain relief. A physical chart step replaces the old screen-height
// differential; this exact observation also feeds the uncached control.
fn study_granite_observation(uv_m: vec2f, fp_m: f32, finish: u32, landmark: bool) -> StudyObservation {
    let step_m = max(.000042,.42*fp_m);
    let step = step_m*1000.;
    let f = study_granite_face(uv_m,fp_m,finish,landmark);
    let hx = study_rock_height(study_granite_face(uv_m+vec2f(step_m,0),fp_m,finish,landmark));
    let hy = study_rock_height(study_granite_face(uv_m+vec2f(0,step_m),fp_m,finish,landmark));
    let jet = mc_microrelief_differentials(uv_m*(1000./.69),1.,fp_m/step_m,
        vec2f(step/.69,0),vec2f(0,step/.69),vec3f(step,0,0),vec3f(0,step,0),vec2f(0));
    let h = study_rock_height(f);
    let slope = (vec2f(hx,hy)-h+f.finish.micro_mm*jet.yz)/step;
    return StudyObservation(f.finish.color,slope,.001*(h+f.finish.micro_mm*jet.x),
        pow(f.finish.rough,4.)+f.finish.micro_mm*f.finish.micro_mm*jet.w
        +f.fabric.grain_var*f.finish.grain_gain*f.finish.grain_gain,vec2f(f.fabric.mica,f.fabric.quartz));
}

fn study_granite_texel(q: vec2f,fp: f32,finish: u32) -> StudyObservation {
    return study_granite_observation(q,fp,finish,true);
}
fn granite_intact_texel(q: vec2f,fp: f32,finish: u32) -> StudyObservation {
    return study_granite_observation(q,fp,finish,false);
}
fn study_native_texel(q: vec2f,fp: f32,finish: u32) -> StudyObservation {
    return study_granite_texel(q,fp,finish);
}

fn study_fine_origin() -> vec2f { return vec2f(.089,.149); }
