fn study_granite_face(p: vec2f, fp_m: f32, finish: u32, landmark: bool) -> GraniteStudyFace {
    if landmark {
        if finish == 1u { return aji_granite_face(vec3f(p,0),fp_m,true); }
        return weathered_coastal_granite_face(vec3f(p,0),fp_m);
    }
    let aji = finish == 1u;
    let g = stone_fabric_with_mafics(1000.*p,select(6.6,3.8,aji),1000.*fp_m,true);
    let minerals = g.pigment-vec3f(.29,.281,.266);
    if aji {
        // Blunt, partly weathered strikes leave lower ridges, and the exposed
        // granitic bed is less blue where those ridges have worn away.
        var dressed = aji_granite_cut(vec3f(p,0),fp_m,false,g,.64);
        dressed.finish.color = max(vec3f(.025),dressed.finish.color+vec3f(.004,-.001,-.006)+.54*minerals);
        dressed.finish.grain_gain = .58;
        return dressed;
    }
    // Meter the exposed beds in linear reflectance before the film shoulder.
    // Keep the dark population distinct from the lighter quartz and feldspar.
    let mean = select(vec3f(.202,.195,.183),vec3f(.218,.208,.193),finish==2u);
    return GraniteStudyFace(g,StoneState(max(vec3f(.025),mean+1.02*minerals),0.,.68-.15*g.mica,
        .031-.011*g.mica,.85,0.));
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
