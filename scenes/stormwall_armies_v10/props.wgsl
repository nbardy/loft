fn rivetSeat(p:vec3f)->f32 {return length(vec2f(abs(abs(p.x+1.821)-.141)-.034,brow(p)-.035))-.013;}
fn browTrim(p:vec3f)->f32 {return max(max(abs(p.x+1.821)-.227,-brow(p)),.236-length(vec2f(p.x+2.071,p.z)));}
fn waist(p:vec3f)->f32 {return abs(p.x-.155)-.26;}
fn throat(p:vec3f)->f32 {return p.x+1.257-.30*(p.y-1.4);}
fn pinch(p:vec3f)->f32 {
    let u=min(abs(waist(p)),abs(throat(p)));
    return smoothstep(.31,.51,p.y)*(.012*groove(u,.08)-.008*groove(u-.073,.039));
}
fn plate(d:f32,trim:f32,offset:f32,w:f32,b:f32)->f32 {
    let wall=abs(d-offset-w*.5)-w*.5;
    return max(max(trim,wall),.7071*(wall+trim+b));
}
fn rect(q:vec2f,r:vec2f,b:f32)->f32 {
    let a=abs(q)-r+b;
    return length(max(a,vec2f(0)))+min(max(a.x,a.y),0.)-b;
}
fn nearer(a:vec2f,d:f32,id:f32)->vec2f {return select(a,vec2f(d,id),d<a.x);}
fn hem(p:vec3f)->f32 {return p.y-1.164+.074*p.x+.013*cos(19.*p.x)+.004*sin(49.*p.x);}
fn quilt(p:vec3f)->f32 {
    let y=p.y-.45*abs(p.z);
    return max(abs(cos(19.*p.x+14.*y)),abs(cos(19.*p.x-14.*y)));
}
fn brow(p:vec3f)->f32 {return p.y-1.395-.23*(p.x+1.92);}
fn drumSpace(p:vec3f)->vec3f {return p-vec3f(.155,2.332,0);}
fn rig(p:vec3f)->vec2f {
    let q=drumSpace(p);
    let rail=vec2f(q.y+.259,abs(q.z)-.138);
    let wood=max(rect(rail,vec2f(.054,.049),.018),abs(q.x)-.407);
    let coil=abs(abs(waist(p))-.022)-.011;
    let wrap=length(vec2f(coil,rect(rail,vec2f(.062,.057),.026)))-.011;
    var a=nearer(vec2f(wood,11),wrap,12.);
    let r=length(q.yz);
    let x=abs(q.x);
    let barrel=rect(vec2f(x,r),vec2f(.339,.228),.009);
    a=nearer(a,barrel,select(13.,14.,x>.331));
    let hoop=x-.32;
    a=nearer(a,length(vec2f(hoop,r-.229))-.016,8.);
    // Reflect eight sectors. Two counter-wound helices meet at each stud.
    let twist=.6135923*(q.x+.32);
    let v=abs(q.yz);
    let phi=atan2(min(v.x,v.y),max(v.x,v.y)+.000001);
    let line=length(vec2f((min(phi, .785398-phi)-twist)*.241,r-.241));
    a=nearer(a,max(line-.009,hoop),12.);
    return nearer(a,length(vec2f(line,hoop))-.020,8.);
}
fn scene(world:vec3f)->vec2f {return assembly(world,true);}
fn assembly(world:vec3f,withAprons:bool)->vec2f {
    let p=select(rest(world),trunk(world),world.x<-.06);
    var a=animal(p,world,withAprons);
    let d=a.x+pinch(p);
    a.x=d;
    if p.x<-.78 {
        // Round both the span and its transition into skin. A smooth
        // minimum can only increase the collar's clearance.
        let arc=.681+.32*(cosh(min(abs(p.z),.49)/.32)-1.)-p.y;
        let span=-join(join(-arc,1.12-p.y,.14),.365-abs(p.z),.118);
        let bridge=mix(d,join(d,span,.124),.93);
        a=nearer(a,plate(bridge,abs(throat(p))-.052,.002,.024,.005),7.);
        let trim=browTrim(p);
        a=nearer(a,plate(d,trim,.002,.024,.006),9.);
        let studs=rivetSeat(p);
        a=nearer(a,plate(d,max(studs,trim+.006),.026,.011,.005),8.);
        let ring=max(abs(p.y-1.514)-.021,max(p.x+2.269,abs(p.z)-.19));
        a=nearer(a,plate(d,ring,.001,.018,.005),10.);
    }
    if p.x>-.78 && p.x<1.12 {
        let trim=max(abs(p.x-.155)-.479-.082*smoothstep(1.45,1.94,p.y),-hem(p)+.0023*sin(661.*p.x)*groove(hem(p),.012));
        let loft=.034-.006*pow(quilt(p),9.);
        a=nearer(a,plate(d,trim,.001,loft,.004),6.);
        // Ramp over the bound hem so the girths never acquire a vertical step.
        let seat=max(1.89-p.y,max(p.y-2.025,rect(vec2f(p.x-.155,p.z),vec2f(.377,.214),.046)));
        a=nearer(a,max(seat,.037-d),15.);
        let support=min(d-.036*smoothstep(-.083,0.,hem(p)),seat);
        let strap=max(max(abs(waist(p))-.049,.29-p.y),min(p.y-1.971,.17-abs(p.z)));
        a=nearer(a,plate(support,strap,.002,.021,.004),7.);
        let b=vec2f(waist(p),p.y-1.483);
        let frameD=max(rect(b,vec2f(.073,.075),.022),-rect(b,vec2f(.056,.057),.012));
        let pin=rect(b,vec2f(.007,.063),.004);
        a=nearer(a,plate(support,min(frameD,pin),.023,.019,.005),8.);
        let rack=rig(p);
        a=nearer(a,max(rack.x,.001-d),rack.y);
    }
    return a;
}
