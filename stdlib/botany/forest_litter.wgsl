// Local tangent geometry. Requires LeafPoint and rnd(), as in forest_litter.loft.
fn open_air_moss_tuft(seed:u32,shoot:u32,part:u32,uv:vec2f)->LeafPoint {
    let k=seed+shoot*131u;
    // Consecutive shoots occupy adjacent sectors for a tight shared hierarchy.
    let az=6.2831853*rnd(seed)+.391*(f32(shoot)+rnd(k+7u));
    let radial=vec3f(cos(az),0,sin(az));let up=vec3f(0,1,0);
    let r=.021*sqrt(rnd(k+13u));let root=r*radial;
    let h=.006+.016*rnd(k+31u)*(1.-.25*r/.021);
    let lean=radial*(.26+.56*rnd(k+43u));
    if part<3u {
        let t=uv.y;let a=2.0943951*(f32(part)+uv.x);
        let normal=vec3f(cos(a),0,sin(a));
        return LeafPoint(root+h*(up+lean)*t+h*mix(.031,.008,t)*normal,normal);
    }
    let rank=f32(part-3u)/6.;let a=6.2831853*rnd(k+59u)+2.399963*f32(part);
    let out=vec3f(cos(a),0,sin(a));let side=cross(up,out);
    let base=root+h*(up+lean)*rank;
    let tip=base+h*((up+lean)*.44+out*.98)*(.47-.16*rank);
    let mid=mix(base,tip,.43);let wing=side*(.0013+.0016*rnd(k+part*61u));
    let lower=select(base,mid+wing,uv.x>.5);let upper=select(mid-wing,tip,uv.x>.5);
    return LeafPoint(select(lower,upper,uv.y>.5),normalize(out+.84*up+.35*(uv.x-uv.y)*side));
}
fn fallen_twig_needle(length_m:f32,radius_m:f32,bend:f32,uv:vec2f)->LeafPoint {
    let t=uv.y;let a=6.2831853*uv.x;
    let axis=normalize(vec3f(bend*(1.-2.*t),.15*(1.-2.*t),1.));
    let side=normalize(cross(vec3f(0,1,0),axis));
    let n=cos(a)*side+sin(a)*cross(axis,side);
    let p=vec3f(bend*t*(1.-t),.15*t*(1.-t),t-.5)*length_m;
    return LeafPoint(p+vec3f(0,radius_m,0)+n*radius_m*(1.-.86*t*t),n);
}
fn wood_sorrel_leaflet(length_m:f32,uv:vec2f)->LeafPoint {
    let x=uv.x*2.-1.;let t=uv.y;
    let width=sin(2.29*t)*.67;let lobe=.77+.24*sin(3.14159265*abs(x));
    let p=vec3f(x*width,.18*t-.24*abs(x)*width+.07*sin(3.14*t),t*lobe);
    return LeafPoint(length_m*p,normalize(vec3f(.24*sign(x),1.,-.18-.21*cos(3.14*t))));
}
fn peeling_bark_ribbon(length_m:f32,half_width_m:f32,curl_m:f32,seed:u32,uv:vec2f)->LeafPoint {
    let t=uv.y;let x=2.*uv.x-1.;let phase=6.2831853*rnd(seed);
    let width=half_width_m*(1.-.85*t)*(.85+.15*cos(16.*t+phase));
    let roll=t*(rnd(seed+13u)-.5)*2.4;
    let side=vec3f(cos(roll),0,sin(roll));let face=vec3f(-sin(roll),0,cos(roll));
    let p=vec3f(.28*curl_m*(sin(4.*t+phase)-sin(phase)),length_m*t,curl_m*sin(2.12*t));
    return LeafPoint(p+width*(x*side+.45*(1.-abs(x))*face),
        normalize(face+.45*sign(x)*side-vec3f(0,2.12*curl_m*cos(2.12*t)/length_m,0)));
}

fn litter_fan_axis(t:f32,bend:f32)->vec3f {
    return vec3f(bend*(t*t-.2*t),.011+.069*t*(1.-t),t-.5);
}
fn shed_cedar_fan(length_m:f32,seed:u32,quad:u32,uv:vec2f)->LeafPoint {
    let bend=(rnd(seed)-.5)*.46;
    let x=uv.x*2.-1.;let up=vec3f(0,1,0);
    if quad<8u {
        let t=(f32(quad)+uv.y)/8.;
        return LeafPoint(length_m*(litter_fan_axis(t,bend)+vec3f(x*.012*(1.-.94*t),0,0)),up);
    }
    let arm=(quad-8u)/12u;let part=(quad-8u)%12u;
    let t=.08+.105*f32(arm/2u)+.038*f32(arm%2u);
    let root=litter_fan_axis(t,bend);let hand=select(-1.,1.,arm%2u==0u);
    let reach=(.17+.16*sin(3.14159*t))*(1.-.71*t)*(.64+.41*rnd(seed+arm*7u));
    let run=vec3f(hand*reach,.014,.06+.13*(1.-t));
    let side=normalize(cross(up,run));
    if part<2u {
        let u=(f32(part)+uv.y)*.5;
        return LeafPoint(length_m*(root+u*run+.008*(1.-.7*u)*x*side),up);
    }
    let k=part-2u;let at=.12+.177*f32(k/2u)+.057*f32(k%2u);
    let dir=normalize(normalize(run)+select(-.96,.96,k%2u==0u)*side+.14*up);
    let len=(.065-.031*at)*(.71+.43*rnd(seed+quad));let base=root+run*at;
    let tip=base+len*dir;let wing=.19*len*normalize(cross(up,dir));
    let mid=mix(base,tip,.43);
    let q=select(select(base,mid+wing,uv.x>.5),select(mid-wing,tip,uv.x>.5),uv.y>.5);
    return LeafPoint(length_m*q,normalize(up+.37*(uv.x-uv.y)*side));
}
