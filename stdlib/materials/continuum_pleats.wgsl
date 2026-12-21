// Closed 49.152 metre tissue chart. A phase is (d/dx, d/dy, value).
// All slopes are per metre. The cross-cuts have exactly 128 periods.
struct PleatField { slope:vec2f, trench:f32, lost:f32 }
fn pleat_noise(uv:vec2f,period:vec2i,key:u32)->vec3f {
    let t=tissue_field(uv,period,key);
    return vec3f(t.xy*vec2f(period)/49.152,t.z);
}
fn pleat_band(p:vec3f,env:vec3f,foot:f32,inv:mat2x2f)->PleatField {
    // cos^6(p/2). Integrate each wave with the variance of a box.
    let rate=vec3f(1.,2.,3.);
    let phase=rate*p.z;
    let gain=vec3f(15.,6.,1.)/32.;
    let wave2=rate*rate*dot(p.xy,p.xy);
    let resolved=exp(-wave2*(foot*foot/24.));
    let level=10./32.+dot(gain*resolved,cos(phase));
    let partial=-dot(rate*gain*resolved,sin(phase));
    let slope=level*env.xy+partial*env.z*p.xy;
    let k=transpose(inv)*p.xy;
    let e=rate*gain*env.z;
    let spread=.5*dot(k,k)*dot(e*e,1.-resolved*resolved);
    return PleatField(slope,env.z*level,spread);
}
fn pleat_field(chart:vec2f,foot:f32,inv:mat2x2f,anchor:f32,settings:vec4f,seed:u32)->PleatField {
    let cycle=6.28318530718/49.152;
    let uv=chart/49.152;
    let key=continuum_hash(seed+8137u);
    let angle=chart.x*cycle-anchor;
    let wave=3.*angle+.21*chart.y;
    let lean=vec3f(cos(angle),0.,sin(angle)/cycle);
    let arc=vec3f(vec2f(3.*cycle,.21)*cos(wave),sin(wave));
    let broad=pleat_noise(uv,vec2i(24,31),key+3u);
    let tip=pleat_noise(uv,vec2i(85,66),key+7u);
    let breakage=pleat_noise(uv,vec2i(49,94),key+13u);
    let muscle=vec3f(0.,1.,chart.y)+settings.z*lean+.22*arc+.23*broad+.047*tip;
    let fine=vec3f(128.*cycle,-2.18,128.*cycle*chart.x-2.18*chart.y);
    let a=pleat_band((6.28318530718/settings.y)*muscle,vec3f(0.,0.,.78)+.52*breakage+.19*tip,foot,inv);
    let b=pleat_band(fine+2.97*broad+1.67*breakage,settings.w*(vec3f(0.,0.,.39)+.52*tip-.24*breakage),foot,inv);
    return PleatField(-settings.x*(a.slope+b.slope),a.trench+b.trench,settings.x*settings.x*(a.lost+b.lost));
}
fn continuum_pleats(skin:Tissue,n:vec3f,along:vec3f,inv:mat2x2f,field:PleatField,amount:f32)->Tissue {
    let t=normalize(along-n*dot(along,n));
    let b=cross(t,n);
    let old=-vec2f(dot(skin.n,t),dot(skin.n,b))/max(.2,dot(skin.n,n));
    let g=old+amount*(transpose(inv)*field.slope);
    let d=saturate(amount*field.trench);
    let pigmented=skin.base*(1.-vec3f(.54,.67,.71)*d);
    let rough=continuum_fold_residual_variance(skin.rough,amount*amount*field.lost);
    return Tissue(pigmented,normalize(n-g.x*t-g.y*b),min(1.,rough),skin.moisture);
}
