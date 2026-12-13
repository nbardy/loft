// The original inspection rig stays available for matched baselines.
// Legacy authors can use any region, including zero.
fn fieldSurface(region:f32)->bool {return true;}
fn fieldRoll()->f32 {return 0.;}
fn fieldGain()->f32 {return 1.;}
fn lighting(p:vec3f,n:vec3f,v:vec3f,id:f32,fp:f32)->vec3f {
    let rig=frameRig();
    var c=Coat(vec3f(.37,.33,.29),n,.5,0.,vec3f(0));
    if rig.x!=1. {c=pigment(p,n,v,id,fp);}
    if rig.x==2. {return c.color;}
    if rig.x==3. {return .5+.5*c.n;}
    if rig.x==4. {return vec3f(c.rough);}
    let l=normalize(vec3f(sin(rig.y),.72,cos(rig.y)));
    var ao=0.;
    for(var j=0;j<5;j++){
        let t=.006*exp2(f32(j)*1.44);
        ao+=saturate(1.-field(p+n*t).x/t)*.202;
    }
    var vis=1.;
    var t=.005;
    for(var i=0;i<46;i++){
        let d=field(p+n*.003+l*t).x;
        vis=min(vis,10.*max(d,0.)/t);
        t+=max(.002,.8*d);
        if t>3.6 || vis<.015 {break;}
    }
    let occ=sq(1.-ao);
    let r=reflect(-v,c.n);
    let fres=mix(vec3f(.038),c.color,c.metal);
    let sky=mix(vec3f(.026,.045,.073),vec3f(.281,.391,.61),smoothstep(-.55,.72,r.y));
    let band=exp(-sq((r.y-.19)/(.04+.41*c.rough)));
    let illum=vec3f(.147,.21,.304)*(.88+.46*n.y);
    let f=mix(fres,vec3f(.84),pow(1.-saturate(dot(c.n,v)),5.));
    let bounce=illum*c.color*(1.-c.metal)+f*(sky+band*.51)*(1.-.8*c.rough);
    let key=direct(c,v,l,.088)*vec3f(2.63,2.19,1.71)*vis;
    let edge=normalize(vec3f(.82,.41,-.97));
    let rim=direct(c,v,edge,.25)*vec3f(.75,1.04,1.39);
    return bounce*occ+(key+rim)*sqrt(occ)+c.glow;
}
