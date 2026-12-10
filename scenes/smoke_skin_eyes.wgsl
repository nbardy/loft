@group(1) @binding(0) var SkinMap: texture_2d<f32>;
@group(1) @binding(1) var EyeMap: texture_2d<f32>;
@group(1) @binding(2) var LinenMap: texture_2d<f32>;
{{DFG}}
{{BSDF}}
{{OPTICS}}
struct Swatch { channels:vec4f, slope:vec2f }
fn read_map(t:texture_2d<f32>,uv:vec2f)->Swatch {
    let p=fract(uv)*1024.-.5;
    let i=vec2i(floor(p)); let w=fract(p); let mask=vec2i(1023);
    let a=textureLoad(t,i&mask,0); let b=textureLoad(t,(i+vec2i(1,0))&mask,0);
    let c=textureLoad(t,(i+vec2i(0,1))&mask,0); let d=textureLoad(t,(i+1)&mask,0);
    return Swatch(mix(mix(a,b,w.x),mix(c,d,w.x),w.y),
        vec2f(mix(b.x-a.x,d.x-c.x,w.y),mix(c.x-a.x,d.x-b.x,w.x)));
}
fn sq(x:f32)->f32{return x*x;}
fn bell(x:f32)->f32{return exp(-x*x);}
fn gauss(p:vec2f)->f32{return exp(-dot(p,p));}
fn tissue(p:vec2f,n:vec3f,m:vec4f,ao:f32)->vec3f {
    let base=vec3f(.74,.43,.30)*exp(-m.y*vec3f(.61,.94,1.21)-m.z*vec3f(.07,.64,.43));
    let light=normalize(vec3f(-.58,.67,.52));
    let t=transpose(openpbr_frame(n,vec3f(1,0,0)));
    let spec={{SPEC}}(t*vec3f(0,0,1),t*light,m.w)*max(dot(n,light),0.);
    return ao*(base*(vec3f(.24,.22,.25)+1.04*max(dot(n,light),0.))+min(spec,vec3f(.48)));
}
fn bumpy(n:vec3f,slope:vec2f)->vec3f {
    return normalize(n+vec3f(-1.2*slope,0));
}
// Front and rear depths share a pinna outline, tilted at the superior pole.
fn ear_space(p:vec2f)->vec2f {
    return vec2f((p.x-.17*p.y-.033*sin(3.*p.y))/(.54+.10*p.y),p.y/.99);
}
fn pinna(p:vec2f)->f32 {
    let q=ear_space(p); let r=length(q); let y=q.y; let x=q.x;
    let disc=sqrt(max(.00001,1.-r*r));
    let helix=.235*bell((r-.82)/.136)*smoothstep(-.88,-.44,y);
    let bowl=gauss((q-vec2f(-.13,-.10))/vec2f(.52,.43));
    let stem=.34+.10*cos(4.*y)-.29*sq(y+.14);
    let fork=stem-1.12*max(y-.12,0.);
    let anti=.16*bell((x-stem)/.19)*bell((y-.01)/.52)+
             .115*bell((x-fork)/.15)*bell((y-.40)/.23);
    let tragus=.22*gauss((q-vec2f(-.49,-.11))/vec2f(.23,.19));
    let lobe=.11*gauss((q-vec2f(-.09,-.73))/vec2f(.53,.23));
    return .28*disc+disc*(helix+anti+tragus+lobe-.22*bowl-.075*gauss((q-vec2f(-.26,-.095))/vec2f(.24,.15)));
}
fn ear(p:vec2f)->vec3f {
    let q=ear_space(p); let r=length(q);
    let bg=vec3f(.037,.048,.048)*(.47+.58*gauss((p-vec2f(-.3,.25))*.92));
    if r>=1. {return bg;}
    let z=pinna(p); let e=.001;
    let n=normalize(vec3f(pinna(p-vec2f(e,0))-pinna(p+vec2f(e,0)),
                          pinna(p-vec2f(0,e))-pinna(p+vec2f(0,e)),2.*e));
    let uv=p*.71+vec2f(.15*z,.08*z);
    let m=read_map(SkinMap,uv);
    let pore=bumpy(n,m.slope);
    // Through-cartilage backlight: the Burley tail integrates irradiance from
    // an annulus beyond the local optical path, a thin-shell approximation.
    let thickness=(z+.17*sqrt(max(0.,1.-r*r)))*.020;
    let rear=normalize(vec3f(.83,.32,-.46));
    let through={{TAIL}}(thickness,.00048)*vec3f(1.9,.83,.58)*(.38+.62*max(dot(n,rear),0.));
    let canal=gauss((q-vec2f(-.26,-.095))/vec2f(.24,.15));
    let ao=clamp(.76+.85*z-.86*canal,.09,1.);
    let rim={{FUZZ}}(n.z,.55,.16);
    let skin=tissue(p,pore,m.channels,ao)+through*ao+rim*vec3f(.36,.24,.17);
    return mix(bg,skin,smoothstep(0.,.006,1.-r));
}
fn lids(x:f32)->vec2f {
    let arch=max(0.,1.-sq(x/.96));
    return vec2f(.38*pow(arch,.82),-.29*pow(arch,.89))+.057*x-.035;
}
fn lid_depth(p:vec2f)->f32 {
    let edge=lids(p.x); let a=p.y-edge.x; let b=edge.y-p.y;
    return .075*bell(a/.095)+.05*bell(b/.065)-.053*bell((a-.18)/.045)
        -.025*bell((b-.12)/.054)+.11*bell((p.y-.62)/.28)-.064*p.x*p.x;
}
fn eye_study(p:vec2f)->vec3f {
    let edge=lids(p.x); let a=p.y-edge.x; let b=edge.y-p.y;
    let uv=p*.85; let m=read_map(SkinMap,uv);
    let n=normalize(vec3f(lid_depth(p-vec2f(.002,0))-lid_depth(p+vec2f(.002,0)),
                          lid_depth(p-vec2f(0,.002))-lid_depth(p+vec2f(0,.002)),.004));
    var skin=tissue(p,bumpy(n,m.slope),m.channels,.92);
    // Taper both canthi into the orbital plane.
    skin=mix(skin,tissue(p,bumpy(normalize(vec3f(.25*p.x,.19*p.y,1)),m.slope),m.channels,.88),
             smoothstep(.80,1.10,abs(p.x)));
    let span=smoothstep(0.,.17,.96-abs(p.x));
    let lashrow=bell(a/.018)*span;
    let shafts=pow(max(0.,cos(144.*(p.x-a*(.36+.62*p.x)-a*a*1.8))),14.);
    let lashes=shafts*smoothstep(-.012,.016,a)*(1.-smoothstep(.045,.126+.035*sin(p.x*67.),a))*span;
    skin*=1.-.86*max(lashrow,lashes);
    let opening=min(-a,-b);
    if opening<=0. || abs(p.x)>=.96 {return skin;}
    let globe=normalize(vec3f(.75*p.x,p.y, sqrt(max(.05,1.-.52*p.x*p.x-p.y*p.y))));
    let xy=(p-vec2f(.035,.044))/.493;
    let raw=read_map(EyeMap,.5+.5*xy*min(1.,.98/max(length(xy),.001))).channels;
    let cornea=normalize(vec3f(raw.zw,sqrt(max(.01,1.-dot(raw.zw,raw.zw)))));
    let st=xy+{{PARALLAX}}(vec3f(0,0,1),cornea,.15);
    // Compress the larger scleral field radially, preserving vessel direction.
    let radius=length(st);
    let at=st*min(1.,(.85+.14*(1.-exp(-max(radius-.85,0.)*2.)))/max(radius,.001));
    let s=read_map(EyeMap,.5+.5*at).channels;
    let radial=length(st);
    let iris=mix(vec3f(.026,.071,.065),vec3f(.37,.57,.43),s.y*s.y);
    let gold=bell((radial-.38)/.18);
    let color=mix(iris,vec3f(.44,.24,.062)*(.28+s.y),gold*.84);
    let sclera=vec3f(.81,.745,.674)*exp(-max(0.,s.x-1.30)*vec3f(.25,1.75,1.45));
    var eye=mix(vec3f(.002,.003,.003)+color*min(1.,s.x),sclera,smoothstep(.805,.843,radial));
    let corner=smoothstep(.67,.96,-p.x);
    eye=mix(eye,vec3f(.54,.19,.145),corner*.8);
    let orbital=smoothstep(.37,1.0,abs(p.x));
    eye*= (.60+.35*globe.z)*(1.-.64*exp(-max(-a,0.)/.103))
        *(1.-.45*orbital)*mix(vec3f(1),vec3f(1.,.82,.78),orbital);
    eye+=vec3f(.008,.014,.012)*(1.-smoothstep(-.42,.10,p.y))*smoothstep(.03,.24,radial);
    // Rectangular studio window reflected in the corneal dome.
    let h=reflect(vec3f(0,0,-1),cornea);
    let window= h.xy-vec2f(-.245,.325);
    let pane=(1.-smoothstep(.086,.102,abs(window.x+.17*window.y)))*
             (1.-smoothstep(.061,.075,abs(window.y)))*smoothstep(.001,.008,abs(window.x+.017));
    eye+=vec3f(.89,.94,1.)*pane;
    eye+=vec3f(.26,.23,.20)*bell((b+.014)/.007)*span;
    return mix(skin,eye,smoothstep(0.,.007,opening));
}
fn folds(p:vec2f)->f32 {
    let u=p.x+.32*p.y+.14*sin(2.9*p.y+1.6*p.x)+.085*p.x*p.y;
    return .23*sin(7.6*u)+.094*sin(14.9*u+.9)+.05*sin(5.*p.y-3.*p.x);
}
fn cloth(p:vec2f)->vec3f {
    let z=folds(p); let dx=folds(p+vec2f(.002,0))-folds(p-vec2f(.002,0));
    let dy=folds(p+vec2f(0,.002))-folds(p-vec2f(0,.002));
    let uv=vec2f(p.x*.84+.095*z+.13*p.y,p.y*.84+.055*z-.13*p.x);
    let s=read_map(LinenMap,uv);
    let bump=s.slope;
    let n=normalize(vec3f(-dx/.004-bump.x*2.,-dy/.004-bump.y*2.,1));
    let nl=max(dot(n,normalize(vec3f(-.81,.49,.37))),0.);
    let yarn=mix(vec3f(.085,.159,.165),vec3f(.16,.26,.245),s.channels.y)*(.77+.33*s.channels.z);
    let occlusion=.72+.28*smoothstep(-.29,.09,z);
    return yarn*(.32+1.15*nl)*occlusion+vec3f(.31,.38,.36)*{{FUZZ}}(n.z,.58,s.channels.w)*(.35+.7*nl);
}
fn plate(uv:vec2f,size:vec2f)->vec4f {
    var col=vec3f(.025,.029,.029);
    // Three photographic crops share scale-independent gutters.
    if uv.x<.449 {
        let p=(uv-vec2f(.219,.50))*vec2f(size.x/size.y,-1.)*2.38;
        col=ear(p);
    } else if uv.x>.455 {
        let p=(uv-vec2f(.729,.263))*vec2f(1.,-size.y/size.x)*4.18;
        if uv.y<.537 {col=eye_study(p);}
        if uv.y>.547 {col=cloth(p+vec2f(.12,.87));}
    }
    return vec4f(col,1);
}

@group(1) @binding(3) var StudyPlate: texture_storage_2d<rgba16float,write>;
@group(1) @binding(4) var<storage,read_write> PlateReady: array<u32>;
var<workgroup> exposed:u32;
@compute @workgroup_size(8,8)
fn expose(@builtin(workgroup_id) group:vec3u,@builtin(global_invocation_id) id:vec3u,@builtin(local_invocation_index) lane:u32) {
    let slot=group.y*16u+group.x;
    if lane==0u {exposed=PlateReady[slot];}
    if workgroupUniformLoad(&exposed)!=0u {return;}
    let size=textureDimensions(StudyPlate);
    for(var y=id.y;y<size.y;y+=128u){for(var x=id.x;x<size.x;x+=128u){
        let p=vec2u(x,y);
        textureStore(StudyPlate,p,plate((vec2f(p)+.5)/vec2f(size),vec2f(size)));
    }}
    if lane==0u {PlateReady[slot]=1u;}
}
