// Engine study copy of ../../inserts/pipe-embers.wgsl (fireflies streaming along a feed line, seen only in its sight
// glasses), for PIPE_N pipes at once: each pipe is a polyline of 8 points over stations 1.00..1.29 (PIPE_PTS, warped
// with the ring), the sight glasses are PIPE_SPANS in station, the clock is the film's. Constants come from the block
// in gen/view.wgsl. Drawn additively after the hull, cut against the exposure's depth; it also throws a little warm
// light on the surfaces next to each ember, as the inserts' pass does.
{{VIEW}}
@group(3) @binding(0) var {{Z}}:texture_depth_multisampled_2d;
fn pipeHash(n:f32)->f32 {return fract(sin(n*127.1+311.7)*43758.5453);}
fn pipeSpan(t:f32)->f32 {
    let e=.004;
    var v=0.;
    for(var k=0;k<3;k++){
        let s=PIPE_SPANS[k];
        v=max(v,smoothstep(s.x,s.x+e,t)*(1.-smoothstep(s.y-e,s.y,t)));
    }
    return v;
}
fn pipeQuartz(i:u32,rd:vec3f,tScene:f32)->vec3f {
    let a=PIPE_PTS[i*8u].xyz;
    let d=normalize(PIPE_PTS[i*8u+4u].xyz-a);
    let o=eye-a-d*dot(eye-a,d);
    let v=rd-d*dot(rd,d);
    let vv=dot(v,v);
    let h=dot(o,v);
    let disc=h*h-vv*(dot(o,o)-PIPE_RADIUS*PIPE_RADIUS);
    if disc<=0. || vv<1.e-6 { return vec3f(0.); }
    let t=(-h-sqrt(disc))/vv;
    let axial=-a.z-d.z*dot(eye+rd*t-a,d);
    if t<0. || t>=tScene || pipeSpan(axial)==0. {return vec3f(0.);}
    let n=normalize(o+v*t);
    let r=reflect(rd,n);
    let f=.035+.965*pow(saturate(1.+dot(rd,n)),5.);
    let key=pow(saturate(dot(r,sunDir)),150.);
    let drive=pow(saturate(dot(r,normalize(vec3f(-a.xy,-.56)))),7.);
    // Earthshine and a reflected line of fire on opposite arcs.
    return pipeSpan(axial)*f*(vec3f(.19,.38,.66)*smoothstep(-.3,1.,-r.y)
        +vec3f(5.,1.8,.19)*drive+vec3f(12.,10.,7.)*key);
}
@fragment fn embers(@builtin(position) pos:vec4f)->@location(0) vec4f {
    camera();
    if channel!=0 || !PIPES_ON {discard;}
    let rd=normalize(boreRay(pos.xy,{{SIGN}}));
    let z=textureLoad({{Z}},vec2i(pos.xy),0);
    let depth=depthAB.y/max(1.e-7,depthAB.x-z);
    let along=max(1.e-4,dot(rd,forwardAxis));
    let tScene=select(depth/along,1.e9,z>=1.);
    let surface=eye+rd*tScene;
    let clock=instant;
    var colour=vec3f(0.);
    for(var i=0u;i<PIPE_N;i++){
        if PIPE_GLASS {colour+=pipeQuartz(i,rd,tScene);}
        for(var k=0u;k<PIPE_COUNT;k++){
            let seed=f32(i*PIPE_COUNT+k);
            // Uneven spacing and speed, with a slow surge that bunches them (as the inserts' pass).
            let v=PIPE_SPEED*(.7+.6*pipeHash(seed+3.));
            let s=fract(pipeHash(seed)+clock*v/.29+.025*sin(clock*1.9+seed*1.3));
            let t=1.+.29*s;
            let vis=pipeSpan(t);
            if vis<=0. {continue;}
            let x=s*7.;
            let j=min(6u,u32(x));
            let a=PIPE_PTS[8u*i+j].xyz; let b=PIPE_PTS[8u*i+j+1u].xyz;
            let dir=normalize(b-a);
            let p1=normalize(cross(dir,vec3f(0.,1.,0.)+vec3f(.3,0.,0.)));
            let p2=cross(dir,p1);
            let ang=6.2832*pipeHash(seed+5.)+clock*(1.5+2.*pipeHash(seed+9.));
            let r=PIPE_RADIUS*select(.5,.67,PIPE_GLASS)*sqrt(pipeHash(seed+7.));
            let p=mix(a,b,x-f32(j))+(p1*cos(ang)+p2*sin(ang))*r;
            let flash=pow(max(0.,sin(clock*(3.+2.*pipeHash(seed+17.))+seed*2.3)),24.)*step(.55,pipeHash(seed+11.));
            let glow=(.45+.55*pipeHash(seed+13.)+3.*flash)*vis;
            let tt=dot(p-eye,rd);
            if tt>0. && tt<tScene {
                // The inserts' sizes are for a close-up: never let an ember fall under about a pixel and a half.
                let pix=2.*extent.y*tt/dims.y;
                let rc=max(.0013,1.3*pix);
                let d=length(eye+rd*tt-p);
                let core=exp(-(d*d)/(rc*rc));
                let halo=exp(-d/max(.0035,3.*pix));
                if PIPE_GLASS {
                    let tail=length(eye+rd*tt-p+dir*clamp(dot(p-eye-rd*tt,dir),0.,.012));
                    colour+=glow*(vec3f(1.,.83,.48)*3.6*core+vec3f(1.,.32,.033)*(.58*halo+.52*exp(-tail/(.95*rc))));
                } else {
                    colour+=glow*(vec3f(1.,.78,.42)*3.*core+vec3f(1.,.42,.1)*.35*halo);
                }
            }
            if z<1. {
                let q=surface-p;
                colour+=glow*vec3f(1.,.5,.16)*.000006/(dot(q,q)+.00003);
            }
        }
    }
    return vec4f(colour,1.);
}
