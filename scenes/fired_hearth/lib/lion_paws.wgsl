// Paw and leather share the same outward turn about the heel.
fn pawFrame(q:vec3f,stance:f32)->vec3f{
    let x=q.x-stance;
    return vec3f(.984*x-.178*q.z,q.y,.178*x+.984*q.z);
}

fn instep(s:vec3f)->f32{
    let heel=oval(s-vec3f(0,.056,-.009),vec3f(.071,.068,.084));
    let arch=tube(s,vec3f(0,.092,-.012),vec3f(0,.055,.105),.061,.065);
    let pad=oval(s-vec3f(0,.046,.096),vec3f(.089,.054,.075));
    return blendD(blendD(heel,arch,.031),pad,.026);
}

fn plantedPaw(s:vec3f,pitch:f32)->vec2f{
    var d=instep(s);
    var nail=1.;
    for(var i=0;i<4;i++){
        let k=f32(i)-1.5;
        let inner=1.-.5*(k*k-.25);
        let base=vec3f(k*pitch,.039+.004*inner,.148+.018*inner-.003*k);
        let p=s-base;
        let toe=vec3f(p.x-.126*k*p.z,p.y+.115*p.z,p.z);
        let knuckle=tube(s,vec3f(k*.031,.069,.087),base,.026,.033);
        let bulb=oval(toe,vec3f(.031+.001*inner,.048+.003*inner,.053));
        d=blendD(d,blendD(knuckle,bulb,.013),.009);
        // Flatten only the bearing surface. The nail hooks down in front of it.
        let root=vec3f(0,.014,.036);
        let tip=vec3f(.003*k,-.028-.004*inner,.069);
        nail=min(nail,taperedLock(toe,root,tip,vec3f(.001*k,.005,.009),.013));
    }
    return pickNear(vec2f(-blendD(-d,s.y-.0003,.008),1),max(.0006-s.y,nail),4);
}

fn tailBrush(p:vec3f,bend:f32)->f32{
    var brush=flowingLock(p,vec3f(0,.014,0),vec3f(.009,-.15,-.058),
        vec2f(.012,-bend),vec2f(-.011,-.006),vec2f(.032,.035));
    for(var i=0;i<12;i++){
        let f=f32(i);
        let v=vec2f(cos(2.4*f),sin(2.4*f));
        let root=vec3f(v.x*.014,.011+.009*v.y,v.y*.014);
        let tip=vec3f(.008+.021*v.x,-.146+.029*sin(4.*f),-.056+.016*v.y+.014*cos(f*1.8));
        let a=vec2f(.011,-bend)+v*.024;
        let b=vec2f(-.012,.016)+v*.012;
        brush=min(brush,flowingLock(p,root,tip,a,b,vec2f(.014,.016)));
        brush=min(brush,flowingLock(p,root,tip+vec3f(.008,-.009,.006),a+v*.012,b,.006*vec2f(1)));
    }
    return brush;
}
