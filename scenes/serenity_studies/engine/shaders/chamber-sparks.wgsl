// One coal, 18 historical legs, one wall glint and seven torn fragments.
// Project just those strips. The bore camera looks down +Z from the lip.
{{VIEW}}
{{RICOCHET}}

const radius = .434;
const runLength = .59;
const legs = 18u;
const pieces = 27u;
struct Strip {
    @builtin(position) clip: vec4f,
    @location(0) xy: vec2f,
    @location(1) @interpolate(flat) shape: vec4f, // length, radius in px, age, radiance
    @location(2) @interpolate(flat) coal: vec4f, // seed, time, size, part
}

fn track(f:Flight,t:f32,u:f32)->vec3f {
    let clock=t-u*f.wake;
    let p=phase(f,clock);
    let a=f.angle+floor(p)*f.turn;
    let chord=mix(direction(a),direction(a+f.turn),fract(p));
    let gust=direction(13.*u+f.seed*7.-t*3.)*(f.size*u*u*1.92);
    return vec3f(chord*f.radial+gust,-1.37-runLength*along(f,clock,runLength));
}

@vertex fn throws(@builtin(vertex_index) v:u32)->Strip {
    var out:Strip;
    out.clip=vec4f(0.,0.,-1.,1.);
    if Lens[16].y==0. {return out;}
    camera();
    if instant>=gates().x || channel!=0 {return out;}
    let index=v/6u;
    let piece=index%pieces;
    let t=instant;
    var f=flight(index/pieces,25u,radius,.62);
    // Greater radial than axial speed keeps a second bounce in the bore.
    f.axial*=.44;
    f.rate*=1.53;
    f.size*=3.1;
    f.radial=radius-.78*f.size;
    let p=phase(f,t);
    let since=fract(p)/f.rate;
    var a=track(f,t,0.);
    var b=a;
    var age=0.;
    var gain=.97+.19*sin(t*(11.+hash1(f.seed+1.)*6.)+f.seed)+.83*exp(-since/.052);
    if piece==0u {
        // A short tangent sets the tumbling head's orientation.
        b=a+(a-track(f,t-.0001,0.));
    } else if piece<=legs {
        age=f32(piece-1u)/f32(legs);
        a=track(f,t,age);
        b=track(f,t,age+1./f32(legs));
        // Never draw a trail from the outlet back to the inlet on respawn.
        if b.z<a.z {return out;}
    } else {
        if since>=.174 || f.size<.002 {return out;}
        let n=vec3f(direction(f.angle+floor(p)*f.turn),0.);
        let tangent=vec3f(-n.y,n.x,0.)*sign(f.turn);
        let origin=vec3f(n.xy*radius,track(f,t-since,0.).z);
        let base=.20*tangent-vec3f(0.,0.,f.axial);
        let flash=1.-since/.174;
        gain=flash*flash;
        if piece==legs+1u {
            a=origin-.053*base;
            b=origin+.079*base;
            gain*=flash;
        } else {
            let id=f.seed*14.1+floor(p)*8.2+f32(piece-legs-2u)*2.6;
            let vel=base*(.42+1.7*hash1(id))-n*(.14+.55*hash1(id+4.))
                +tangent*(1.07*hash1(id+2.)-.63);
            a=origin+vel*((1.-exp(-6.*since))/6.);
            b=origin+vel*((1.-exp(-6.*max(0.,since-.026)))/6.);
            f.size*=.19;
        }
    }
    let s=(-1.37-a.z)/runLength;
    gain*=smoothstep(0.,.08,s)*(1.-smoothstep(.87,1.,s));
    let start=project(a,{{SIGN}});
    let end=project(b,{{SIGN}});
    let delta=.5*dims*(end.xy/end.w-start.xy/start.w);
    let len=max(.00001,length(delta));
    let dir=delta/len;
    let r=max(.71,f.size*dims.y/(extent.y*(start.w+end.w)));
    let pad=5.*r;
    let corner=array(vec2f(0,-1),vec2f(0,1),vec2f(1,-1),vec2f(1,-1),vec2f(0,1),vec2f(1,1))[v%6u];
    let q=vec2f(mix(-pad,len+pad,corner.x),pad*corner.y);
    let offset=dir*q.x+vec2f(-dir.y,dir.x)*q.y;
    out.clip=vec4f(start.xy+offset*2.*start.w/dims,start.zw);
    out.xy=q/r;
    out.shape=vec4f(len/r,r,age,gain);
    out.coal=vec4f(f.seed,t,f.size,f32(piece));
    return out;
}

@fragment fn burn(m:Strip)->@location(0) vec4f {
    let piece=u32(m.coal.w);
    let q=m.xy;
    let len=m.shape.x;
    var f:Flight;
    f.seed=m.coal.x;
    f.size=m.coal.z;
    let foot=f.size/m.shape.y;
    let t=m.coal.y;
    var light=vec3f(0.);
    if piece==0u {
        light=slag(f,t,q,foot).xyz;
        if f.size<.002 {light=vec3f(1.65,.89,.26)*exp(-dot(q*vec2f(.13,3.),q));}
    } else if piece<=legs {
        let part=saturate(q.x/len);
        let u=m.shape.z+part/f32(legs);
        let blur=max(1./m.shape.y,.62+1.36*u);
        let weight=smoothstep(-blur,blur,q.x)-smoothstep(-blur,blur,q.x-len);
        let e=wake(f,t,u,q.y,foot);
        light=e.xyz*weight*smoothstep(0.,.039,u)*exp(-.5*e.w)*select(.21,.66,f.size>.002);
    } else {
        let d=vec2f(q.x-clamp(q.x,0.,len),q.y);
        let d2=dot(d,d);
        if piece==legs+1u {
            light=vec3f(3.8,2.6,1.16)*exp(-2.6*d2)+vec3f(.66,.19,.025)*exp(-.16*d2);
        } else {
            light=vec3f(3.,1.88,.61)*exp(-d2);
        }
    }
    return vec4f(light*m.shape.w,0.);
}
