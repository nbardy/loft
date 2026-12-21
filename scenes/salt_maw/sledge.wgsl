// All parts of the same rig remain separate charts. A line can meet
// the edge of a sail without averaging its normal or welding its UVs.
struct Node { pos:vec4f, uv:vec4f }
@group(1) @binding(0) var<storage,read_write> Shell:array<Node>;
@group(1) @binding(1) var<storage,read> Rigs:array<vec4f>;
{{BED}}
const LINEN=5.;
const JIB=6.;
const BUNTING=7.;
const POLE=8.;
const CORD=9.;
const BRASS=10.;
const WOOD=11.;
const ROBE=12.;
const WRAP=13.;
const GOGGLE=14.;
const BAG=15.;
fn tube(a:vec3f,b:vec3f,q:vec2f,r:vec2f)->vec3f {
    let axis=normalize(b-a);
    let hint=select(vec3f(0,1,0),vec3f(0,0,1),abs(axis.y)>.84);
    let h=normalize(cross(axis,hint));
    let angle=6.2831853*fract(q.x);
    return mix(a,b,q.y)+mix(r.x,r.y,q.y)*(h*cos(angle)+cross(h,axis)*sin(angle));
}
fn roll(centre:vec3f,r:vec3f,q:vec2f)->vec3f {
    let angle=6.2831853*fract(q.x);
    let h=3.14159265*(q.y-.5);
    return centre+r*vec3f(cos(angle)*cos(h),sin(h),sin(angle)*cos(h));
}
fn shoe(bearing:vec3f,axis:vec2f,q:vec2f)->vec3f {
    let t=2.*q.y-1.;
    let a=6.2831853*fract(q.x);
    let chord=.829*t;
    let xz=bearing.xz+axis*chord+vec2f(-axis.y,axis.x)*sin(a)*(.119-.041*t*t);
    let y=triangle_height(xz)+.046+.065*cos(a)+.069*t*t+.196*pow(max(0.,t),4.);
    return vec3f(xz.x,y,xz.y);
}
fn tackle(a:vec3f,b:vec3f,q:vec2f,r:f32,sag:f32)->vec3f {
    return tube(a,b,q,vec2f(r))-vec3f(0,4.*q.y*(1.-q.y)*sag,0);
}
fn fly(tip:vec3f,q:vec2f,wind:vec4f,phase:f32,length_m:f32)->vec3f {
    let speed=wind.w;
    let across=normalize(vec3f(-wind.z,0,wind.x));
    let up=vec3f(0,1,0);
    var centre=tip;
    var tangent=wind.xyz;
    // Work in length, from the knot to the hem. Integrating the unit
    // tangent prevents the vane growing under a gust at the vent.
    for(var k=0u;k<16u;k++){
        if k>=u32(round(16.*q.x)) {break;}
        let s=(f32(k)+.5)/16.;
        let curl=s*(.59*sin(phase-7.83*s)+.124*cos(2.17*phase-13.*s));
        let wave=s*(.38*cos(1.235*phase-8.62*s)-.074);
        let flow=wind.xyz+.63*across*curl+up*wave;
        tangent=normalize(flow*speed-up*(.247+.528*s));
        centre+=tangent*(length_m/16.);
    }
    let lift=normalize(cross(across,tangent));
    let width=.236*(q.y-.5)*(1.-.61*q.x);
    let twist=.31*q.x*sin(phase-4.*q.x);
    return centre+width*(lift*cos(twist)+across*sin(twist));
}
fn local_part(j:u32,q:vec2f,phase:f32,wind:vec4f,trim:f32,gaze:vec2f)->Node {
    let x=q.x;
    let y=q.y;
    let a=6.2831853*fract(x);
    let ankle=vec3f(.32,.526,-.092);
    let head=vec3f(.853,4.517,-.196);
    let throat=mix(ankle,head,.28);
    let reach=trim;
    let boom=throat+vec3f(-2.371,1.059,-.617)*reach;
    let foot=vec3f(2.693,.867,.018);
    let peak=mix(ankle,head,.937);
    let inside=vec3f(.659,1.327,.066);
    let aft=vec3f(-1.569,.603,0);
    let hoop=vec3f(-.401,1.116,.047);
    let shoulder=vec3f(-.852,1.363,.069);
    let front=vec3f(cos(gaze.x),0,sin(gaze.x));
    let up=vec3f(0,1,0);
    let neck=mat3x3f(front*cos(gaze.y)+up*sin(gaze.y),up*cos(gaze.y)-front*sin(gaze.y),cross(front,up));
    var p=vec3f(0);
    var dye=WOOD;
    var field=q;
    let sign_side=select(-1.,1.,(j&1u)==1u);
    switch j {
        case 6u,7u:{
            p=tube(vec3f(-1.01,.313,.87*sign_side),vec3f(1.41,.319,0),q,vec2f(.062,.046));
        }
        case 8u:{
            let longitudinal=2.*y-1.;
            let width=pow(max(0.,1.-longitudinal*longitudinal),.59);
            p=vec3f(-1.797+3.849*y,.587+.232*longitudinal*longitudinal+.212*width*cos(a),-.508*width*sin(a));
        }
        case 9u:{
            let k=6.2831853*y;
            p=vec3f(.127+(1.713+.052*cos(a))*cos(k),.711+.109*cos(2.*k)+.057*sin(a),(.476+.041*cos(a))*sin(k));
            dye=BRASS;
        }
        case 10u,11u:{
            p=tube(vec3f(-1.06,.344,.87*sign_side),vec3f(-1.23,.674,.291*sign_side),q,vec2f(.047));
            dye=BRASS;
        }
        case 12u:{p=tube(ankle,head,q,vec2f(.073,.032));dye=POLE;}
        case 13u:{p=tackle(boom,head,q,.021,.124);dye=POLE;}
        case 14u:{p=tube(throat,boom,q,vec2f(.043,.027));dye=POLE;}
        case 15u,16u,17u,18u:{
            let tile=j-15u;
            field=.5*(q+vec2f(vec2u(tile%2u,tile/2u)));
            let u=field.x;
            let v=field.y;
            let arch=4.*v*(1.-v);
            let rib=sin(12.56637*(u+.055*v));
            let billow=4.*u*(1.-u)*sin(3.14159*v);
            let lash=wind.z*.074*sin(phase-2.27*u+4.61*v);
            p=mix(mix(throat,head,v),mix(boom,head,v)-vec3f(0,.124*arch,0),u);
            p.z+=billow*(-.371-.023*rib+lash)*reach;
            p.y+=.037*billow*sin(phase+4.*u-6.*v);
            dye=LINEN;
        }
        case 19u,20u:{
            let u=x;
            let v=.5*(y+f32(j-19u));
            field=vec2f(u,v);
            let luff=mix(foot,peak,v);
            let clew=mix(inside,peak,v);
            p=mix(luff,clew,u);
            let ripple=.244+.043*sin(phase-3.*v+2.*u);
            p.z-=4.*u*(1.-u)*sin(3.14159*v)*ripple;
            dye=JIB;
        }
        case 21u:{p=tube(vec3f(1.32,.631,0),foot,q,vec2f(.068,.043));dye=POLE;}
        case 22u:{p=tackle(foot,peak,q,.017,0.);dye=CORD;}
        case 23u:{p=tackle(boom,aft,q,.018,.143);dye=CORD;}
        case 24u,25u:{
            p=tackle(head,vec3f(.331,.612,sign_side*.514),q,.012,.012);dye=CORD;
        }
        case 26u:{p=tackle(boom,hoop,q,.015,.103);dye=CORD;}
        case 27u,28u:{
            field=vec2f(.5*(x+f32(j-27u)),y);
            p=fly(head,field,wind,phase,1.782);dye=BUNTING;
        }
        case 29u:{p=fly(head-vec3f(0,.154,0),q,wind,phase+.416,1.12);dye=WRAP;}
        case 30u:{p=roll(head+vec3f(0,.045,0),vec3f(.061,.089,.061),q);dye=BRASS;}
        case 31u:{p=tube(vec3f(-.308,.53,0),hoop,q,vec2f(.047,.035));dye=WOOD;}
        case 32u:{p=tube(hoop-vec3f(0,0,.197),hoop+vec3f(0,0,.197),q,vec2f(.031));dye=BRASS;}
        case 33u:{
            p=tube(vec3f(-1.035,.687,.052),shoulder,q,vec2f(.268,.155));
            p.x+=.074*cos(a)*(.66-y);p.z+=.041*sin(a);
            dye=ROBE;
        }
        case 34u:{p=shoulder+neck*roll(vec3f(.016,.166,.007),vec3f(.157,.191,.154),q);dye=WRAP;}
        case 35u:{p=shoulder+neck*roll(vec3f(.057,.104,.013),vec3f(.174,.093,.167),q);dye=ROBE;}
        case 36u:{p=shoulder+neck*roll(vec3f(.122,.195,.023),vec3f(.066,.048,.131),q);dye=GOGGLE;}
        case 37u,38u:{
            let to=shoulder+vec3f(.157,-.208,.206*sign_side);
            p=tube(shoulder+vec3f(0,-.047,.123*sign_side),to,q,vec2f(.103,.072));dye=ROBE;
        }
        case 39u,40u:{
            p=tube(shoulder+vec3f(.157,-.208,.206*sign_side),hoop+vec3f(0,0,.145*sign_side),q,vec2f(.079,.047));dye=WRAP;
        }
        case 41u,42u:{
            p=tube(vec3f(-1.045,.761,.151*sign_side),vec3f(-.377,.717,.184*sign_side),q,vec2f(.162,.092));dye=ROBE;
        }
        case 43u:{p=fly(shoulder+neck*vec3f(-.116,.107,0),q,wind,phase-.87,.893);dye=WRAP;}
        case 44u,45u:{
            p=roll(vec3f(-1.312,.821,.27*sign_side),vec3f(.198,.172,.14),q);dye=BAG;
        }
        case 46u:{p=tube(vec3f(.331,.612,-.514),vec3f(.331,.612,.514),q,vec2f(.042));dye=WOOD;}
        case 47u:{p=tackle(inside,hoop,q,.013,.063);dye=CORD;}
        default:{}
    }
    return Node(vec4f(p,dye),vec4f(field,0.,0.));
}
@compute @workgroup_size(64) fn rig(@builtin(global_invocation_id) id:vec3u){
    let i=id.x;
    if i>=11664u {return;}
    let boat=i/3888u;
    let s=8u*boat;
    let home=Rigs[s];
    let dest=209162u+i;
    if home.w==0. {
        Shell[dest]=Node(vec4f(0.),vec4f(0.));
        return;
    }
    let j=(i/81u)%48u;
    let q=vec2f(vec2u(i%9u,(i/9u)%9u))*.125;
    let axis=vec2f(Rigs[s+1u].w,Rigs[s+2u].w);
    let basis=mat3x3f(Rigs[s+1u].xyz,Rigs[s+2u].xyz,Rigs[s+3u].xyz);
    let phase=Rigs[s+3u].w;
    var shape:Node;
    if j<3u {
        let p=shoe(Rigs[s+4u+j].xyz,axis,q);
        shape=Node(vec4f(p,BRASS),vec4f(q,0,0));
    }else if j<6u {
        let a=Rigs[s+1u+j].xyz+vec3f(0,.074,0);
        let b=home.xyz+basis*array(vec3f(-1.01,.313,-.87),vec3f(-1.01,.313,.87),vec3f(1.41,.319,0))[j-3u];
        shape=Node(vec4f(tube(a,b,q,vec2f(.068,.047)),BRASS),vec4f(q,0,0));
    }else{
        let gaze=vec2f(Rigs[s+4u].w,Rigs[s+5u].w);
        shape=local_part(j,q,phase,Rigs[s+7u],{{SLED}}().z,gaze);
        shape.pos=vec4f(home.xyz+basis*shape.pos.xyz,shape.pos.w);
    }
    shape.uv.z=f32(j);
    shape.uv.w=f32(boat);
    Shell[dest]=shape;
}
