{{LATTICE_SRC}}
{{DERIVATIVES}}
{{WARP}}
{{FLOW}}
{{SPECTRA}}

@vertex fn screen(@builtin(vertex_index) i:u32) -> @builtin(position) vec4f {
    return vec4f(array(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[i],0,1);
}
const BREAKOUT = vec2f(-1.06,-1.74);
fn value_at(x: vec2f) -> f32 { return noised2(x).x; }
fn ellipse(p: vec2f, radii: vec2f) -> f32 {
    return (length(p/radii)-1.0)*min(radii.x,radii.y);
}
fn join(a: f32,b: f32,r: f32) -> f32 {
    let h = max(r-abs(a-b),0.0)/r;
    return min(a,b)-0.25*r*h*h;
}
fn reach(p: vec2f,a: vec2f,b: vec2f,ra: f32,rb: f32) -> f32 {
    let line = b-a;
    let t = clamp(dot(p-a,line)/dot(line,line),0.0,1.0);
    return length(p-a-line*t)-mix(ra,rb,t);
}
struct FlowBed { bank: f32, island: f32, wet: f32, shear: vec2f }
fn drainage(p: vec2f) -> FlowBed {
    let w = {{BEND}}(p*0.21+vec2f(3.12,9.17),0.64);
    let shear = {{CURRENT}}(p*0.41+vec2f(14.5,8.7));
    let skirt = vec2f(warp_octaves(p*1.4),warp_octaves(p*1.4+vec2f(6,15)));
    let q = p + 0.81*w.r+0.21*w.q+0.18*shear+.19*skirt;
    var bed = reach(q,vec2f(-1.05,-1.7),vec2f(-.35,1.5),.68,1.10);
    bed = join(bed,reach(q,vec2f(-.35,1.5),vec2f(.67,5.3),1.10,1.58),.55);
    bed = join(bed,reach(q,vec2f(.67,5.3),vec2f(-1.30,11.1),1.58,.83),.45);
    bed = join(bed,reach(q,vec2f(-1.30,11.1),vec2f(1.10,18.1),.83,1.32),.5);
    bed = join(bed,reach(q,vec2f(1.10,18.1),vec2f(2.30,36.5),1.32,.76),.65);
    bed = join(bed,reach(q,vec2f(2.30,36.5),vec2f(7.20,67.5),.76,.58),.3);
    bed = join(bed,reach(q,vec2f(.15,3.55),vec2f(1.77,.95),.83,.32),.57);
    bed = join(bed,reach(q,vec2f(-.69,.30),vec2f(-1.97,-.32),.79,.27),.31);
    bed = join(bed,reach(q,vec2f(-1.25,10.85),vec2f(-3.62,7.98),.77,.54),.38);
    bed = join(bed,reach(q,vec2f(-3.62,7.98),vec2f(-.45,4.15),.54,.24),.26);
    var island = ellipse(q-vec2f(.48,4.98),vec2f(.99,1.09));
    island = min(island,ellipse(q-vec2f(-.48,2.14),vec2f(.42,.63)));
    island = min(island,ellipse(q-vec2f(-.87,-.45),vec2f(.19,.32)));
    island = min(island,ellipse(q-vec2f(.92,15.7),vec2f(.43,1.17)));
    return FlowBed(max(bed,-island),island,w.value,shear);
}
// Differential rotation winds entrained skin around a local obstruction.
// The angle decays with radius; the material coordinate stays continuous.
fn overturn(p: vec2f, center: vec2f, radius: vec2f, turn: f32) -> vec2f {
    let d = (p-center)/radius;
    let angle = turn*exp(-dot(d,d));
    let c = cos(angle);
    let s = sin(angle);
    return center+radius*(mat2x2f(c,s,-s,c)*d);
}
struct LavaSkin { heat: f32, fold: f32, tear: f32, line: vec2f, slip: f32, hot_edge: f32 }
// Streamfunction coordinate of a uniform current past a circular cylinder,
// extended along an ellipse. A constant transverse coordinate wraps the island.
fn split_current(p: vec2f, center: vec2f, radius: vec2f) -> f32 {
    let d=(p-center)/radius;
    return (p.x-center.x)/max(1.,dot(d,d));
}
fn skin_at(p: vec2f,bed: FlowBed,fp: f32) -> LavaSkin {
    let l = (p-BREAKOUT)/.26;
    let a = vec2f(dot(l,vec2f(.854,-.52)),dot(l,vec2f(.52,.854)));
    let local = 1.0-smoothstep(.48,1.40,length(l));
    // A local breakout exposes melt between two curled lips inside the same flow.
    let side=p.x-split_current(p,vec2f(.48,4.98),vec2f(1.25,1.37))
                -split_current(p,vec2f(-.48,2.14),vec2f(.54,.90))
                -split_current(p,vec2f(-.87,-.45),vec2f(.31,.54));
    let regional = vec2f(p.y*.86,side*1.14)+.69*bed.shear;
    let tex = mix(regional,a,local);
    let w = {{BEND}}(tex*1.27+vec2f(8.17,3.32),.64);
    var line = tex + .18*w.q+.095*w.r;
    line = overturn(line,vec2f(.16,.045),vec2f(.28,.19),2.22);
    line = overturn(line,vec2f(-.37,-.08),vec2f(.175,.105),-2.64);
    line = overturn(line,vec2f(.50,-.21),vec2f(.13,.115),2.18);
    let dragged = vec2f(line.x*mix(3.4,1.7,local),line.y*mix(8.7,14.6,local)+1.23*value_at(3.3*line));
    let wick = value_at(dragged);
    let splinter = value_at(dragged*vec2f(4.7,3.3)+.48*w.r);
    let fibers = .70*wick+.30*splinter;
    let flank = tex.y+.095*w.r.y+.115*value_at(tex*3.7)+.039*(fibers-.5);
    let split = abs(flank)-(.096+.058*w.q.x+.061*value_at(tex*2.18+2.0));
    let rag = warp_octaves(p*12.8);
    let margin = bed.bank+.064*rag;
    let wet = mix(1.0-smoothstep(-max(fp,.009),max(fp,.009),margin),1.0,local);
    let toe = exp(-abs(margin+.014)*24.0)*wet;
    let plates = .57*wick+.20*splinter+.21*value_at(line*vec2f(3.2,6.7))+.17*w.r.y;
    let skinning = smoothstep(.36,.63,plates+.13*bed.wet);
    let wide_heat = .20+.32*skinning+.16*(splinter-.5)+.24*rag;
    let opening = 1.0-smoothstep(-.050,.027,split+.058*(fibers-.5));
    let inside = .62+.19*w.value+.38*(fibers-.5)-.28*smoothstep(.71,.91,splinter);
    let outside = .04+.43*smoothstep(.59,.84,fibers)*smoothstep(.22,.74,wick);
    let heat = wet*mix(wide_heat+.48*toe,mix(outside,inside,opening),local);
    let buckled = value_at(vec2f(line.x*5.4,line.y*34.0+2.3*wick));
    let fold = 0.57*wick+.25*buckled+.18*splinter;
    let broken = smoothstep(.12,.67,w.q.x+.50*(1.0-fold)+.31*rag)
               *smoothstep(.13,.42,1.0-heat);
    return LavaSkin(heat,fold,broken,line,w.r.x+.42*w.q.y,toe);
}
fn ground_height(p:vec2f) -> f32 {
    return .24*value_at(p*.63)+.055*value_at(p*2.8)+.018*value_at(p*8.7);
}
fn sky_color(ray:vec3f) -> vec3f {
    let horizon = exp(-4.2*abs(ray.y));
    let sunward = pow(clamp(.54+.65*ray.x+.22*ray.z,0.0,1.0),4.0);
    return mix(vec3f(.28,.42,.58),vec3f(.68,.76,.78),horizon)
           +sunward*horizon*vec3f(.48,.225,.061);
}
fn atmosphere(uv:vec2f,ray:vec3f) -> vec3f {
    let haze = warp_octaves(vec2f(uv.x*3.0,uv.y*11.0)+vec2f(9.2,7.1));
    let sky = sky_color(ray)*(.96+.089*haze);
    let ridge = .159-.041*value_at(vec2f(uv.x*3.7,3.2))-.012*warp_octaves(vec2f(uv.x*8.5,.23));
    let rock = warp_octaves(vec2f(uv.x*36.,uv.y*42.));
    let distant = mix(vec3f(.105,.139,.162),vec3f(.196,.216,.216),
                      clamp(.54+rock*.44-10.*(uv.y-ridge),0.,1.));
    return mix(sky,distant,smoothstep(ridge-.0009,ridge+.0009,uv.y));
}
fn roughness_foot(p:vec2f) -> f32 {
    return max(length(dpdx(p)),length(dpdy(p)));
}
// A rolled millimetre-scale skin. Heights in metres. Its sharp lip is also
// the thermal boundary, so a lifted plate can hide the melt behind it.
struct Surface { h: f32, heat: f32, rough: f32, fiber: f32, pit: f32, lid: f32 }
fn breakout_detail(p:vec2f) -> f32 {
    return 1.-smoothstep(.21,.36,length(p-BREAKOUT));
}
fn glass_uv(p:vec2f,sk:LavaSkin) -> vec2f {
    let local=breakout_detail(p);
    let dr = sk.line*(1000.0*mix(1.0,.26,local));
    let middle = value_at(vec2f(dr.x/20.0,dr.y/4.9)+vec2f(sk.slip*.71,sk.fold*1.9));
    let along = dot(p*1000.0,vec2f(.854,-.52));
    // Keep a common glass-drawing direction across torn and intact patches.
    let across = mix(dot(p*1000.0,vec2f(.52,.854)),dr.y,.72);
    return vec2f(along/7.9,(across+.75*middle+2.1*sk.slip)/1.5);
}
// Box-integrated periodic pulse. Its primitive advances by duty per cycle,
// so even a subpixel thread tends continuously to its coverage fraction.
fn streak_coverage(phase:f32,duty:f32,width:f32) -> f32 {
    let w=max(width,.035);
    let ab=phase+vec2f(-.5,.5)*w;
    let integral=floor(ab)*duty+min(fract(ab),vec2f(duty));
    return (integral.y-integral.x)/w;
}
fn surface(p:vec2f,bed:FlowBed,fp:f32,fiber_fp:f32) -> Surface {
    // Relief and thread scales belong to this physical breakout. Both cameras
    // can sample it; their screen footprints choose the surviving frequencies.
    let local=breakout_detail(p);
    let sk = skin_at(p,bed,fp);
    let mm = p*1000.0;
    let scale = mix(1.0,.26,local);
    let dr = sk.line*(1000.0*scale);
    let coarse = vec2f(dr.x/20.0,dr.y/4.9)+vec2f(sk.slip*.71,sk.fold*1.9);
    let middle = value_at(coarse);
    let flow_uv=glass_uv(p,sk);
    let fiber = {{GRIT}}(flow_uv,fiber_fp);
    let grit = {{GRIT}}(p*590.0,fp*590.0);
    let meso = bandlimit_weight(200.0,fp)*(middle-.5);
    let dragged = bandlimit_weight(145.0,fp)*(value_at(vec2f(dr.x/13.7,dr.y/6.8)+sk.fold*2.0)-.5);
    let plate = .63*meso+.37*dragged+.22*fiber.x;
    let lace = smoothstep(.07,.26,plate+.11*sk.slip);
    let open = smoothstep(.33,.60,sk.heat);
    let lid = mix(1.0-smoothstep(.20,.47,sk.heat),lace*.85,open);
    let tear = smoothstep(.41,.79,sk.tear+.42*value_at(sk.line*4.2+8.3)-.10);
    let grit_uv = mm/2.3+vec2f(middle,sk.fold);
    let cell = vec2i(floor(grit_uv));
    var d = 2.0;
    for (var j=-1; j<=1; j++) {
        for (var i=-1; i<=1; i++) {
            let ij = vec2i(i,j);
            let here = cell+ij;
            let jitter = vec2f(lattice(vec3i(here,25)),lattice(vec3i(here,52)));
            let delta = vec2f(ij)+.16+.68*jitter-fract(grit_uv);
            d = min(d,length(delta*vec2f(.91,1.24))+.20*lattice(vec3i(here,99)));
        }
    }
    let cluster = smoothstep(.26,.72,value_at(p*114.0)+.22*(middle-.5));
    let pit = (1.0-smoothstep(.11,.44,d))*tear*cluster*bandlimit_weight(430.0,fp);
    let skin_thread = smoothstep(.074,.24,plate+.13*sk.slip);
    let drawing=flow_uv.y*.41+1.57*value_at(flow_uv*vec2f(.22,.11))+.74*sk.fold;
    let thread=streak_coverage(drawing,.09+.12*middle,max(.08,fiber_fp*.70));
    let flakes=smoothstep(.39,.77,value_at(coarse*.71+vec2f(3.2,1.9))+.20*sk.slip);
    let T = sk.heat + .14*meso+.095*fiber.x+.093*grit.x-.23*open*skin_thread
           +.14*sk.hot_edge*(1.-local)+local*open*(.063-.31*thread*(.41+.59*flakes));
    let backing = mix(.065,.010,local)*(sk.fold+.13*sk.slip);
    let relief = mix(.017,.0048,local)*lid + backing*(.65+.35*lid)
                 +local*(.00048*fiber.x+.0018*meso-.0010*pit+.00048*tear*grit.y);
    return Surface(relief,T,tear,fiber.x+grit.y*.35,pit,lid);
}
fn resolve_skin(base:vec2f,bed:FlowBed,view:vec3f,fp:f32,fiber_fp:f32) -> vec2f {
    let drift = view.xz/view.y;
    // Front-to-back intersection of the local 26 mm slab, then refine the hit.
    var hi=.026;
    var lo=hi;
    for(var i=1; i<=16; i++) {
        lo=.026-.002*f32(i);
        if lo<=surface(base+drift*lo,bed,fp,fiber_fp).h { break; }
        hi=lo;
    }
    for(var i=0; i<4; i++) {
        let z=.5*(lo+hi);
        if z>surface(base+drift*z,bed,fp,fiber_fp).h { hi=z; } else { lo=z; }
    }
    return base+drift*(.5*(lo+hi));
}
fn lava_shade(point:vec2f,bed:FlowBed,fp:f32,view:vec3f,close:f32) -> vec3f {
    var p=point;
    let base_chart=glass_uv(p,skin_at(p,bed,fp));
    var fiber_fp=max(length(dpdx(base_chart)),length(dpdy(base_chart)));
    if close>.5 { p=resolve_skin(p,bed,view,fp,fiber_fp); }
    let hit_chart=glass_uv(p,skin_at(p,bed,fp));
    fiber_fp=max(length(dpdx(hit_chart)),length(dpdy(hit_chart)));
    let s=surface(p,bed,fp,fiber_fp);
    let eps=max(fp*.8,.00017);
    let ex=vec2f(eps,0);
    let dh=vec2f(surface(p+ex,bed,fp,fiber_fp).h-s.h,surface(p+ex.yx,bed,fp,fiber_fp).h-s.h)/eps;
    let ground=noised2(p*.63);
    let bank_ropes=1.0-smoothstep(.22,1.9,bed.bank);
    let terrain_slope=.151*ground.yz+.11*noised2(p*2.1).yz;
    let slope=terrain_slope+dh*mix(.16+.84*bank_ropes,1.,breakout_detail(p));
    let n=normalize(vec3f(-slope.x,1.,-slope.y));
    let light=normalize(vec3f(-.54,.62,.57));
    let refl=reflect(-view,n);
    let fresnel=.052+.948*pow(1.0-clamp(dot(n,view),0.,1.),5.);
    let dome=smoothstep(-.02,.66,refl.y);
    let glint=pow(max(0.,dot(refl,light)),mix(21.,6.,s.rough));
    let sky_break=smoothstep(-.31,.54,refl.x+refl.z+.21*refl.y);
    let silvery=(.025+1.1*fresnel)*dome*(.13+.87*sky_break);
    var visibility=1.0;
    if close>.5 {
        for (var i=1; i<=3; i++) {
            let run=.0028*f32(i*i);
            let block=(surface(p+run*light.xz,bed,fp,fiber_fp).h-s.h)/run;
            visibility=min(visibility,1.-.74*smoothstep(light.y-.22,light.y+.20,block));
        }
    }
    let char=1.-smoothstep(.21,.53,s.heat);
    let matte=mix(vec3f(.009,.012,.019),vec3f(.031,.028,.033),s.rough);
    let body=matte*(vec3f(.31,.39,.51)+vec3f(.75,.69,.60)*max(0.,dot(n,light)));
    let glass=(body+vec3f(.33,.43,.61)*(silvery+.24*glint)*(1.-.90*s.rough))
             *(1.-.66*s.pit)*visibility*clamp(.82+.37*s.fiber,.44,1.40);
    let T=clamp(s.heat,0.,1.);
    let ember=vec3f(1.04*smoothstep(.17,.62,T),.62*pow(smoothstep(.35,.85,T),1.75),
                    .032*pow(smoothstep(.64,.99,T),1.8));
    let bounce=vec3f(.062,.004,.001)*smoothstep(.07,.37,T)*char;
    let quiet = mix(.47+.53*bank_ropes,1.,breakout_detail(p));
    return quiet*glass*(.4+.6*char)+ember+bounce;
}
// Three finite columns seen along an eye ray. Optical depth ends at the
// receiver. Base extinction and wind displacement are in scene metres.
fn plume(ray:vec3f,eye:vec3f,t_hit:f32,source:vec2f,height:f32,width:f32) -> vec4f {
    let center = vec3f(source.x+height*.83,height*.50,source.y);
    let radius = height*1.9+width;
    let along = dot(center-eye,ray);
    let rad2 = radius*radius-dot(center-eye-ray*along,center-eye-ray*along);
    let chord = sqrt(max(rad2,0.0));
    let lo = max(0.0,along-chord);
    let hi = min(t_hit,along+chord);
    if hi<=lo { return vec4f(0,0,0,1); }
    let ds = (hi-lo)/22.0;
    var trans = 1.0;
    var light = vec3f(0);
    for (var i=0; i<22; i++) {
        let x = eye+ray*(lo+(f32(i)+.5)*ds);
        let h = (x.y-.12)/height;
        let r = width+height*.23*max(h,0.0);
        let wind_bend=vec2f(.37,.16)*(grain3(vec3f(1.9*h,source.x,source.y))-.5);
        let d = x.xz-source-height*(vec2f(1.43,.13)*h+wind_bend*h);
        let wind = x*vec3f(1.6,1.4,1.6)-frame.eye.w*vec3f(.10,.16,0);
        let n = grain3(wind);
        let turb = .62*n+.27*grain3(wind*2.9+2.1*n)+.11*grain3(wind*7.1);
        let billow = smoothstep(.38,.68,turb);
        let envelope = exp(-dot(d,d)/(r*r))*smoothstep(-.03,.10,h)*(1.0-smoothstep(.67,1.0,h));
        let scatter = 1.0-exp(-1.18*envelope*billow*ds);
        let back = smoothstep(.30,.73,turb+.18*h);
        light += trans*scatter*mix(vec3f(.25,.32,.38),vec3f(.86,.78,.65),back);
        trans *= 1.0-scatter;
    }
    return vec4f(light,trans);
}
@fragment fn lava(@builtin(position) px:vec4f) -> @location(0) vec4f {
    let size = vec2f(frame.size.xy);
    let uv = px.xy/size;
    let aspect = size.x/size.y;
    let macro_view = {{CAMERA}}()>.5;
    let eye = vec3f(0,3.05,-7.48);
    let ray = normalize(vec3f((uv.x-.5)*aspect*.91,(.162-uv.y)*.91,1.0));
    let down = max(.021,-ray.y);
    var travel = eye.y/down;
    for (var i=0; i<3; i++) {
        travel = (eye.y-ground_height(eye.xz+travel*ray.xz))/down;
    }
    var p = eye.xz+ray.xz*travel;
    var view = -ray;
    if macro_view {
        p = BREAKOUT+vec2f((uv.x-.5)*aspect,(.5-uv.y)*1.07)*.26;
        view = normalize(vec3f(-.21,.77,-.59));
    }
    let fp = roughness_foot(p);
    let bed = drainage(p);
    var color = lava_shade(p,bed,fp,view,select(0.,1.,macro_view));
    if !macro_view {
        let backdrop = atmosphere(uv,ray);
        let haze = 1.0-exp(-travel*.0058);
        color = mix(color,vec3f(.125,.142,.166),haze*.88);
        color = mix(backdrop,color,smoothstep(.181,.219,uv.y));
        let far = plume(ray,eye,travel,vec2f(-1.3,12.2),3.8,.68);
        let mid = plume(ray,eye,travel,vec2f(.57,6.0),5.25,.76);
        let near = plume(ray,eye,travel,vec2f(-.53,2.05),1.07,.21);
        color = ((color*far.a+far.rgb)*mid.a+mid.rgb)*near.a+near.rgb;
    }
    return vec4f(color,1);
}
