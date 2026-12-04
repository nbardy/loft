// These are the same three wood_face calls used in the original lighting
// study. Keep the colour, relief, orientation of the residual jet and its
// filtered energy together. Neither a compute thread nor a bounce has dpdx.
fn study_bark_texel(uv_m: vec2f, fp_m: f32, finish: u32) -> StudyObservation {
    let id = select(finish,3u,finish==2u); // The legacy third row is ash.
    let mm = uv_m*1000.;
    let pitch = max(fp_m*1000.,.001);
    let step = max(.065,.18*pitch);
    // The three physical probes give the same seven transformed filter
    // pitches used by the legacy screen adapter, including ribbon bends,
    // knot-compressed annual rings and the rotated chip bands.
    let charts = wood_charts(id,mm,fp_m);
    let x_charts = wood_charts(id,mm+vec2f(step,0),fp_m);
    let y_charts = wood_charts(id,mm+vec2f(0,step),fp_m);
    var bands: WoodPitches;
    for (var i=0u; i<7u; i++) {
        bands[i] = max(length(x_charts[i]-charts[i]),length(y_charts[i]-charts[i]))*pitch/step;
    }
    let f = wood_face(id,mm,bands,fp_m);
    let x = wood_face(id,mm+vec2f(step,0),bands,fp_m);
    let y = wood_face(id,mm+vec2f(0,step),bands,fp_m);
    let jet = mc_microrelief_differentials(f.fibre,f.micro_mm,pitch/step,
        x.fibre-f.fibre,y.fibre-f.fibre,vec3f(step,0,0),vec3f(0,step,0),vec2f(0));
    let slope = (vec2f(x.height,y.height)-f.height+jet.yz)/step;
    return StudyObservation(max(vec3f(.003),f.color),slope,.001*(f.height+jet.x),
        pow(f.rough,4.)+jet.w,vec2f(0));
}

fn study_native_texel(q: vec2f,fp: f32,finish: u32) -> StudyObservation {
    return study_bark_texel(q,fp,finish);
}

fn study_fine_origin() -> vec2f { return vec2f(0); }
