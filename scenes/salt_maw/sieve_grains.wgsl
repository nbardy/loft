{{SWEEP_TAPER}}
// Trace from birth on each seek. Retain the last impact for inspection.
var<private> incident:vec4f;
struct EnamelHit { age:f32, tooth:u32, point:vec3f, normal:vec3f, velocity:vec3f }

fn overlaps(i:u32,lo:vec3f,hi:vec3f)->bool {
    return all(hi>=ToothBounds[i].xyz) && all(lo<=ToothBounds[i+1u].xyz);
}

fn first_fang(p:vec3f,v:vec3f,birth:f32,age:f32)->EnamelHit {
    var hit=EnamelHit(age+1.,144u,vec3f(0.),vec3f(0.),vec3f(0.));
    let start=u32(12.*birth);
    let finish=min(80u,u32(ceil(12.*(birth+age))));
    for(var tick=start;tick<finish;tick++){
        // Sweep the complete final knot span, even mid-exposure. A
        // moving shutter may reveal a hit but cannot change its time.
        let frac=saturate(12.*birth-f32(tick));
        let a=max(0.,f32(tick)/12.-birth);
        let b=f32(tick+1u)/12.-birth;
        let x=ballistic_grain(p,v,a);
        let y=ballistic_grain(p,v,b);
        let lo=min(x,y);
        // The chord can pass 8.52 mm below a ballistic crest over
        // 1/12 s, more than the extra 6 mm in the broad phase.
        let swept={{MOVING_CUT}}()>.5;
        let sag=vec3f(0.,select(0.,1.22625*(b-a)*(b-a),swept),0.);
        let hi=max(x,y)+sag;
        let box=tick*324u;
        for(var group=0u;group<18u;group++){
            if !overlaps(box+group*2u,lo,hi){continue;}
            for(var j=group*8u;j<(group+1u)*8u;j++){
                if !overlaps(box+36u+2u*j,lo,hi){continue;}
                let row=tick*720u+j*5u;
                var root=ToothPath[row];
                var next=ToothPath[row+720u];
                for(var k=1u;k<=4u;k++){
                    let tip=ToothPath[row+k];
                    let after=ToothPath[row+720u+k];
                    let pad=vec4f(0.,0.,0.,.034);
                    let u=mix(root,next,frac)+pad;
                    let w=mix(tip,after,frac)+pad;
                    let test=sweep_taper_arc(x,y,u,w,next+pad,after+pad,sag);
                    let when=mix(a,b,test.x);
                    if test.x<=1. && when<=age && when<hit.age {
                        let s=test.y;
                        let from_pt=mix(root,next,mix(frac,1.,test.x));
                        let to_pt=mix(tip,after,mix(frac,1.,test.x));
                        let shaft=mix(from_pt,to_pt,s);
                        let off=mix(x,y,test.x)+(4.*test.x*(1.-test.x))*sag-shaft.xyz;
                        let n=off*inverseSqrt(max(1.e-10,dot(off,off)));
                        // Hold material coordinate fixed. Differencing
                        // closest points would erase tangential slip.
                        let delta=mix(next-root,after-tip,s);
                        let tool=12.*(delta.xyz+select(0.,delta.w,swept)*n);
                        let rel=v-vec3f(0.,9.81*when,0.)-tool;
                        if dot(rel,n)<-.001 && dot(n,n)>.99 {
                            hit=EnamelHit(when,j,shaft.xyz+n*(shaft.w+.035),n,tool);
                        }
                    }
                    root=tip;
                    next=after;
                }
            }
        }
        if hit.tooth<144u {break;}
    }
    return hit;
}

fn across_teeth(p:vec3f,v:vec3f,birth:f32,t:f32,caught:f32)->vec4f {
    var x=p;
    var velocity=v;
    var start=birth;
    var wet=caught;
    if {{FANG}}()>0. && {{DENTITION}}().y>0. {
        for(var bounce=0u;bounce<2u;bounce++){
            if t<=start {break;}
            let hit=first_fang(x,velocity,start,t-start);
            if hit.tooth>=144u {break;}
            let rel=velocity-vec3f(0.,9.81*hit.age,0.)-hit.velocity;
            let speed=-dot(rel,hit.normal);
            let slide=rel+hit.normal*speed;
            let rebound=.075*speed;
            let grip=min(1.,.38*(speed+rebound)/max(.001,length(slide)));
            velocity=hit.velocity+rebound*hit.normal+(1.-grip)*slide;
            start+=hit.age;
            x=hit.point;
            if start>=incident.y {incident=vec4f(f32(hit.tooth+1u),start,speed,dot(velocity-hit.velocity,hit.normal));}
            wet=max(wet,.64+.36*smoothstep(.3,9.,speed));
        }
    }
    return vec4f(ballistic_grain(x,velocity,t-start),wet);
}
