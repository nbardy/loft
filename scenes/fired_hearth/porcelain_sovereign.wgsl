fn carving()->vec3f {return {{PROJECTION}}();}
fn bevel(d:f32,plane:f32,k:f32)->f32 {return {{CHISEL}}(d,plane,k,1.,1.);}
{{LOCKS}}{{FACE}}
{{TRAIN}}
fn drapery()->vec3f {return {{DRAPE}}();}
fn overhang(d:f32,y:f32,h:f32)->f32 {return {{FOLD}}(d,y,h,.046);}
{{BODY}}
fn offeringPose()->vec3f {return {{POSE}}();}
fn elbowFold(upper:f32,lower:f32,inside:f32)->f32 {
    return {{FLEX}}(upper,lower,inside,.059,.009,.003,.064,1.);
}
{{ROOF}}
fn roofShape()->vec3f {return {{CROWN}}();}
{{SHRINE}}
{{PCF}}
{{NOISE}}
{{FINISH}}
{{PAINTING}}
fn inspectMode()->i32 {return i32({{DIAGNOSTIC}}());}
{{ANALYSIS_SRC}}
const normalView = {{NORMALS}}u == 1u;
fn rayCount()->i32 {return 1;}
fn localEye()->vec3f {return frame.eye.xyz;}
fn worldDir(p:vec3f)->vec3f {return p;}
fn mappedSun(p:vec3f,n:vec3f,r:f32)->f32 {
    let clip=frame.view_proj*vec4f(p,1.);
    return vol_shadow_map_pcf(p,n,normalize(frame.sun.xyz),.004,
        floor(clip.xy/clip.w*vec2f(frame.size.xy)*.5),r*1.85);
}
fn background(ro:vec3f,rd:vec3f,l:vec3f,uv:vec2f)->vec3f {
    let rig={{LIGHTING}}();
    if inspectMode()!=0 {return vec3f(.025,.034,.051);}
    let haze=exp(-6.*dot(uv-vec2f(.08,.06),uv-vec2f(.08,.06)));
    let air=vec3f(.022,.031,.052)+vec3f(.105,.108,.116)*haze*rig.y;
    if rd.y>=-.001 {return air;}
    let p=ro-rd*(ro.y/rd.y);
    let a=length(p.xz-vec2f(.65,-.65));
    let b=length(p.xz-vec2f(-1.65,1.75));
    let pool=exp(-.042*min(a*a,b*b));
    var floorColor=mix(vec3f(.092,.094,.113),vec3f(.335,.258,.191),pool);
    floorColor*=1.-.54*exp(-a*a*.73)-.52*exp(-b*b*2.9);
    floorColor*=mix(1.,mappedSun(p,vec3f(0,1,0),8.),.66);
    return mix(air,floorColor,1.-smoothstep(3.,12.,length(p.xz)));
}
{{ENGINE}}

// Both bodies share the same local metre chart. The separating plane lies in the
// empty space between the king's cape and the deity's outstretched hand.
fn surface(q:vec3f,rd:vec3f,n:vec3f,l:vec3f,id:f32,pitch:f32,ao:f32,sun:f32)->vec3f {
    if inspectMode()!=0 {return inspectSurface(q,n,inspectMode());}
    let royal=q.y<2.63 && (q.z>1.02 || (q.x<-.63 && q.z>.31));
    let scale=select(2.6,1.,royal);
    let p=(q-select(vec3f(.65,0,-.65),vec3f(-1.65,0,1.75),royal))/scale;
    let fp=max(.00008,pitch/scale);
    let u=normalize(cross(n,select(vec3f(0,1,0),vec3f(1,0,0),abs(n.y)>.86)));
    let v=cross(n,u);
    let h=scale*.009;
    let bend=(dist(q+h*u)+dist(q-h*u)+dist(q+h*v)+dist(q-h*v)-4.*dist(q))/(4.*h);
    let rig={{LIGHTING}}();
    let x=abs(p.x);
    var paint=0.;
    let footprint=fp/max(.43,abs(dot(n,rd)));
    if id==0. {paint=ancestorInk(p,footprint,royal,{{BRUSH_SIZE}}());}
    if id==8. {paint=.944;}
    if id==7. {
        let b=vec3f(x,p.yz)-offeringCentre();
        paint=max(f_scroll(vec2f(8.*atan2(b.x,b.z)/6.283185,b.y*10.-.71),fp*10.),
            1.-smoothstep(.003,.006+fp,abs(b.y-.092)));
    }
    if id==2. && p.z>.17 && x<.155 && p.y<1.11 {
        let uv=vec2f(p.x,p.y-.622-.35*x);
        paint=max(cloudSpray(uv,vec2f(.67,.742),.125,footprint,1.),
                  cloudSpray(uv-vec2f(-.054,.127),vec2f(-.94,.341),.069,footprint,-1.));
    }
    let color=kilnFinish(p,n,-rd,l,id,fp,paint,bend,ao,sun,rig);
    let heat={{HEARTH}}().y;
    if id==6. {return color*heat;}
    // Thin glaze transmits the ember bed at the lip and fades down the foot.
    let bowl=vec3f(x,p.yz)-offeringCentre()-vec3f(0,.11,0);
    let ring=length(vec2f(length(bowl.xz)-.2,bowl.y));
    let spill=exp(-54.*ring)*heat*ao;
    let finger=exp(-14.*length(bowl*vec3f(1.,.78,1.2)-vec3f(0,-.064,.119)));
    let bounce=select(0.,finger*heat*(.38+.62*max(n.y,0.))*ao,id==1. || id==0.);
    return color+vec3f(.61,.149,.022)*spill+vec3f(.78,.208,.034)*bounce;
}
