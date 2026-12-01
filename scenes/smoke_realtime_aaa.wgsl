// SPDX-License-Identifier: Apache-2.0
struct loft_type_FogLight { direction:vec3f, radiance:vec3f }
// Scene geometry is generated as indexed parametric patches using vertex_id.
// The camera and all lighting, depth, motion and medium queries share world metres.
struct OldCamera { vp:mat4x4f, eye:vec4f, viewport:vec4f }
@group(1) @binding(0) var<storage,read> PreviousView:array<OldCamera>;
const TAU_C=6.283185307;
const STONE=0u; const BASALT=1u; const BRONZE=2u; const GOLD=3u;
const GLASS=4u; const FLOOR=5u; const BAND=6u; const FLAME=7u;
struct Point { p:vec3f, n:vec3f, uv:vec2f, mat:u32 }
struct Interpolated {
    @builtin(position) clip:vec4f, @location(0) world:vec3f, @location(1) normal:vec3f,
    @location(2) uv:vec2f, @location(3) @interpolate(flat) mat:u32,
}
fn ringvec(phi:f32)->vec3f {return vec3f(cos(phi),0,sin(phi));}
fn tilt(v:vec3f,ax:f32,az:f32)->vec3f {return loft_rot_z(loft_rot_x(v,ax),az);}
fn hoop(uv:vec2f,id:u32)->Point {
    let radii=array<f32,5>(1.09,1.03,.91,.78,.80);
    let ax=array<f32,5>(1.28,.35,1.54,.84,.84);
    let az=array<f32,5>(-.23,-.38,1.10,.40,.40);
    let phi=TAU_C*uv.x; let section=TAU_C*uv.y; let radial=ringvec(phi);
    let wide=select(.026,.072,id==0u || id==3u);
    let local=radial*(radii[id]+.025*cos(section))+vec3f(0,wide*sin(section)+select(0.0,.09,id==4u),0);
    let n=normalize(radial*cos(section)/.025+vec3f(0,sin(section)/wide,0));
    return Point({{CENTER}}()+tilt(local,ax[id],az[id]),tilt(n,ax[id],az[id]),uv,select(BRONZE,BAND,id==0u || id==3u));
}
// Each profile is (radius, elevation). Straight trimmed rings catch the cold
// sky between the broad dark stone surfaces of the stepped plinth.
const pedestal=array<vec2f,25>(
    vec2f(1.55,0),vec2f(1.55,.10),vec2f(1.49,.15),vec2f(1.32,.15),vec2f(1.32,.22),
    vec2f(1.28,.25),vec2f(1.13,.25),vec2f(1.13,.32),vec2f(1.08,.36),vec2f(.83,.36),
    vec2f(.83,.43),vec2f(.75,.49),vec2f(.66,.50),vec2f(.56,.62),vec2f(.53,1.03),
    vec2f(.56,1.12),vec2f(.66,1.18),vec2f(.70,1.20),vec2f(.70,1.26),vec2f(.53,1.30),
    vec2f(.37,1.33),vec2f(.28,1.42),vec2f(.20,1.49),vec2f(.17,1.87),vec2f(.001,1.89));
const lantern=array<vec2f,23>(
    vec2f(.008,-.75),vec2f(.13,-.68),vec2f(.16,-.57),vec2f(.32,-.53),vec2f(.38,-.49),
    vec2f(.38,-.45),vec2f(.33,-.43),vec2f(.31,-.39),vec2f(.25,-.35),vec2f(.24,-.27),
    vec2f(.26,.25),vec2f(.24,.35),vec2f(.32,.38),vec2f(.375,.42),vec2f(.375,.46),
    vec2f(.32,.49),vec2f(.28,.56),vec2f(.19,.63),vec2f(.11,.67),vec2f(.10,.72),
    vec2f(.14,.75),vec2f(.073,.80),vec2f(.002,.91));
fn lathe(origin:vec3f,a:vec2f,b:vec2f,uv:vec2f,mat:u32,flute:f32)->Point {
    let phi=uv.x*TAU_C; let radial=ringvec(phi); let chord=b-a;
    let grooves=.5+.5*cos(phi*24);
    let n=normalize(radial*chord.y+vec3f(0,-chord.x,0)+flute*24.0*sin(phi*24)*vec3f(-radial.z,0,radial.x));
    let profile=mix(a,b,uv.y);
    return Point(origin+radial*(profile.x+flute*grooves)+vec3f(0,profile.y,0),n,vec2f(uv.x,profile.y),mat);
}
fn ellipsoid(center:vec3f,r:vec3f,uv:vec2f,mat:u32)->Point {
    let a=TAU_C*uv.x;let b=3.14159265*(uv.y-.5);
    let n=vec3f(cos(a)*cos(b),sin(b),sin(a)*cos(b));
    return Point(center+r*n,normalize(n/r),uv,mat);
}
fn floor_piece(c:vec2f)->Point {
    let p=vec3f((c.x-.5)*80,0,(c.y-.5)*80);
    return Point(p,vec3f(0,1,0),p.xz,FLOOR);
}
// Six faces of a slightly separated arched voussoir. UV encodes block-local
// coordinates for chipped bevels and joints. Rear rows use the same masonry.
fn arch(q:u32,c:vec2f)->Point {
    let face=q%6u; let block=(q/6u)%21u; let bay=(q/126u)%7u; let row=q/882u;
    var u=c.x; var r=c.y; var z=1.0;
    switch face {
        case 1u: {z=0;}
        case 2u,3u: {r=f32(face-2u);z=c.y;}
        case 4u,5u: {u=f32(face-4u);r=c.x;z=c.y;}
        default: {}
    }
    let key=block==10u;
    let theta=3.14159265*(f32(block)+mix(.001,.999,u))/21;
    let R=mix(1.65-select(0.0,.08,key),2.04+select(0.0,.14,key),r);
    let radial=vec3f(cos(theta),sin(theta),0);
    let p=vec3f((f32(bay)-3)*4,2.85,-4.4-f32(row)*6)+radial*R+vec3f(0,0,(z-.5)*.77+select(0.0,.07,key));
    var n=vec3f(0,0,1);
    switch face {
        case 1u:{n=-n;} case 2u:{n=-radial;} case 3u:{n=radial;}
        case 4u:{n=vec3f(sin(theta),-cos(theta),0);} case 5u:{n=vec3f(-sin(theta),cos(theta),0);}
        default:{n=normalize(n+radial*.09*(r*2-1));}
    }
    return Point(p,n,c,STONE);
}
const pillar=array<vec2f,14>(
    vec2f(.54,0),vec2f(.54,.14),vec2f(.48,.19),vec2f(.43,.22),vec2f(.43,.34),vec2f(.35,.41),
    vec2f(.32,.48),vec2f(.28,2.47),vec2f(.33,2.55),vec2f(.38,2.58),vec2f(.38,2.66),
    vec2f(.44,2.71),vec2f(.51,2.78),vec2f(.51,2.86));
fn column(q:u32,c:vec2f)->Point {
    let segment=q%24u;let tier=(q/24u)%13u;let id=q/312u;
    var p=vec3f((f32(id%8u)-3.5)*4,0,-4.4-f32(id/8u)*6);
    if id>=24u {p=vec3f(select(-4.55,4.7,id==25u),0,2.25);}
    let vertex=lathe(p,pillar[tier],pillar[tier+1u],vec2f((f32(segment)+c.x)/24,c.y),STONE,select(0.0,.014,tier==6u));
    if id<24u {return vertex;}
    return Point(vertex.p*vec3f(1,2.7,1),normalize(vertex.n/vec3f(1,2.7,1)),vertex.uv,STONE);
}
fn box_face(center:vec3f,r:vec3f,face:u32,c:vec2f)->Point {
    let s=c*2-1; var p=vec3f(s,1); var n=vec3f(0,0,1);
    switch face {
        case 1u:{p.z=-1;n=-n;} case 2u:{p=vec3f(1,s);n=vec3f(1,0,0);}
        case 3u:{p=vec3f(-1,s);n=vec3f(-1,0,0);} case 4u:{p=vec3f(s.x,1,s.y);n=vec3f(0,1,0);}
        case 5u:{p=vec3f(s.x,-1,s.y);n=vec3f(0,-1,0);} default:{}
    }
    return Point(center+p*r,n,c,STONE);
}
fn architecture(q:u32,c:vec2f)->Point {
    if q<2646u {return arch(q,c);}
    if q<10758u {return column(q-2646u,c);}
    let j=q-10758u;let id=j/6u;let row=id/42u;let bay=id%14u;let course=(id/14u)%3u;
    let y=array<f32,3>(4.87,5.04,5.17)[course];let sy=array<f32,3>(.14,.065,.07)[course];
    let width=array<f32,3>(.42,.49,.54)[course];
    return box_face(vec3f((f32(bay)-6.5)*2,y,-4.4-f32(row)*6),vec3f(.994,sy,width),j%6u,c);
}
fn arcade_to_world(v:Point)->Point {
    let pivot=vec3f(0,0,-4.4);
    return Point(loft_rot_y(v.p-pivot,-.29)+pivot,loft_rot_y(v.n,-.29),v.uv,v.mat);
}
fn court_point(q:u32,c:vec2f)->Point {
    let lamp={{CENTER}}();
    if q==0u {return floor_piece(c);}
    var j=q-1u;
    if j<3072u {
        let tier=j/128u;let uv=vec2f((f32(j%128u)+c.x)/128,c.y);
        let metal=tier>=19u || tier==6u || tier==17u;
        return lathe(vec3f(lamp.x,0,lamp.z),pedestal[tier],pedestal[tier+1u],uv,select(BASALT,BRONZE,metal),select(0.0,.013,tier==13u));
    }
    j-=3072u;
    if j<1408u {
        let tier=j/64u;let uv=vec2f((f32(j%64u)+c.x)/64,c.y);
        var mat=BRONZE;if tier>=8u && tier<=10u {mat=GLASS;}
        if tier==4u || tier==13u || tier==19u {mat=GOLD;}
        return lathe(lamp,lantern[tier],lantern[tier+1u],uv,mat,0);
    }
    j-=1408u;
    if j<5120u {return hoop((vec2f(f32(j%128u),f32((j/128u)%8u))+c)/vec2f(128,8),j/1024u);}
    j-=5120u;
    if j<512u {
        let id=j/64u;let uv=(vec2f(f32(j%8u),f32((j/8u)%8u))+c)/8;
        let h=uv.y*2-1;let p=lamp+ringvec(f32(id)*TAU_C/8)*(.303+.034*h*h);
        return lathe(p,vec2f(.014,-.46),vec2f(.014,.46),uv,GOLD,0);
    }
    j-=512u;
    if j<2304u {
        let id=j/64u;let uv=(vec2f(f32(j%8u),f32((j/8u)%8u))+c)/8;
        let phi=f32(id)/36*TAU_C;let center=lamp+tilt(ringvec(phi)*1.09+vec3f(0,.073,0),1.28,-.23);
        let r=select(.015,.030,id%3u==0u);
        return ellipsoid(center,vec3f(r),uv,GOLD);
    }
    j-=2304u;
    if j<11514u {return arcade_to_world(architecture(j,c));}
    j-=11514u;
    if j<512u {
        let uv=(vec2f(f32(j%32u),f32(j/32u))+c)/vec2f(32,16);
        let h=uv.y;let r=.145*pow(max(.0001,sin(3.14159*h)),.64)*(1.24-.85*h);
        let radial=ringvec(uv.x*TAU_C);
        let offset=vec3f(.06*h*h+.024*sin(h*6),0,.018*sin(h*8))*h;
        let position=lamp+offset+radial*r+vec3f(0,-.32+.68*h,0);
        return Point(position,normalize(radial+vec3f(0,h-.35,0)),uv,FLAME);
    }
    j-=512u;
    // Spandrels join the extrados to the entablature. The stone remains
    // continuous above each opening, including at the springing points.
    if j<882u {
        let bay=(j/42u)%7u;let row=j/294u;
        let t=(f32(j%42u)+c.x)/42;let phi=3.14159*t;
        let x=cos(phi)*2.0;let arch_y=2.85+sqrt(max(0.0,2.04*2.04-x*x));
        let p=vec3f((f32(bay)-3)*4+x,mix(arch_y,5.02,c.y),-4.4-6*f32(row)+.25);
        return arcade_to_world(Point(p,vec3f(0,0,1),vec2f(t,c.y),STONE));
    }
    j-=882u;
    // Clusters of windswept cypress beyond the arcade break up the sky gaps.
    if j>=17409u {
        let k=j-17409u;let id=k/256u;
        let uv=(vec2f(f32(k%32u),f32((k/32u)%8u))+c)/vec2f(32,8);
        let axis=normalize(vec3f(.91,.28,-.30))*select(-1.0,1.0,id==1u);
        let lateral=normalize(cross(vec3f(0,1,0),axis));let up=cross(axis,lateral);
        let ring=lateral*cos(TAU_C*uv.x)+up*sin(TAU_C*uv.x);
        let n=ring*cos(TAU_C*uv.y)+axis*sin(TAU_C*uv.y);
        return Point(lamp+axis*.302+ring*.105+n*.017,n,uv,GOLD);
    }
    if j>=16896u {
        let k=j-16896u;
        if k==512u {
            // The raised garden bank occludes the feet of the far cypresses.
            return arcade_to_world(Point(vec3f((c.x-.5)*70,.48*c.y,-15.2),
                vec3f(0,0,1),c,BASALT));
        }
        let x=(f32(k%256u)+c.x)/256*110-55;let layer=f32(k/256u);
        let z=-29-layer*9;
        let hill=3.2+1.8*layer+1.67*sin(x*.18+layer*4)
            +1.25*cos(x*.28-layer)+.38*sin(1.08*x+layer)+.19*cos(2.7*x);
        return Point(vec3f(x,hill*c.y,z),vec3f(0,0,1),c,10u);
    }
    let id=j/768u;let uv=(vec2f(f32(j%16u),f32((j/16u)%48u))+c)/vec2f(16,48);
    let seed=f32(id)*103.17;let rand=fract(sin(seed+3.7)*7351.74);
    let x=(f32(id%11u)-5)*3.1+2.1*rand;let z=-16.8-f32(id/11u)*9.4-3.7*rand;
    let height=2.2+3.5*fract(rand*171.4);let h=uv.y;let a=TAU_C*uv.x;
    // Individual ascending sprays make a ragged edge. A broad foot and
    // narrowing crown keep the distant silhouettes grounded in the garden.
    let sprays=fract(8.2*h+.25*sin(3*a+seed)+.10*sin(7*a));
    let needles=.72+.30*sprays+.09*sin(a*7+h*13+seed);
    let radius=(.32+.24*rand)*pow(max(.0001,1-h),.60)*smoothstep(0.0,.055,h)*needles;
    let p=vec3f(x+radius*cos(a)+.20*h*h,height*h,z+radius*sin(a));
    return arcade_to_world(Point(p,normalize(ringvec(a)+vec3f(0,h*.6,0)),uv,8u));
}
@vertex fn mesh(@builtin(vertex_index) vid:u32)->Interpolated {
    // Authored color targets persist. Cover sky on every frame so a moving
    // silhouette cannot leave stale geometry guides in a disoccluded pixel.
    if vid<3u {
        let xy=array(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[vid];
        return Interpolated(vec4f(xy,.999999,1),vec3f(0),vec3f(0,1,0),vec2f(0),9u);
    }
    let index=vid-3u;
    let corner=array(vec2f(0,0),vec2f(1,0),vec2f(1,1),vec2f(0,0),vec2f(1,1),vec2f(0,1))[index%6u];
    let v=court_point(index/6u,corner);
    return Interpolated(frame.view_proj*vec4f(v.p,1),v.p,v.n,v.uv,v.mat);
}
fn hash3(p:vec3f)->f32 {
    var q=fract(p*.1031); q+=dot(q,q.yzx+33.33);
    return fract((q.x+q.y)*q.z);
}
fn stone_noise(p:vec3f)->f32 {
    let i=floor(p);let f=fract(p);let w=f*f*(3-2*f);
    let a=mix(hash3(i),hash3(i+vec3f(1,0,0)),w.x);
    let b=mix(hash3(i+vec3f(0,1,0)),hash3(i+vec3f(1,1,0)),w.x);
    let c=mix(hash3(i+vec3f(0,0,1)),hash3(i+vec3f(1,0,1)),w.x);
    let d=mix(hash3(i+vec3f(0,1,1)),hash3(i+1),w.x);
    return mix(mix(a,b,w.y),mix(c,d,w.y),w.z);
}
struct GBuffer { @location(0) guide:vec4f,@location(1) surface:vec4f,@location(2) direct:vec4f,@location(3) motion:vec4f }
fn direct_light(n:vec3f,v:vec3f,base:vec3f,rough:f32,metal:bool,l:vec3f,E:vec3f)->vec3f {
    let nl=max(0.0,dot(n,l)); let nv=max(.01,dot(n,v)); let h=normalize(v+l);
    let nh=max(0.0,dot(n,h)); let vh=max(0.0,dot(v,h));
    let a=max(.018,rough*rough); let a2=a*a; let d=(nh*a2-nh)*nh+1;
    let D=a2/(3.14159*d*d);
    let V=.5/max(.005,mix(2*nl*nv,nl+nv,a));
    let f0=select(vec3f(.044),base,metal); let F=f0+(1-f0)*pow(1-vh,5);
    return nl*E*(select((1-F)*base*.31831,vec3f(0),metal)+D*V*F);
}
@fragment fn material(v:Interpolated)->GBuffer {
    if v.mat==9u {return GBuffer(vec4f(0),vec4f(0),vec4f(0),vec4f(0));}
    let p=v.world;let eye=frame.eye.xyz-p;let view=normalize(eye);let lamp={{CENTER}}();
    var n=normalize(v.normal);
    var base=vec3f(.21,.22,.21);var rough=.66;var metal=false;var emission=vec3f(0);
    let m=stone_noise(p*2.1);let grain=stone_noise(p*26.0);
    switch v.mat {
        case 0u,1u:{
            base=select(vec3f(.14,.165,.175),vec3f(.069,.095,.103),v.mat==BASALT)*(.55+.68*m+.26*grain);
            let flaking=stone_noise(p*8.5+vec3f(m));
            base*=.72+.42*flaking+.16*grain;
            let vein=abs(sin(dot(p,vec3f(2.5,7,3.5))+7*m));
            base+=vec3f(.035,.035,.028)*(1-smoothstep(.02,.10,vein));
            rough=.51+.27*grain;
            if v.mat==BASALT {
                let h=v.uv.y;let a=v.uv.x*TAU_C;
                let upper=abs(h-.989);let lower=abs(h-.666);
                let chain=abs(cos(12*a)-cos((h-.67)*20.0));
                if min(upper,lower)<.010 || (h>.70 && h<.96 && chain<.075) {
                    base=vec3f(.51,.34,.13)*(.6+.4*m);metal=true;rough=.35;
                }
            }
        }
        case 5u:{
            let row=floor(p.z/.93); let tile=vec2f(p.x/1.70+.5*row,p.z/.93);
            let seam=(.5-abs(fract(tile)-.5))*vec2f(1.70,.93);let joint=smoothstep(.004,.034,min(seam.x,seam.y));
            let cut=hash3(vec3f(floor(tile),3));let wet=smoothstep(.32,.68,m);
            base=mix(vec3f(.032,.053,.061),vec3f(.088,.107,.108),cut)*(.42+.58*joint)*(.76+.24*grain);
            n=normalize(n+vec3f(sin(17*p.x+8*m),0,cos(16*p.z+8*m))*(.006+.018*(1-wet)));
            rough=mix(.54,.11,wet)*(.92+.08*grain);
            let dial=p.xz-lamp.xz;let radius=length(dial);let angle=atan2(dial.y,dial.x);
            let ring=min(abs(radius-1.87),min(abs(radius-2.10),abs(radius-2.15)));
            let tick=abs(sin(angle*48))*radius/48;
            if ring<.011 || (tick<.008 && radius>1.89 && radius<2.04) {
                base=vec3f(.40,.23,.08)*(.65+.35*m);metal=true;rough=.35;
            }
        }
        case 4u:{
            // Open chimney with a pierced lower gallery. The viewer sees
            // the actual flame through the brass tracery.
            let a=TAU_C*v.uv.x;let h=v.uv.y;
            let edge=abs(sin(4*a));let diamond=abs(cos(8*a)-cos(12.0*h));
            let gallery=abs(h)>.24 && diamond<.35;
            let rib=.062+.40*smoothstep(-.06,.24,h);
            if edge>rib && !gallery && abs(h)<.324 {discard;}
            metal=true;base=vec3f(.51,.29,.095);rough=.24;
        }
        case 7u:{
            let h=v.uv.y;let mantle=sin(v.uv.x*TAU_C*3+8*h+1.8*sin(h*5));
            let core=exp(-8*(h-.35)*(h-.35))*clamp(dot(n,view),0.0,1.0);
            emission=mix(vec3f(1.35,.21,.027),vec3f(11.8,4.3,.64),core)*(.89+.11*mantle);
            base=vec3f(.04,.018,.01);rough=.63;
        }
        case 10u:{
            base=vec3f(.048,.065,.083)*(.83+.17*m); rough=.96;
        }
        case 8u:{
            base=mix(vec3f(.015,.043,.039),vec3f(.058,.102,.074),m*grain);
            rough=.94;
        }
        default:{
            metal=true;
            let patina=smoothstep(.49,.81,m+.11*grain);
            base=mix(vec3f(.57,.31,.113),vec3f(.075,.17,.15),patina);
            if v.mat==GOLD {base=vec3f(.74,.49,.21);}
            rough=.21+.23*patina+.07*grain;
            if v.mat==BAND {
                let scale=abs(fract(v.uv.x*180+.5)-.5);
                let edge=abs(cos(v.uv.y*TAU_C));
                let dash=(1-smoothstep(.05,.19,scale))*(1-smoothstep(.80,.98,edge));
                base=mix(base,vec3f(.11,.075,.039),dash*.87);
            }
        }
    }
    let key={{LAMP}}(p);let fill={{SUNLIGHT}}(p);
    let local=direct_light(n,view,base,rough,metal,key.direction,key.radiance);
    let moon=direct_light(n,view,base,rough,metal,fill.direction,fill.radiance);
    let prev=PreviousView[0];let old=prev.vp*vec4f(p,1);
    let valid=old.w>.001 && all(prev.viewport.xy==vec2f(frame.size.xy));
    let uv=v.clip.xy/vec2f(frame.size.xy);
    let old_uv=old.xy/max(old.w,.001)*vec2f(.5,-.5)+.5;
    return GBuffer(vec4f(n,length(eye)),vec4f(base,select(rough,-rough,metal)),vec4f(emission+local+moon,1),
        vec4f(select(vec2f(0),old_uv-uv,valid),length(p-prev.eye.xyz),select(0.0,1.0,valid)));
}
