// Liturgical vestments, cast regalia and closed vanes. All surfaces enter the
// same depth buffers in the camera and the light view.
{{SHADOW_PCF}}
const TAU_H: f32 = 6.283185307;
const PI_H: f32 = 3.141592654;

fn dent(x: f32) -> f32 {
    let u = abs(fract(x)-0.5)*2.0;
    return u*u*u*u;
}
fn bez(a:vec3f,b:vec3f,c:vec3f,d:vec3f,t:f32)->vec3f {
    return mix(mix(mix(a,b,t),mix(b,c,t),t),mix(mix(b,c,t),mix(c,d,t),t),t);
}
fn panel(id:u32,u:f32,t:f32)->vec3f {
    let s = sin(PI_H*t);
    if id==0u { // Undergown drawn in at the waist, rising over the forward knee.
        let a = u*TAU_H;
        let gathers = .014*cos(a*10.+t*2.)+.021*cos(a*5.-t*3.5);
        let chest = .21*exp(-46.*(t-.16)*(t-.16));
        let xrad = .14+chest+.285*t*t+gathers;
        let zrad = .127+.095*exp(-30.*(t-.17)*(t-.17))+.136*t+gathers;
        return vec3f((-.02+.08*s)*t+xrad*sin(a),2.06-t*(1.64-.12*cos(a-.45))+.065*t*t*cos(7.*a)+.12*t*t*smoothstep(.1,.9,sin(a+.2)),-.04*t+zrad*cos(a));
    }
    if id==1u || id==2u { // Mantle and its separately cut feather capelet.
        let short = id==2u;
        let a = mix(.38+.58*t,6.11-.30*t,u);
        let flank = (.5-.5*sin(a));
        let back = .5-.5*cos(a);
        let wave = cos(a*9.+1.2*t+1.13*sin(3.*a-.8*t));
        let wave2 = cos(a*15.-1.8*t+.76*cos(5.*a));
        let folds = (.017+.041*t)*wave+(.008+.018*t)*wave2;
        let shoulder = smoothstep(.0,.16,t)*(1.-smoothstep(.18,.55,t));
        var rx = .166+.17*shoulder+.37*t+folds;
        var rz = .148+.061*shoulder+.16*t+.78*folds;
        var y = 2.055-.055*sin(a+.28)-t*(1.29+.53*flank+.15*back);
        let tear = .24*dent(3.1*u+.25)+.23*dent(8.0*u+.06)+.11*dent(17.0*u);
        y += t*t*t*(tear+.06*sin(a*5.+.9));
        var x = -.76*t*t*flank-.16*t*t*back+.046*t*t*sin(a*7.);
        var z = -.54*t*t*back+.068*t*t*wave;
        if short {
            rx = .165+.367*pow(max(t,0.0001),.66)+folds*.43;
            rz = .149+.185*t+.49*folds;
            y = 2.095-.045*sin(a)-t*(.43+.30*flank+.16*back)+t*t*(.08*cos(a*5.+.6)+.08*dent(7.6*u));
            x = -.05*t*t*flank; z = -.065*t*t;
        }
        return vec3f(x+rx*sin(a),y,z+rz*cos(a));
    }
    if id==3u { // The stole is suspended from one brass clasp, loose at its point.
        let w = 2.*u-1.;
        let width = .064+.055*sin(2.06*t)+.008*cos(7.*t)-.033*t*t*t;
        let zz = .177+.109*sin(t*PI_H*1.13)+.089*t+.017*(1.-w*w)+.017*cos(8.*w+2.5*t);
        return vec3f(-.028+.078*sin(5.9*t)-.06*t*t+w*width,2.015-1.48*t+.174*t*t*t*abs(w)+.049*w*t,zz);
    }
    if id==4u { // Open standing collar with an oblique lip and layered neck folds.
        let a = mix(.50,5.96,u);
        let r = .152+.095*(1.-t)*(1.-t)+.021*t+.014*sin(4.*a+6.*t);
        return vec3f(-.043*t+r*sin(a),1.9+.31*t+.093*t*(.5-.5*cos(a)),.036+.052*t+r*cos(a));
    }
    // Sleeves take different paths. Bell and lining meet at the rolled wrist.
    let right = id==5u;
    let sg = select(-1.,1.,right);
    let start = vec3f(sg*.235,1.91,.005);
    let b = select(vec3f(-.34,1.84,-.045),vec3f(.42,1.74,-.08),right);
    let c = select(vec3f(-.37,1.54,.13),vec3f(.41,1.39,.10),right);
    let end = select(vec3f(-.43,1.30,.20),vec3f(.722,1.608,.324),right);
    let axis = bez(start,b,c,end,t);
    let tangent = normalize(mix(mix(b-start,c-b,t),mix(c-b,end-c,t),t));
    let x = normalize(cross(tangent,vec3f(0.,0.,1.)));
    let z = normalize(cross(tangent,x));
    let a = TAU_H*u;
    let rad = .099+.048*sin(PI_H*t)+.029*t+.021*sin(5.*a+.9*t);
    let sag = select(.10,.21,right)*t*t*(.5+.5*dot(x*cos(a)+z*sin(a),vec3f(0.,-1.,0.)));
    return axis + rad*(x*cos(a)+z*.88*sin(a))-vec3f(0.,sag,0.);
}

fn lantern(p:vec3f)->vec3f {
    let a = .095*sin(1.6*frame.eye.w+.4);
    return vec3f(.695,2.735,.35)+vec3f(p.x*cos(a)-p.y*sin(a),p.x*sin(a)+p.y*cos(a),p.z);
}
fn lathe(p:vec3f,r:f32,h:f32,a:f32,t:f32)->vec3f {
    return p+vec3f(r*cos(a),h*t,r*sin(a));
}
fn jewel(id:u32,u:f32,t:f32)->vec3f {
    let a = u*TAU_H;
    let b = t*TAU_H;
    if id==0u { // Forged sickle. The convex back and hollow-ground edge meet at the tip.
        let center = bez(vec3f(.964,2.442,.35),vec3f(1.037,2.665,.35),vec3f(.666,2.88,.347),vec3f(.135,2.83,.36),t);
        let d = normalize(mix(mix(vec2f(.073,.223),vec2f(-.371,.215),t),mix(vec2f(-.371,.215),vec2f(-.531,-.05),t),t));
        let across = vec3f(-d.y,d.x,0.);
        let width = .068*(1.-t)+.073*sin(PI_H*t);
        let bevel = 1.-abs(cos(a));
        return center + across*width*(cos(a)+.16) + vec3f(0.,0.,sign(sin(a))*(.001+.022*bevel)*(1.-t));
    }
    if id>=1u && id<=4u { // Flattened oval chain links including the blade socket.
        let j=f32(id-1u);
        let ring = vec3f((.022+.006*cos(b))*cos(a),(.032+.006*cos(b))*sin(a),.006*sin(b));
        return lantern(vec3f(0.,-.068*j,0.)+select(ring,ring.zyx,id%2u==0u));
    }
    if id==5u || id==6u { // Pyramidal canopy and lobed brazier foot.
        let hex = 1./cos((fract(u*6.+.5)-.5)*TAU_H/6.);
        var r = (.012+.076*t*t+.012*sin(PI_H*t))*hex;
        var y = -.221-.102*t;
        if id==6u {r=(.018+.064*t+.013*sin(t*PI_H))*hex;y=-.574+.095*t;}
        return lantern(vec3f(r*cos(a),y,r*sin(a)));
    }
    if id>=7u && id<=12u {
        let angle = TAU_H*f32(id-7u)/6.;
        let rr = .081+.011*sin(t*PI_H);
        return lantern(vec3f((rr+.0057*cos(a))*cos(angle)-.006*sin(a)*sin(angle),-.480+.163*t,(rr+.0057*cos(a))*sin(angle)+.006*sin(a)*cos(angle)));
    }
    if id==13u { // Torsion of a single tongue within the open ironwork.
        let rr=.038*sin(PI_H*t)*(.45+.88*(1.-t));
        return lantern(vec3f(.018*t*t+rr*cos(a),-.485+.142*t,rr*sin(a)));
    }
    if id>=28u && id<34u { // Two chains hang in catenaries from each shoulder to the central pin.
        let sg=select(-1.,1.,(id-28u)%2u==1u);
        let row=f32((id-28u)/2u);
        let span=.24+.039*row;
        let sag=sin(PI_H*t)*(.035+.019*row);
        let tube=.0033+.0019*pow(abs(cos(t*PI_H*18.)),3.);
        return vec3f(-.01+sg*span*t,1.958+.033*t-.028*row*t-sag+tube*cos(a),.251-.073*t*t+.022*sin(PI_H*t)+tube*sin(a));
    }
    if id==14u {return lantern(lathe(vec3f(0.,-.588,0.),.017*sin(PI_H*t),.046,a,t));}
    // An oval openwork reliquary, two pinions and an elongated bone at its center.
    let chest=vec3f(-.010,1.923,.237);
    if id==15u || id==16u {
        let r=select(1.,.74,id==16u);
        let wire=select(.010,.004,id==16u);
        return chest+vec3f((r*.094+wire*cos(b))*cos(a),((.112+.006*cos(6.*a))*r+wire*cos(b))*sin(a),.010+wire*sin(b));
    }
    if id==17u {
        let r=.026*sin(PI_H*t)*(1.16-.45*t);
        return chest+vec3f(r*cos(a),-.079+.148*t,.012+r*sin(a));
    }
    if id>=18u && id<=23u {
        let j=f32((id-18u)%3u);let sg=select(-1.,1.,id>=21u);
        let rr=.013*sin(PI_H*t)+.002*(1.-t);
        return chest+vec3f(sg*(.005+.073*t-.012*j*t)+rr*cos(a),-.024+.023*j+(.024+.010*j)*t+.014*sin(PI_H*t)+rr*sin(a),.022+.008*sin(a));
    }
    // A succession of graduating pendant beads below the clasp.
    let j=f32(id-24u);let r=(.014-.0022*j)*sin(t*PI_H);
    return chest+vec3f(r*cos(a),-.10-.030*j+.025*t,.025+r*sin(a));
}

struct Plume { a:vec3f,b:vec3f,c:vec3f,d:vec3f,width:f32,thick:f32 }
fn folded_vane(i:u32)->Plume {
    if i<6u {
        let j=f32(i);let f=j/5.;let h=.105*sin(2.4*j+.8);
        return Plume(vec3f(-.11+.19*f,2.556-.045*f,.10-.16*f),vec3f(.01+.22*f,2.77+.18*(1.-f)+.22*h,-.07-.13*f),
          vec3f(.28+.25*f+h,2.77-.11*f+h,-.26-.18*f),vec3f(.36+.22*f+1.34*h,2.60-.16*f+1.43*h,-.37-.19*f),
          .026+.024*(1.-f)+.008*sin(j*3.),.008);
    }
    let j=f32((i-6u)%13u);let u=j/12.;
    let sg=select(-1.,1.,i>=19u);
    let ang=sg*(.32+2.65*u);let v=vec3f(sin(ang),0.,cos(ang));
    let run=.25+.21*sin(PI_H*u)+.049*cos(4.*j);
    let fall=.23+.18*sin(PI_H*u)+.080*sin(2.6*j)+select(.135,0.,sg>0.);
    let root = vec3f(-.04,2.085,.014)+v*.147;
    let end = root + run*v + vec3f(-.055,-fall,-.14);
    return Plume(root,root+v*.162+vec3f(0.,.018,0.),end-v*.034+vec3f(.040,.16,.055),end,.053+.018*sin(PI_H*u),.020);
}
// The occipital sprays share their insertion. Their blades turn into the
// prevailing wind while two short nape feathers follow the skull backward.
const CREST=array<Plume,6>(
    Plume(vec3f(-0.058,2.585,0.1),vec3f(-0.035,2.81,0.075),vec3f(-0.29,2.965,-0.12),vec3f(-0.655,2.92,-0.192),0.05,0.009),
    Plume(vec3f(-0.071,2.595,0.093),vec3f(-0.12,2.85,0.075),vec3f(-0.282,3.007,-0.078),vec3f(-0.43,3.045,-0.142),0.036,0.008),
    Plume(vec3f(-0.038,2.58,0.071),vec3f(-0.018,2.784,0.032),vec3f(-0.286,2.86,-0.115),vec3f(-0.604,2.789,-0.192),0.044,0.01),
    Plume(vec3f(-0.013,2.566,0.043),vec3f(0.055,2.74,-0.012),vec3f(-0.091,2.906,-0.091),vec3f(-0.232,2.977,-0.144),0.033,0.009),
    Plume(vec3f(0.007,2.542,0.016),vec3f(0.098,2.733,-0.049),vec3f(0.133,2.794,-0.212),vec3f(0.082,2.811,-0.334),0.039,0.009),
    Plume(vec3f(0.025,2.53,-0.018),vec3f(0.137,2.688,-0.083),vec3f(0.22,2.693,-0.204),vec3f(0.242,2.654,-0.324),0.034,0.008)
);
// From the sternum to the back: insertion angle, radial reach, fall, vane width.
const FLIGHT=array<vec4f,8>(
    vec4f(0.46,0.255,0.455,0.065),
    vec4f(0.78,0.426,0.638,0.079),
    vec4f(1.06,0.595,0.608,0.087),
    vec4f(1.36,0.735,0.453,0.096),
    vec4f(1.62,0.855,0.286,0.095),
    vec4f(1.93,0.835,0.142,0.085),
    vec4f(2.36,0.614,0.312,0.091),
    vec4f(2.78,0.448,0.493,0.081)
);
fn spread_vane(i:u32)->Plume {
    if i<6u { return CREST[i]; }
    let j=(i-6u)%13u;
    let right=i>=19u;
    let sign_x=select(-1.,1.,right);
    let covert=j>=8u;
    let slot=select(j,min(((j-8u)*7u+2u)/4u,7u),covert);
    let spec=FLIGHT[slot];
    let phase=f32(slot);
    let ang=spec.x+select(0.,.087,covert)+select(0.,.054*sin(2.*phase),right);
    let radial=vec3f(sign_x*sin(ang),0.,cos(ang));
    let root=vec3f(-.04,2.082,.014)+radial*select(.174,.133,covert);
    let lever=select(.96,.59,right)*select(1.,.76,covert);
    let reach=spec.y*lever;
    let fall=(spec.z+select(0.,.084,right))*select(1.,.79,right)*select(1.,.51,covert);
    let rake=select(-.10,-.061,covert)*select(1.,.68,right);
    let para=vec3f(sign_x*cos(ang),0.,-sin(ang));
    let sweep=(.08+.07*sin(ang))*lever;
    let cover_face=select(0.,.086*sin(ang),covert);
    let tip=root+radial*reach+para*sweep+vec3f(0.,-fall,rake+cover_face);
    let lift=select(.104,.147,covert);
    let b=root+radial*reach*.36+vec3f(0.,lift,.023);
    let c=tip-radial*reach*.24-para*(sweep*.39)+vec3f(0.,.17+.09*fall,.044);
    return Plume(root,b,c,tip,spec.w*select(1.13,.95,right)*select(1.,1.12,covert),select(.012,.015,covert));
}
fn vane(i:u32)->Plume {
    let fold=folded_vane(i);let fan=spread_vane(i);let t={{SPREAD}}(frame.eye.w);
    return Plume(mix(fold.a,fan.a,min(1.,t)),mix(fold.b,fan.b,t),mix(fold.c,fan.c,t),mix(fold.d,fan.d,t),
        mix(fold.width,fan.width,min(1.,t)),mix(fold.thick,fan.thick,min(1.,t)));
}
fn vane_tan(p:Plume,t:f32)->vec3f {
    return normalize(mix(mix(p.b-p.a,p.c-p.b,t),mix(p.c-p.b,p.d-p.c,t),t));
}
struct Vert {
    @builtin(position) clip:vec4f, @location(0) p:vec3f, @location(1) n:vec3f,
    @location(2) uv:vec2f, @location(3) @interpolate(flat) id:u32, @location(4) axis:vec3f,
}
fn vertex(p:vec3f,n:vec3f,uv:vec2f,id:u32,axis:vec3f)->Vert {
    return Vert(frame.view_proj*vec4f(p,1.),p,n,uv,id,normalize(axis+vec3f(1e-14)));
}
fn corner(k:u32)->vec2u {
    let c=k%6u;
    return vec2u(select(0u,1u,c==1u || c==2u || c==4u),select(0u,1u,c==2u || c>=4u));
}
const PANEL_COUNT:u32=7u;
const REGALIA_COUNT:u32=34u;
const PANEL_VERTS:u32=96u*24u*6u;
const REGALIA_VERTS:u32=36u*12u*6u;
const VANE_VERTS:u32=12u*40u*6u;
@vertex fn vs_vestments(@builtin(vertex_index) vid:u32)->Vert {
    if vid<PANEL_COUNT*PANEL_VERTS {
        let id=vid/PANEL_VERTS;let q=(vid%PANEL_VERTS)/6u;
        let uv=vec2f(vec2u(q%96u,q/96u)+corner(vid))/vec2f(96.,24.);
        let u=uv.x;let t=clamp(uv.y,.0006,.9994);
        let du=panel(id,u+.0004,t)-panel(id,u-.0004,t);
        let dt=panel(id,u,t+.0004)-panel(id,u,t-.0004);
        return vertex(panel(id,u,uv.y),normalize(cross(du,dt)+vec3f(1e-14)),uv,id,dt);
    }
    let offset=vid-PANEL_COUNT*PANEL_VERTS;
    if offset<REGALIA_COUNT*REGALIA_VERTS {
        let id=offset/REGALIA_VERTS;let q=(offset%REGALIA_VERTS)/6u;
        let uv=vec2f(vec2u(q%36u,q/36u)+corner(vid))/vec2f(36.,12.);
        let u=uv.x;let t=clamp(uv.y,.001,.999);
        let du=jewel(id,u+.0006,t)-jewel(id,u-.0006,t);
        let dt=jewel(id,u,t+.0006)-jewel(id,u,t-.0006);
        return vertex(jewel(id,u,uv.y),normalize(cross(du,dt)+vec3f(1e-14)),uv,16u+id,dt);
    }
    let k=offset-REGALIA_COUNT*REGALIA_VERTS;
    let i=k/VANE_VERTS;let q=k%VANE_VERTS/6u;
    let ij=vec2u(q%12u,q/12u)+corner(vid);
    let uv=vec2f(ij)/vec2f(12.,40.);
    let g=vane(i);
    var tangent=vane_tan(g,0.);
    let radial=select(vec3f(g.a.x,0.,g.a.z),vec3f(.30,.55,1.),i<6u);
    let spread=clamp({{SPREAD}}(frame.eye.w),0.,1.);
    // The shoulder vanes cant forward at the collar. Counter-rotate the rear pair
    // so the reverse view also sees overlapping blades with intact outer gaps.
    var broadside=radial;
    if i>=6u {
        let rear=smoothstep(.38,.68,-normalize(radial).z);
        let front=normalize(vec3f(radial.x*.42,.30,1.));
        let back=normalize(vec3f(radial.x*.90,.57,-.86));
        broadside=normalize(mix(front,back,rear));
    }
    var axis=normalize(cross(tangent,normalize(mix(normalize(radial),broadside,spread))));
    // A shortest-arc transport per ring keeps the thin vane from twisting at the crest.
    for(var j=1u;j<=ij.y;j++) {
        let next=vane_tan(g,f32(j)/40.);
        let turn=cross(tangent,next);
        axis=normalize(axis+cross(turn,axis)+cross(turn,cross(turn,axis))/max(.001,1.+dot(tangent,next)));
        tangent=next;
    }
    let t=uv.y;let a=uv.x*TAU_H;let cs=cos(a);let sn=sin(a);
    let pin=f32(i);let roll=spread*(.12*sin(1.7*pin)+(.27*cos(pin*.89)-.10)*t);
    let width_axis=axis*cos(roll)+cross(tangent,axis)*sin(roll);
    let face=normalize(cross(width_axis,tangent));
    let baseline=pow(max(.00001,sin(PI_H*t)),.74)*(1.31-.68*t);
    let leaf=pow(max(.00001,sin(PI_H*t)),.80)*(1.22-.47*t);
    let crest_leaf=pow(max(.00001,sin(PI_H*t)),.87)*(1.37-.80*t);
    let taper=mix(baseline,select(leaf,crest_leaf,i<6u),spread);
    let old_notch=1.-.45*dent(5.*t+.38*pin+.17*sign(cs)+.18*sin(14.*t+pin))*smoothstep(.34,.55,t);
    // A broken barb makes a wedge on one edge of the vane; the shaft stays continuous.
    let broken=.50+.27*fract(pin*.618)+.094*sign(cs);
    let split=1.-smoothstep(.003,.044,abs(t-broken));
    let nick=1.-smoothstep(.004,.030,abs(t-broken-.15));
    let blade=1.-.30*split-.15*nick;
    let gauge=mix(old_notch,blade*(1.+.18*cs),spread);
    let width=g.width*taper*gauge;
    let keel=.61*pow(max(1.-abs(cs),0.),2.);
    let arch=mix(.45,.66,spread);
    let depth=sn*(1.+spread*keel)+arch*cs*cs;
    let p=bez(g.a,g.b,g.c,g.d,t)+width_axis*(cs*width)+face*(g.thick*taper*depth);
    let dd=cs*(1.+spread*keel)+sn*spread*1.22*(1.-abs(cs))*sign(cs)*sn-2.*arch*cs*sn;
    let n=normalize(width_axis*g.thick*dd+face*(sn*g.width*gauge)+vec3f(1e-13));
    return vertex(p,n,uv,64u+i,tangent);
}
@fragment fn fs_shadow() {}
struct Frag { @location(0) color:vec4f, @location(1) vis:vec2u }
fn fiber_hash(p:vec2f)->f32 {
    let q=fract(vec3f(p.xyx)*vec3f(.1031,.1030,.0973));
    let k=q+dot(q,q.yzx+33.33);
    return fract((k.x+k.y)*k.z);
}
fn fiber_noise(p:vec2f)->f32 {
    let k=floor(p);let f=fract(p);let w=f*f*(3.-2.*f);
    return mix(mix(fiber_hash(k),fiber_hash(k+vec2f(1.,0.)),w.x),
        mix(fiber_hash(k+vec2f(0.,1.)),fiber_hash(k+vec2f(1.,1.)),w.x),w.y);
}
fn filament(phase:f32,footprint:f32)->f32 {
    return cos(phase)*(1.-smoothstep(.90,3.14,abs(footprint)));
}
// On the vanes, differential diagnostics use the change of the interpolated
// geometric normal per world metre. Work in the tangent plane to remove perspective.
fn vane_diagnostic(i:Vert,mode:f32,normal:vec3f)->vec3f {
    let tangent=normalize(i.axis-normal*dot(i.axis,normal));
    let lateral=cross(normal,tangent);
    let dx=dpdx(i.p);let dy=dpdy(i.p);
    let nx=dpdx(normal);let ny=dpdy(normal);
    let u=vec2f(dot(dx,tangent),dot(dx,lateral));
    let v=vec2f(dot(dy,tangent),dot(dy,lateral));
    let jac=u.x*v.y-u.y*v.x;
    let inv=select(-1.,1.,jac>=0.)/max(abs(jac),1e-12);
    let nt=(nx*v.y-ny*u.y)*inv;
    let nl=(ny*u.x-nx*v.x)*inv;
    let a=dot(nt,tangent);let c=dot(nl,lateral);
    let b=.5*(dot(nl,tangent)+dot(nt,lateral));
    let key=max(0.,dot(normal,normalize(frame.sun.xyz)));
    let form=.66+.20*key+.12*normal.y;
    if mode>5. {return vec3f(.28,.295,.301)*form;}
    if mode<3. {
        let h=.5*(a+c);
        return form*mix(vec3f(.29,.29,.27),select(vec3f(.075,.29,.66),vec3f(.77,.43,.15),h>0.),smoothstep(1.0,29.,abs(h)));
    }
    let angle=.5*atan2(2.*b,a-c+1e-10);
    let d=vec2f(cos(angle),sin(angle));
    let screen=vec2f(v.y*d.x-v.x*d.y,u.x*d.y-u.y*d.x)*inv;
    let line=screen/max(length(screen),1e-10);
    let cell=fract(i.clip.xy/11.)-.5;
    let across=abs(dot(cell,vec2f(-line.y,line.x)));
    let ink=(1.-smoothstep(.065,.15,across))*(1.-smoothstep(.26,.43,abs(dot(cell,line))));
    return form*mix(vec3f(.095,.12,.15),mix(vec3f(.17,.66,.73),vec3f(.93,.60,.26),abs(d.x)),
         ink*smoothstep(.9,7.,abs(a-c)+2.*abs(b)));
}
// Each pair of barb rows meets on the rachis. Their spacing follows the
// insertion along that shaft, so the bands bend as the vane tapers.
fn feather_color(i:Vert,n:vec3f,gn:vec3f,eye:vec3f,sun:vec3f,
                 lamp:vec3f,d2:f32,shadow:f32,look:vec4f)->vec3f {
    let pin=f32(i.id-64u);
    let t=i.uv.y;
    let s=cos(i.uv.x*TAU_H);let side=select(-1.,1.,s>=0.);
    let flank=abs(s);
    let crest=i.id<70u;
    let finish={{FEATHER}}(frame.eye.w);
    let gain=finish.x;
    let covert=!crest && (i.id-70u)%13u>=8u;
    let matte=select(0.,finish.y,covert);
    let seed=vec2f(pin*.827+8.4,side*13.72);
    let lean=.82+.28*fiber_hash(seed);
    let fan=pow(max(.0001,sin(PI_H*t)),.68);
    let at=t-lean*fan*(.144*flank+.053*flank*flank);
    let curl=at+.025*(fiber_noise(vec2f(at*6.7,seed.x+seed.y))-.5)
        +.009*flank*sin(at*18.+seed.x);
    // Centimetre-scale bundles remain legible after the individual filaments
    // pass below Nyquist. Filter the actual projected phase on both charts.
    let group_coord=curl*(8.2+2.7*fiber_hash(seed+5.3));
    let coarse=fiber_noise(vec2f(group_coord,seed.x+seed.y));
    let packet=filament(TAU_H*(group_coord+.24*coarse),fwidth(TAU_H*(group_coord+.24*coarse)));
    let small_bundle=fiber_noise(vec2f(curl*22.7+seed.y,seed.x));
    let splay=(small_bundle-.5)*flank*.79;
    let fine_phase=TAU_H*(curl*(47.+21.*fiber_hash(seed+2.1))+.49*coarse+.33*small_bundle+splay);
    let fine=cos(fine_phase)*exp(-.043*fwidth(fine_phase)*fwidth(fine_phase));
    let open_barb=smoothstep(.064,.46,flank)*smoothstep(.025,.23,t);
    let grain=gain*(.25*packet+.79*(coarse*2.-1.)+.34*(small_bundle*2.-1.))*open_barb;
    // Follow the barbs that terminate in the two actual edge notches. The
    // separation tapers toward the shaft where the vane is still zipped.
    let notch=.50+.27*fract(pin*.618)+.094*side;
    let origin=notch-lean*.197*pow(max(.001,sin(PI_H*notch)),.68);
    let second=min(.995,notch+.15);
    let origin2=second-lean*.197*pow(max(.001,sin(PI_H*second)),.68);
    let tear_width=(.002+.007*flank)*mix(.75,1.15,coarse);
    let footprint=max(.0001,.52*fwidth(at));
    let tear_distance=min(abs(at-origin),abs(at-origin2)*1.4);
    let tear=(1.-smoothstep(max(0.,tear_width-footprint),tear_width+footprint,tear_distance))
        *min(1.,tear_width/footprint)*smoothstep(.48,.9,flank);
    let comb=smoothstep(.43,.83,small_bundle)*smoothstep(.22,.66,flank)*(1.-.7*tear);
    let axis=normalize(i.axis-gn*dot(i.axis,gn));
    let across=normalize(cross(axis,gn))*select(-1.,1.,sin(i.uv.x*TAU_H)>=0.);
    let barb=normalize(axis*(.70+.23*t)+across*side*(.43+.32*fan+.23*coarse+.12*small_bundle));
    let lift=normalize(cross(n,barb));
    let micro=normalize(n+lift*(.25*grain+.14*gain*fine*open_barb)
                        +axis*(.13*gain*(coarse-.5)) + across*side*(.11*comb));
    let h_sun=normalize(eye+sun);let h_lamp=normalize(eye+lamp);
    let sky_dir=normalize(vec3f(-.53,.73,.53));
    let h_sky=normalize(eye+sky_dir);
    let shade=mix(.56,1.,smoothstep(.06,.68,t));
    let variation=.83+.29*fiber_hash(vec2f(pin,31.));
    let primary=mix(vec3f(.047,.063,.080),vec3f(.109,.134,.154),smoothstep(.10,.84,t));
    let plume=mix(vec3f(.064,.076,.091),vec3f(.177,.208,.215),smoothstep(.12,.77,t));
    let weather=vec3f(.051,.052,.044)*comb*smoothstep(.32,.82,t);
    let pigment=(select(primary,plume,crest)*variation+weather)
        *(1.+.35*grain+.14*gain*fine*(.30+.70*small_bundle)*open_barb);
    let moon=max(dot(micro,sun),0.)*shadow*look.y;
    let lambert=max(dot(micro,lamp),0.)*look.x/(.30+d2);
    let sky=max(dot(micro,sky_dir),0.);
    let diffuse=vec3f(.162,.189,.219)+vec3f(.240,.335,.438)*sky
                +vec3f(.72,.93,1.17)*moon+vec3f(1.21,.72,.355)*lambert;
    // A barb's long-axis Ward lobe turns with the vane, distinct from the
    // grazing velvet sheen on its neighbour. The sky is a broad area source.
    let rough=mix(11.,32.,clamp(.35+.48*coarse+.14*grain,0.,1.));
    let spec_sky=exp(-rough*.55*pow(abs(dot(barb,h_sky)),2.))
                *pow(max(.001,dot(micro,h_sky)),3.);
    let spec_moon=exp(-rough*pow(abs(dot(barb,h_sun)),2.))
                *pow(max(.001,dot(micro,h_sun)),5.);
    let spec_lamp=exp(-rough*pow(abs(dot(barb,h_lamp)),2.))
                *pow(max(.001,dot(micro,h_lamp)),5.);
    let glaze=(.62+.38*coarse+.16*comb)*(1.+.42*grain+.19*gain*fine*open_barb);
    let spec=glaze*(vec3f(.064,.104,.129)*spec_sky*(.25+.75*sky)
             +vec3f(.19,.34,.43)*moon*spec_moon+vec3f(.225,.155,.094)*lambert*spec_lamp);
    let gauge=mix(.072,.023,t);
    let aa=max(.001,.52*fwidth(s));
    let shaft=(1.-smoothstep(max(0.,gauge-aa),gauge+aa,flank))*min(1.,gauge/aa)
             *(1.-smoothstep(.80,.985,t));
    let shaft_n=normalize(n+across*clamp(s/gauge,-1.,1.)*.98);
    let keratin=mix(vec3f(.192,.162,.116),vec3f(.235,.247,.238),t);
    let shaft_sky=max(0.,dot(shaft_n,sky_dir));
    let shaft_moon=max(0.,dot(shaft_n,sun))*look.y*shadow;
    let shaft_lamp=max(0.,dot(shaft_n,lamp))*look.x/(.3+d2);
    let rachis=keratin*(vec3f(.19,.224,.256)+vec3f(.29,.39,.47)*shaft_sky
                        +vec3f(.74,.94,1.12)*shaft_moon+vec3f(1.10,.72,.38)*shaft_lamp)
             +vec3f(.12,.128,.121)*pow(max(.001,dot(shaft_n,h_sky)),12.);
    let backlit=max(-dot(micro,sun),0.)*shadow*look.y;
    let edge=pow(flank,6.)*smoothstep(.32,.83,t);
    // The shorter coverts have a dark, velvety web over the smoother primary shafts.
    let sheet=pigment*diffuse*(1.-.50*tear)*mix(1.,.53+.12*t,matte)
            +spec*(1.-.88*tear)*mix(1.,.32+.16*t,matte);
    return shade*(mix(sheet,rachis,shaft)+vec3f(.026,.046,.054)*edge*backlit);
}
@fragment fn fs_vestments(i:Vert)->Frag {
    let eye=normalize(frame.eye.xyz-i.p);let sun=normalize(frame.sun.xyz);
    let gn=normalize(i.n);
    let n=select(-gn,gn,dot(gn,eye)>0.);
    if {{AOV_MODE}}u==1u {return Frag(vec4f(.5+.5*n,1.),vec2u(0x77770200u+i.id,0u));}
    let id=i.id;let uv=i.uv;
    let mode={{VIZ}}(frame.eye.w);
    if mode>1. {
        let overlay=vane_diagnostic(i,mode,gn);
        if id>=64u {
            return Frag(vec4f(overlay,1.),vec2u(0x77770200u+id,bitcast<u32>(length(frame.eye.xyz-i.p))));
        }
    }
    let flame=lantern(vec3f(0.,-.415,0.));
    let l=flame-i.p;let lamp=normalize(l);let lambert=max(0.,dot(n,lamp));
    let lights={{LOOK}}(frame.eye.w);
    let ctrl=vec4f(lights.x*{{APERTURE}}(i.p,frame.eye.w),lights.yzw);
    let fall=(.055+.945*lambert)/(.28+dot(l,l));
    // Warm return from the stole lifts the nearby hand and folds below the cup.
    let bounce=vec3f(.57,.32,.19)*(lights.x-ctrl.x)*(.50+.50*max(n.z,0.))/(.72+dot(l,l));
    let sh=vol_shadow_map_pcf(i.p,n,sun,0.,i.clip.xy,3.2);
    let key=max(0.,dot(n,sun))*sh;
    let fres=pow(max(.001,1.-dot(eye,n)),3.);
    let cool=vec3f(.155,.203,.281)*(.70+.30*n.y)+vec3f(.71,.99,1.34)*key*ctrl.y;
    let warm=vec3f(1.46,.74,.31)*fall*ctrl.x;
    let tangent=normalize(i.axis);
    let phase_u=fwidth(uv.x);let phase_v=fwidth(uv.y);
    let half_m=normalize(eye+sun);let half_f=normalize(eye+lamp);
    var color=vec3f(0.);
    if id<16u {
        var base=vec3f(.081,.087,.132);
        if id==0u {base=vec3f(.072,.056,.059);}
        if id==2u {base=vec3f(.082,.081,.111);}
        if id==3u {base=vec3f(.207,.030,.043);}
        if id==4u {base=vec3f(.092,.048,.052);}
        let border=min(uv.x,1.-uv.x);
        let cloth_angle=uv.x*TAU_H;
        let fold=.5+.5*cos(cloth_angle*8.+.76*sin(cloth_angle*3.)+uv.y*1.5);
        let roll=.5+.5*dot(n,normalize(vec3f(-.55,.53,.78)));
        let nap=fiber_noise(uv*vec2f(31.,48.)+vec2f(f32(id),3.));
        let slub=filament(uv.y*890.+2.3*sin(cloth_angle*23.),phase_v*890.);
        let cross_twist=filament(uv.x*1320.+3.*sin(uv.y*271.),phase_u*1320.);
        let weft=.5+.5*slub;
        base*=1.+ctrl.w*(.22*(nap-.5)+.047*slub+.031*cross_twist);
        let worn=smoothstep(.73,.97,uv.y)*(.5+.5*sin(cloth_angle*9.+sin(uv.y*25.)));
        let ash=vec3f(.105,.102,.100);
        base=mix(base,ash,.31*worn*ctrl.w);
        // Embroidery follows the cut of each panel. A pair of biased stems
        // meets in a pointed iris; the narrow crimson channels stay quiet.
        let thread=select(vec3f(.158,.115,.067),vec3f(.330,.201,.091),id==3u);
        let seam=select(0.,1.-smoothstep(.003,.008,abs(border-.028)),id==1u || id==2u || id==3u);
        let hem=select(0.,1.-smoothstep(.001,.006,abs(uv.y-.926)),id==1u || id==2u || id>=4u);
        let innerHem=1.-smoothstep(.002,.006,abs(uv.y-.90));
        var embroidery=max(seam,hem)*.80;
        if id==3u {
            let x=abs(uv.x-.5)*2.;
            let unit=fract(uv.y*6.4);
            let scroll=.13+.49*sin(PI_H*unit)*sin(PI_H*unit);
            let stem=(1.-smoothstep(.013,.049,abs(x-scroll)))*smoothstep(.04,.20,unit);
            let branch=(1.-smoothstep(.018,.060,abs(x-(.13+.69*unit))))*(1.-smoothstep(.55,.66,unit));
            let spine=(1.-smoothstep(.010,.037,x))*(.62+.38*cos(uv.y*83.));
            embroidery=max(embroidery,.76*max(stem,max(branch,spine)));
            embroidery=max(embroidery,(1.-smoothstep(.010,.038,abs(x-.83)))*.86);
        }else if id<3u || id>=4u {
            let motif=abs(fract(uv.x*select(28.,14.,id>=4u))-.5)*2.;
            let lancet=1.-smoothstep(.002,.007,abs(uv.y-.85-.036*motif*motif));
            embroidery=max(embroidery,.51*max(innerHem,lancet));
        }
        let frayed=clamp(.70+ctrl.w*(.69*nap-.34*worn-.26),.17,1.);
        base=mix(base,thread,embroidery*frayed);
        let valley=mix(.69,1.,fold)*(.82+.18*roll);
        let lint=pow(max(.001,1.-abs(dot(tangent,half_m))),3.);
        color=base*(cool+warm+bounce+vec3f(.063,.077,.104))*valley+vec3f(.055,.076,.093)*fres*(.13+.88*key)*(.46+.54*lint)
            + vec3f(.029,.022,.012)*embroidery*frayed*roll;
    } else if id>=64u {
        color=feather_color(i,n,gn,eye,sun,lamp,dot(l,l),sh,ctrl);
    }else{
        let j=id-16u;
        let blade=j==0u;
        let gold=j>=15u || j==5u || j==6u || j==14u;
        let oxide=.5+.5*sin(i.p.y*36.+2.*sin(i.p.x*43.)+.9*sin(i.p.z*56.));
        let hammer=fiber_noise(i.p.xy*53.+i.p.z*17.);
        let patina=clamp((.56*oxide+.44*hammer)*ctrl.w,0.,1.);
        let metal=select(vec3f(.074,.085,.092),mix(vec3f(.36,.215,.077),vec3f(.101,.090,.058),patina*.77),gold);
        let half_r=normalize(eye+sun);let half_l=normalize(eye+lamp);
        let refl=.5+.5*reflect(-eye,n).y;
        let bronze=select(vec3f(.56,.65,.75),vec3f(.83,.56,.27),gold);
        let rough=mix(47.,15.,patina);
        let nmetal=normalize(n+.07*ctrl.w*(hammer-.5)*tangent);
        let glint=pow(max(.0001,dot(nmetal,half_r)),rough)*key*ctrl.y;
        let ember=pow(max(.0001,dot(nmetal,half_l)),rough)*lambert*ctrl.x/(.41+dot(l,l));
        color=metal*(cool*.72+warm*.77+bounce)*(.54+.66*refl)
             +bronze*(vec3f(.58,.78,1.)*glint+vec3f(1.,.54,.17)*ember);
        if blade {
            let section=cos(uv.x*TAU_H);
            let motif=abs(sin(uv.y*48.+1.3*sin(uv.y*9.)));
            let fuller=1.-smoothstep(.025,.085,abs(section-.48));
            let damask=.5+.5*cos(section*64.+3.*sin(uv.y*24.+4.*section)+1.4*sin(section*13.));
            color=color*(.84+.16*damask)+vec3f(.13,.19,.25)*pow(abs(section),11.)*(.4+.87*refl)
                +vec3f(.137,.078,.033)*fuller*(.55+.45*motif);
        }
        if j==13u {
            let wick=(1.-smoothstep(.18,.98,uv.y))*(.77+.23*cos(uv.x*TAU_H));
            color=mix(vec3f(1.34,.26,.034),vec3f(2.8,1.18,.27),wick)*ctrl.x;
        }
    }
    return Frag(vec4f(color,1.),vec2u(0x77770200u+id,bitcast<u32>(length(frame.eye.xyz-i.p))));
}
