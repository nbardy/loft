fn controls()->vec4f {return {{SHAPE}}();}
fn mount()->vec3f {return {{DECK}}();}
fn strideSettings()->vec3f {return {{GAIT}}();}
fn wristJoin(a:f32,b:f32,m:f32)->f32 {return {{JOINT}}(a,b,m,.33,.14,.009,.51,4.);}
fn bevel(d:f32,plane:f32)->f32 {return {{PLANE}}(d,plane,.063,1.,.1);}
{{PLEATS}}
fn expressionSettings()->vec3f {return {{EXPRESSION}}();}
{{FACE}}
{{NOISE_SRC}}
{{DERMIS}}
{{BODY}}
fn rigShape()->vec3f {return {{RIG_SHAPE}}();}
fn processionSettings()->vec3f {return {{PROCESSION}}();}
{{RANK}}
{{RIG}}
{{ENGINE}}
