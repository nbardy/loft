// The first coordinate runs along the strap, the second is signed edge distance.
fn strapChart(p:vec3f)->vec2f{
    if p.y<.45 {
        let s=pawFrame(vec3f(abs(p.x),p.yz),pose().x);
        let bands=greaveBands(s);
        let band=min(bands.x,min(bands.y,bands.z));
        let arc=.076*atan2(s.x,s.z);
        let vamp=s.z-feet().y+2.85*s.x*s.x;
        return select(vec2f(arc,band),vec2f(s.x,vamp),s.z>.065 && s.y<.14);
    }
    if p.y>1.219 && p.z>0. && abs(p.x)<.22 {return vec2f(1.26*p.y,baldric(p));}
    if abs(p.x)<.25 && p.y>1.063 && p.y<1.24 {
        let belt=waistBelt(p);
        return vec2f(.19*atan2(p.x,p.z),select(belt,abs(belt+.033)-.019,abs(belt+.033)<.024));
    }
    return vec2f(0.,1.);
}
fn plateContact(p:vec3f,warp:f32)->vec2f{
    let x=abs(p.x);
    var chart=chestCourse(p);
    if p.y<1.11 {chart=skirtCourse(p,kit().z+.21*(x-.124));}
    if x>.249 && p.y>1.25 {
        chart=shoulderCourse(vec3f(x,p.yz),vec3f(kit().y,1.497,0),vec3f(.376,1.211,-.012));
    }
    if x>.31 && p.y<1.24 {
        return vec2f(0.,seamMask(abs(p.y-1.081)-.097,.016,warp));
    }
    let pin=seamMask(length(pinOffset(chart))-.0043,.007,warp);
    let seams=(.5-abs(fract(chart.xy/chart.zw)-.5))*chart.zw;
    return vec2f(pin,seamMask(min(seams.x,seams.y),.004,warp));
}
fn deposit(p:vec3f,n:vec3f,color:vec3f,light:vec3f,amount:f32)->vec3f{
    let patches=grain3(p*25.);
    let grit=grain3(p*168.)+.44*(grain3(p*491.)-.5);
    let masks=trailDeposits(p.y,n.y,patches,grit);
    let dried=vec3f(.14,.087,.055)*(.63+.65*patches);
    let dirt=mix(color,light*dried,saturate(.59*amount*masks.x));
    return mix(dirt,light*vec3f(.334,.246,.155),saturate(.33*amount*masks.y));
}
fn kitFinish(p:vec3f,n:vec3f,v:vec3f,l:vec3f,id:f32,uv:vec2f,pitch:f32,
             edge:f32,pit:f32,key:vec3f,fill:vec3f)->vec3f{
    let wear=wearAmount();
    let field=grain3(31.*p)-.5;
    let ridge=grain3(128.*p)-.5;
    let rough=grain3(372.*p)-.5;
    let grain=(field+.76*ridge)*wear;
    let fine=rough*wear*(1.-.64*smoothstep(.0015,.004,pitch));
    let tangent=normalize(cross(n,select(vec3f(0,1,0),vec3f(0,0,1),abs(n.y)>.92)));
    let m=normalize(n+wear*(tangent*(.25*rough+.12*ridge)+cross(n,tangent)*.17*(grain3(294.*p)-.5)));
    let h=normalize(l+v);
    let nh=saturate(dot(m,h));
    let nl=saturate(dot(m,l));
    let light=fill+key*nl;
    let rub=saturate((edge-.08)*(.76+grain));
    let detail=vec4f(rub,pit,grain,fine);
    switch i32(id){
        case 6:{
            let worn=saturate((rub+.06)*(.52+.34*wear)+max(0.,grain)*.13);
            let cloth=indigoWool(vec2f(p.x+.39*p.z,p.y+.14*p.z),pitch,vec4f(worn,pit,grain,fine),
                                saturate(dot(n,v)),light);
            let spray=smoothstep(.63,.85,.43+field*.42+ridge*.55+rough*.45);
            let stain=(1.-smoothstep(.32,.81,p.y))*wear*spray;
            return mix(cloth,light*vec3f(.26,.154,.082),saturate(.62*stain));
        }
        case 7:{
            let marks=plateContact(p,grain);
            let sheltered=.238+.44*pit+.72*marks.x+.39*marks.y;
            let oxide=saturate((sheltered+.31*grain+.29*fine)*wear-.64*rub);
            return agedBronze(detail,oxide,nh,light,key*nl);
        }
        case 8:{
            return agedBronze(vec4f(.53+.45*rub,pit,grain,fine),saturate(.15+.6*pit-.29*rub),nh,light,key*nl);
        }
        case 9:{
            let strap=strapChart(p);
            let scuff=seamMask(strap.y,.006,grain);
            let scald=saturate(.64*rub+wear*scuff*(.36+.51*grain)+max(0.,fine)*.18);
            let stitch=saddleStitch(strap.x,strap.y,pitch);
            return rubbedHide(vec4f(scald,pit,grain,fine),stitch,nh,light,key*nl);
        }
        case 11:{
            let growth=hornPattern(uv.y/.401+.002*field,uv.x,26.,13.,.21);
            return light*vec3f(.56,.39,.216)*(1.+.108*growth.x+.23*grain-.31*pit)+.086*key*nl*pow(nh,31.);
        }
        default:{
            return relicGlaze(uv,p.y>1.29,pitch,fill+key*saturate(dot(n,l)),key,saturate(dot(n,h)));
        }
    }
}
