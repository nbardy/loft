// Load the same field as the beauty pass. Only the phase varies per thread.
// Query animal() directly so the saddle and marching escorts cannot register.
// These samples describe the animal carrying the standing commander.
const carriesRider = true;
var<private> stridePhase:f32;
fn controls()->vec4f {return vec4f(stridePhase,0.,{{SHAPE}}().zw);}
fn strideSettings()->vec3f {return {{GAIT}}();}
fn processionSettings()->vec3f {return {{PROCESSION}}();}
fn expressionSettings()->vec3f {return {{EXPRESSION}}();}
fn wristJoin(a:f32,b:f32,m:f32)->f32 {return {{JOINT}}(a,b,m,.33,.14,.009,.51,4.);}
fn bevel(d:f32,plane:f32)->f32 {return {{PLANE}}(d,plane,.063,1.,.1);}
{{PLEATS}}
{{FACE}}
{{NOISE_SRC}}
{{DERMIS}}
{{BODY}}
