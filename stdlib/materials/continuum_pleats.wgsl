// Closed 49.152 metre tissue chart. A phase is (d/dx, d/dy, value).
// All slopes are per metre. All windings make whole turns around x.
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
// profile.xy is the interval along the chart. Its last two components
// give the amount of longitudinal release and added cross hatching.
fn branching_pleats(chart:vec2f,foot:f32,inv:mat2x2f,anchor:f32,settings:vec4f,warp:vec2f,profile:vec4f,seed:u32,oblique:f32)->PleatField {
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
    let centre=3.*(angle-.176);
    let slack=warp.y*vec3f(3.*cycle*sin(centre),0.,1.-cos(centre));
    var muscle=vec3f(0.,1.,chart.y)+settings.z*lean+.22*arc+.23*broad+.047*tip+slack;
    let fine=vec3f(128.*cycle,-2.18,128.*cycle*chart.x-2.18*chart.y);
    var cross_weight=vec2f(settings.w,0.);
    if any(profile.zw!=vec2f(0.)) && profile.y>profile.x {
        let t=saturate((chart.y-profile.x)/(profile.y-profile.x));
        let blend=t*t*(3.-2.*t);
        let change=6.*t*(1.-t)/(profile.y-profile.x);
        let d=1.-cos(centre);
        let k=1./(1.+2.*d);
        let release=d*k;
        let side=3.*cycle*sin(centre)*k*k;
        muscle-=profile.z*vec3f(blend*side,change*release,blend*release);
        cross_weight+=profile.w*vec2f(blend,change);
    }
    var phase=(6.28318530718/settings.y)*muscle;
    var main_fold=vec3f(0.,0.,.78)+.52*breakage+.19*tip;
    var twig=vec3f(0.,0.,.39)+.52*tip-.24*breakage;
    if warp.x>0. {
        // Two unit-determinant shears of the periodic chart. Then
        // the integer map below has determinant 41. Each of those
        // sheets has one positive and one negative phase winding.
        let m=6.*angle+.74;
        let n=17.*angle+.56;
        let v=vec3f(cycle*(2.16*cos(m)+2.125*cos(n)),1.25663706144,
            1.25663706144*chart.y+.36*sin(m)+.125*sin(n));
        let u=vec3f(cycle,0.,angle)+.026*vec3f(2.*cos(2.*v.z+1.36)*v.xy,sin(2.*v.z+1.36));
        let p=11.*u-v;
        let q=19.*u+2.*v;
        let t=warp.x*(.5+.47*sin(p.z));
        let dt=warp.x*.47*cos(p.z)*p.xy;
        let z=vec2f(1.+t*(cos(q.z)-1.),t*sin(q.z));
        let dx=(cos(q.z)-1.)*dt-t*sin(q.z)*q.xy;
        let dy=sin(q.z)*dt+t*cos(q.z)*q.xy;
        let r=dot(z,z);
        let dr=2.*(z.x*dx+z.y*dy);
        // A phase singularity is a smooth free end of the height field
        // because its envelope vanishes quadratically. Never take arg(0).
        if r>1.e-12 {
            phase+=vec3f((z.x*dy-z.y*dx)/r,atan2(z.y,z.x));
        }
        main_fold=vec3f(dr*main_fold.z,0.)+r*main_fold;
        let f=.5+.5*cos(q.z+.81);
        let weight=mix(1.,.13+1.1*f*f,warp.x);
        let dw=-warp.x*1.1*f*sin(q.z+.81)*q.xy;
        twig=vec3f(dw*twig.z,0.)+weight*twig;
    }
    let a=pleat_band(phase,main_fold,foot,inv);
    // The envelope has a derivative even when the relief under it
    // is locally flat. Omitting it makes a visible line at the bend.
    let branches=cross_weight.x*twig+vec3f(0.,cross_weight.y*twig.z,0.);
    var b=pleat_band(fine+2.97*broad+1.67*breakage,branches,foot,inv);
    if oblique>0. {
        // Two scales follow the same unwrapped muscle. Using phase
        // after atan2 with fractional winding would leave a seam.
        // The branch envelopes exchange height and its derivative.
        let axis=vec3f(cycle,0.,angle);
        let base=muscle*(6.28318530718/settings.y);
        let braid=13.*axis+.18*base+1.31*broad+.42*tip;
        let w=.5+.5*sin(braid.z);
        let change=.5*cos(braid.z)*braid.xy*branches.z;
        let high=pleat_band(1.41*base+31.*axis+2.17*breakage,
                            w*branches+vec3f(change,0.),foot,inv);
        let low=pleat_band(2.27*base-47.*axis+3.24*broad+.93*tip,
                           (1.-w)*branches-vec3f(change,0.),foot,inv);
        // Sum the variance of the unresolved, decorrelated slopes.
        let scale=.74*oblique;
        b=PleatField((1.-oblique)*b.slope+scale*(high.slope+low.slope),
                     (1.-oblique)*b.trench+scale*(high.trench+low.trench),
                     (1.-oblique)*(1.-oblique)*b.lost+scale*scale*(high.lost+low.lost));
    }
    return PleatField(-settings.x*(a.slope+b.slope),a.trench+b.trench,settings.x*settings.x*(a.lost+b.lost));
}
fn pleat_profile(chart:vec2f,foot:f32,inv:mat2x2f,anchor:f32,settings:vec4f,warp:vec2f,profile:vec4f,seed:u32)->PleatField {
    return branching_pleats(chart,foot,inv,anchor,settings,warp,profile,seed,0.);
}
fn pleat_field(chart:vec2f,foot:f32,inv:mat2x2f,anchor:f32,settings:vec4f,warp:vec2f,seed:u32)->PleatField {
    return pleat_profile(chart,foot,inv,anchor,settings,warp,vec4f(0.,1.,0.,0.),seed);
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
