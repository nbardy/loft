// Tags 1 coat, 2 mane, 3 cream, 4 horn-black, 5 amber.
fn lionBody(p:vec3f,q:vec3f,rig:vec3f)->vec2f{
    let y=p.y;
    var a=vec2f(oval(p-vec3f(0,1.35,0),vec3f(.223,.32,.142)),1);
    a=pickNear(a,oval(p-vec3f(0,1.63,0),vec3f(.144,.21,.127)),2);
    let wrist=vec3f(rig.y,.966,.045);
    let handBound=length(q-wrist)-.234;
    if handBound<.04 {
        let hand=lionHand(q-wrist,curl()*select(.84,1.,p.x>0.));
        a=pickNear(a,hand.x,hand.y);
    } else {
        a.x=min(a.x,handBound);
    }
    let fit=feet();
    if y<.27 {
        let paw=plantedPaw(pawFrame(q,rig.x),fit.x);
        a=pickNear(a,paw.x,paw.y);
    } else {
        a.x=min(a.x,y-.17);
    }
    let t=saturate((.93-y)/.68);
    let end=vec3f(rig.z,.25,-.625);
    let tail=vec3f(rig.z*t*t,.93-.68*t,-.16-.465*t+.068*sin(6.283*t));
    a=pickNear(a,length(p-tail)-mix(.039,.024,t),1);
    let bound=length(p-end)-.22;
    if bound<.04 {
        a=pickNear(a,tailBrush(p-end,fit.z),2);
    } else {
        a.x=min(a.x,bound);
    }
    return a;
}
