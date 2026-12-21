fn pose()->vec3f{return {{POSE}}();}
fn expression()->vec4f{return {{EXPRESSION}}();}
fn kit()->vec4f{return {{KIT}}();}
fn loadShift()->f32{return {{LOADING}}();}
{{SHAPES}}
fn feet()->vec3f{return {{FEET}}();}
{{LOWER}}
fn curl()->f32{return {{GRASP}}();}
fn hornOffset()->f32{return {{HORN_OFFSET}}();}
{{HANDS}}
{{HORN}}
{{BODY}}
{{LOCKS}}
{{MANE}}
{{HEAD}}
fn plateEdge(d:f32,s:f32,r:f32)->f32{return {{STEP_LAME}}(d,s,r,.0025);}
fn drapeFold(d:f32,s:f32,r:f32,w:f32)->f32{return {{DRAPE}}(d,s,r,w);}
fn lameLift()->f32{return {{LIFT}}();}
{{CLOTH}}
{{GREAVES}}
{{ARMOR}}
{{PCF}}
{{NOISE}}
fn rigLight()->vec4f{return {{LIGHTING}}();}
{{FUR}}
{{GEAR}}
fn finishGroom(coat:Pelt,fiber:vec3f,flow:vec3f,chart:vec3f,pitch:f32,n:vec3f,v:vec3f,l:vec3f,
               key:vec3f,fill:vec3f,back:vec3f)->vec3f {
    return groomedFur(coat,fiber,flow,n,v,l,key,fill,back);
}
{{GROOM}}
fn wearAmount()->f32{return {{WEAR}}();}
fn seamMask(d:f32,w:f32,warp:f32)->f32{return {{CONTACT}}(d,w,warp);}
fn hornPattern(s:f32,a:f32,r:f32,f:f32,t:f32)->vec2f{return {{GROWTH}}(s,a,r,f,t);}
{{FINISH}}
fn localEye()->vec3f{return frame.eye.xyz;}
fn worldDir(p:vec3f)->vec3f{return p;}
fn rayCount()->i32{return i32({{RAYS}}());}
const normalView = {{NORMALS}}u == 1u;
fn mappedSun(p:vec3f,n:vec3f,r:f32)->f32{
    return vol_shadow_map_pcf(p,n,normalize(frame.sun.xyz),.002,floor(p.xy*680.),r*select(1.67,2.6,p.y<.001));
}
fn inspectMode()->i32{return i32({{INSPECT}}());}
{{DIAGNOSTIC}}
fn background(ro:vec3f,rd:vec3f,l:vec3f,uv:vec2f)->vec3f{
    if inspectMode()>0 {return vec3f(.025,.032,.048);}
    let pool=exp(-3.6*dot(uv-vec2f(-.09,.13),uv-vec2f(-.09,.13)));
    var c=mix(vec3f(.138,.137,.145),vec3f(.36,.318,.27),pool)*(.91+rigLight().w*.26-.37*uv.y);
    if rd.y<-.001 {
        let p=ro-rd*ro.y/rd.y;
        let foot=pawFrame(vec3f(abs(p.x),0.,p.z),pose().x);
        let d=length(vec2f(foot.x,foot.z-clamp(foot.z,-.012,.154)));
        c*=1.-.74*exp(-106.*d*d)-.16*exp(-3.*dot(p,p));
        c*=.76+.24*mappedSun(p,vec3f(0,1,0),12.);
    }
    return c;
}
fn surface(world:vec3f,rd:vec3f,n:vec3f,l:vec3f,id:f32,pitch:f32,ao:f32,vis:f32)->vec3f{
    if inspectMode()>0 {return inspectionColor(world,n,l,ao,vis,pitch);}
    let p=restPoint(world);
    let rig=rigLight();
    let v=-rd;
    let key=vec3f(1.59,1.395,1.175)*vis*rig.x;
    let fill=vec3f(.324,.367,.463)*(.84+.26*n.y)+vec3f(.074,.041,.022)*saturate(-n.y);
    let rim=saturate(dot(n,normalize(vec3f(.84,.42,-.48))));
    let back=rig.y*vec3f(.82,.84,.96)*rim;
    let occ=.19+.81*ao;
    if id<6. {
        var color=groom(p,n,v,l,id,pitch,key,fill,back);
        if p.y<.42 && p.z>-.13 {color=deposit(p,n,color,fill+key*saturate(dot(n,l)),wearAmount());}
        return color*select(occ,.91+.09*ao,id==5.);
    }
    // Signed tangent-plane departures in metres give a local convexity estimate.
    let b=normalize(cross(n,select(vec3f(0,1,0),vec3f(1,0,0),abs(n.y)>.93)));
    let t=cross(n,b);
    let radius=max(.0035,pitch);
    let bend=(dist(world+b*radius)+dist(world-b*radius)+dist(world+t*radius)+dist(world-t*radius)-4.*dist(world))/radius;
    let edge=saturate(bend*1.6);
    let pit=saturate(-bend+max(0.,.68-ao));
    var uv=p.xy;
    if id==10. {
        let axis=normalize(vec3f(.74,.45,.5));
        let right=normalize(cross(vec3f(0,1,0),axis));
        let d=p-vec3f(kit().y,1.497,0);
        uv=vec2f(dot(d,right),dot(d,cross(axis,right)));
        if p.y<1.29 {uv=vec2f(dot(p-vec3f(pose().y,1.08,.045),right),p.y-1.08);}
    }
    if id==11. {
        let chart=hornChart(p);
        uv=vec2f(atan2(chart.x,chart.z),chart.w*(.35+.051*chart.w));
    }
    let light=fill+key*saturate(dot(n,l));
    var kitColor=kitFinish(p,n,v,l,id,uv,pitch,edge,pit,key,fill);
    if p.y<.42 && p.z>-.13 {kitColor=deposit(p,n,kitColor,light,wearAmount());}
    return occ*(kitColor+back*.22*pow(1.-saturate(dot(n,v)),3.));
}
{{ENGINE}}

// Keep full-frame projection and a halo for 32 px GTAO plus bilateral resolve.
@fragment fn portraitRegion(@builtin(position) px:vec4f)->CreaturePixel {
    let limits={{REGION}}();
    if any(px.xy<limits.xy-36.) || any(px.xy>=limits.zw+36.) {discard;}
    return resolveCreature(px);
}
