// The eight sloping cartridges subtend only a few dozen pixels each on
// the ring. Integrate the insert's hot sheets at lower sample count and
// use short projected chords for the tumbling grit. Preserve open pipes.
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
// The engine and macro lens use the same gas, in bore radii. Interpolate
// eight lattice nodes with two four-wide hashes. No screen-space noise.
fn boreNoise(p:vec3f)->f32 {
    let i=floor(p);
    let f=fract(p);
    let u=f*f*(3.-2.*f);
    let a=dot(i,vec3f(1.,157.,113.))+vec4f(0.,1.,157.,158.);
    let n=mix(fract(sin(a)*43758.5453),fract(sin(a+113.)*43758.5453),u.z);
    let b=mix(n.xz,n.yw,u.x);
    return mix(b.x,b.y,u.y);
}

// Emission coefficient and extinction per radius. Roll about the bore,
// slow the flow at the wall, then fold hot sheets through the cooler gas.
// Each component of the smaller eddy depends only on the other two axes,
// giving a divergence-free perturbation before the wall projection.
fn combustion(p:vec3f,t:f32)->vec4f {
    let r2=dot(p.xy,p.xy);
    let shear=smoothstep(.45,.95,r2);
    let z=p.z+.23*shear;
    let angle=.93*z-.94*t+.87*sin(1.72*z+.49*t)+.85*shear;
    let cs=cos(angle);
    let sn=sin(angle);
    var q=vec3f(mat2x2f(cs,sn,-sn,cs)*p.xy,z);
    let eddy=sin(3.6*q.yzx+1.1*t)+cos(4.3*q.zxy-.74*t);
    let wall=vec3f(q.xy,0.);
    q+=.158*(eddy-shear*wall*dot(eddy,wall)/max(.01,r2));
    q*=vec3f(2.34,2.34,1.14);
    q+=.66*(boreNoise(q.zxy*1.57+vec3f(.4,.3,t*.43))-.5);
    let fuel=.55*boreNoise(q)+.26*boreNoise(q.yzx*2.14+31.)
        +.13*boreNoise(q.zxy*4.36)+.06*boreNoise(q*8.45);
    let sheet=1.-smoothstep(.005,.059,abs(fuel-.658+.045*shear));
    let burn=smoothstep(.447,.736,fuel);
    let heat=burn*burn;
    let fire=vec3f(.33,.049,.005)*heat+vec3f(1.87,.62,.074)*sheet*sheet*(.51+.94*shear);
    let soot=1.-smoothstep(.28,.48,fuel);
    // Thin emission and extinction together so the gas source colour stays fixed.
    return .65*vec4f(vec3f(.007,.001,.0003)+fire,.31+.71*heat+2.13*soot);
}

fn chord(a:f32,turn:f32,p:f32)->vec2f {
    let t=a+floor(p)*turn;
    return mix(vec2f(cos(t),sin(t)),vec2f(cos(t+turn),sin(t+turn)),fract(p));
}

fn pipeQuartz(i:u32,rd:vec3f,tScene:f32)->vec3f {
    let a=PIPE_PTS[i*8u].xyz;
    let d=normalize(PIPE_PTS[i*8u+4u].xyz-a);
    let o=eye-a-d*dot(eye-a,d);
    let v=rd-d*dot(rd,d);
    let vv=dot(v,v);
    let h=dot(o,v);
    let disc=h*h-vv*(dot(o,o)-PIPE_RADIUS*PIPE_RADIUS);
    if disc<=0. || vv<1.e-6 {return vec3f(0.);}
    let t=(-h-sqrt(disc))/vv;
    let axial=-a.z-d.z*dot(eye+rd*t-a,d);
    let window=pipeSpan(axial);
    if t<0. || t>=tScene || window==0. {return vec3f(0.);}
    let n=normalize(o+v*t);
    let r=reflect(rd,n);
    let f=.035+.965*pow(saturate(1.+dot(rd,n)),5.);
    let key=pow(saturate(dot(r,sunDir)),150.);
    let drive=pow(saturate(dot(r,normalize(vec3f(-a.xy,-.56)))),7.);
    let sheen=f*(vec3f(.19,.38,.66)*smoothstep(-.3,1.,-r.y)
        +vec3f(5.,1.8,.19)*drive+vec3f(12.,10.,7.)*key);

    let bore=.82*PIPE_RADIUS;
    let root=h*h-vv*(dot(o,o)-bore*bore);
    if root<=0. {return window*sheen;}
    let front=(-h-sqrt(root))/vv;
    let back=min(tScene,(-h+sqrt(root))/vv);
    if back<=front {return window*sheen;}
    let x=normalize(cross(d,vec3f(0.,1.,0.)));
    let y=cross(d,x);
    let local=transpose(mat3x3f(x,y,d));
    let steps=16;
    let ds=(back-front)/f32(steps);
    let clock=.70*instant+f32(i)*1.536;
    var light=vec3f(0.);
    var trans=1.;
    for(var s=0;s<steps;s++){
        let p=local*(eye-a+rd*(front+(f32(s)+.5)*ds));
        let open=pipeSpan(-a.z-d.z*p.z);
        let gas=combustion((p-vec3f(0.,0.,clock*.81*PIPE_SPEED))/bore,clock);
        let opacity=1.-exp(-gas.w*ds/bore);
        light+=trans*open*gas.xyz*(opacity/gas.w);
        trans*=1.-opacity;
    }

    // At this scale the wake spans only a few pixels. Trace the newest
    // segment back to the previous collision; let the scrape flare there.
    let pixel=2.*extent.y*t/dims.y;
    for(var k=0u;k<PIPE_COUNT;k++){
        let seed=f32(i*PIPE_COUNT+k);
        let speed=PIPE_SPEED*(.7+.6*pipeHash(seed+3.));
        let station=.29*fract(pipeHash(seed)+clock*speed/.29);
        if pipeSpan(1.+station)==0. {continue;}
        let angle=6.2832*pipeHash(seed+5.);
        let turn=1.3+1.36*pipeHash(seed+7.);
        let reach=.904*bore;
        let rate=speed/(2.*reach*sin(.5*turn));
        let phase=clock*rate+14.*pipeHash(seed+9.);
        let head=chord(angle,turn,phase)*reach;
        let ago=min(fract(phase),.53);
        let tail=chord(angle,turn,phase-ago)*reach;
        let p=a-d*station/d.z+x*head.x+y*head.y;
        let q=a-d*(station-speed*ago/rate)/d.z+x*tail.x+y*tail.y;
        let rayOffset=eye-p;
        let delta=q-p;
        let ab=delta-rd*dot(rd,delta);
        let u=saturate(dot(rayOffset,ab)/max(1.e-9,dot(ab,ab)));
        let along=dot(p-eye+u*delta,rd);
        if along<front || along>back {continue;}
        let width=max(.00154,.61*pixel)*(1.-.65*u);
        let dist=length(rayOffset+rd*along-u*delta)/width;
        let flare=exp(-fract(phase)*9.);
        let fire=mix(vec3f(2.52,1.51,.61),vec3f(.63,.103,.013),u);
        let visibility=pow(trans,saturate((along-front)/(back-front)));
        light+=1.15*fire*(.67+flare)*exp(-dist*dist)*visibility;
    }
    return window*(sheen+(1.-f)*light);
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
        if PIPE_GLASS {colour+=pipeQuartz(i,rd,tScene); continue;}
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
            let r=PIPE_RADIUS*.5*sqrt(pipeHash(seed+7.));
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
                colour+=glow*(vec3f(1.,.78,.42)*3.*core+vec3f(1.,.42,.1)*.35*halo);
            }
            if z<1. {
                let q=surface-p;
                colour+=glow*vec3f(1.,.5,.16)*.000006/(dot(q,q)+.00003);
            }
        }
    }
    return vec4f(colour,1.);
}
