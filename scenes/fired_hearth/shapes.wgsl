fn localPoint(p:vec3f)->vec3f{return p;}
fn localDir(p:vec3f)->vec3f{return p;}
fn pickNear(a:vec2f,d:f32,id:f32)->vec2f{return select(a,vec2f(d,id),d<a.x);}
fn blendD(a:f32,b:f32,k:f32)->f32{
    let h=max(k-abs(a-b),0.)/k;
    return min(a,b)-k*h*h*h/6.;
}
fn oval(p:vec3f,r:vec3f)->f32{
    let u=p/r;
    return length(u)*(length(u)-1.)/max(.001,length(u/r));
}
fn tube(p:vec3f,a:vec3f,b:vec3f,r:f32,s:f32)->f32{
    let v=b-a;
    let t=saturate(dot(p-a,v)/dot(v,v));
    return length(p-a-t*v)-mix(r,s,t);
}
fn slab(p:vec3f,r:vec3f,b:f32)->f32{
    let q=abs(p)-r+b;
    return length(max(q,vec3f(0)))+min(0.,max(q.x,max(q.y,q.z)))-b;
}
// Pull the whole dressed figure back to the same rest chart for both passes.
// Counterbalance the loaded left hip without sliding the planted paws.
fn restPoint(world:vec3f)->vec3f{
    let w=loadShift();
    let y=world.y;
    let hip=smoothstep(.39,1.01,y)*(1.-smoothstep(1.09,1.65,y));
    let x=world.x-w*.028*hip;
    let lateral=abs(x);
    let shoulder=smoothstep(.13,.43,lateral)*smoothstep(1.21,1.51,y);
    // Fade over more than 1.5 times the forward reach so the inverse map cannot fold the cloak back on itself.
    let arm=smoothstep(.242,.342,lateral)*smoothstep(.70,.83,y)
        *(1.-smoothstep(.015,.196,-world.z));
    let right=x<0.;
    let elbow=smoothstep(.94,1.215,y)*(1.-smoothstep(1.215,1.56,y));
    let hand=1.-smoothstep(.985,1.26,y);
    let spread=select(.012,.044,right)*elbow+select(.009,.021,right)*hand;
    let swing=select(-.045,-.012,right)*elbow+select(-.027,.098,right)*hand;
    let height=select(-.023,.024,right)*hand+select(-.017,.004,right)*elbow;
    let slope=select(.063,.034,right)*shoulder;
    return vec3f(x-w*sign(x)*arm*spread,
                 y+w*(slope-arm*height-.044*x*hip*(1.-arm)),world.z-w*arm*swing);
}
fn scene(world:vec3f)->vec2f{return restField(restPoint(world));}
fn restField(p:vec3f)->vec2f{
    let box=abs(p-vec3f(0,1,-.14))-vec3f(.57,1.05,.62);
    let bound=max(box.x,max(box.y,box.z));
    if bound>.04{return vec2f(bound,0);}
    let q=vec3f(abs(p.x),p.yz);
    var a=lionBody(p,q,pose());
    a=hearthArmor(a,p,q,kit());
    if p.y>1.41 {
        let h=lionHead(p,expression());
        a=pickNear(a,h.x,h.y);
    }
    // Keep the y partition conservative on rays approaching the braids from below.
    if p.y<=1.41 {a.x=min(a.x,1.42-p.y);}
    return a;
}
