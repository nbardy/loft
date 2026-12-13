{{NOISE_SRC}}
{{FOLDS}}
{{RELIEF}}
fn phase()->vec3f {return {{MOTION}}();}
fn bosses(q:vec3f,mask:f32)->f32 {
    // Drive a single cosine lobe with distance to a jittered cell nucleus.
    // Its slope vanishes at the outer limit, avoiding repeated rows of studs.
    let cell=cells(q*vec3f(21.,24.,20.));
    let radial=min(.5,cell.y*(.97+.42*cell.z));
    let cluster=smoothstep(.21,.66,grain3(10.*q));
    return {{TUBERCLE}}(vec3f(radial,0,0),mask,1.,(.002+.005*cluster)*(.54+.46*cell.z));
}
fn walk()->vec4f {return {{GAIT_CONTROL}}();}
{{GAIT_MATH}}
{{STRIDE_SRC}}
{{MANTLE_SRC}}
fn footControls()->vec3f {return {{DIGITS}}();}
{{FEET_SRC}}
{{ANATOMY}}
{{FACE}}
{{TACK}}
fn localDir(w:vec3f)->vec3f {return vec3f(-w.z,w.y,w.x);}
fn localPoint(w:vec3f)->vec3f {return localDir(w)-vec3f(.36,0,0);}
{{ENGINE}}
