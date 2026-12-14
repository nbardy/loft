// Draw the live chamber directly from the tables written by collect.
struct Sprite { posGlow:vec4f, velocityEscape:vec4f, clock:vec4f, strike:vec4f }
@group(0) @binding(0) var<storage,read> dials:array<vec4f>;
@group(0) @binding(1) var<storage,read> vessel:array<f32>;
@group(0) @binding(2) var<storage,read> sprites:array<Sprite>;
@group(0) @binding(3) var<storage,read> intake:array<u32>;
const tau=6.28318530718;
const center=vec2f(600.,260.);
@vertex fn screen(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
    return vec4f(f32(i&1u)*4.-1.,f32(i&2u)*2.-1.,0.,1.);
}
@fragment fn copper(@builtin(position) pos:vec4f)->@location(0) vec4f {
    let d=(pos.xy-center)*vec2f(1.,-1.);
    let lens=dials[2];
    let a=fract(1.5-(atan2(d.y,d.x)+atan2(lens.y,lens.x))/tau);
    let y=min(510.999,atan(length(d)*lens.z/520.)/.00245);
    // Wrap along the coil so a slow roll cannot jump a texel at the seam.
    let x=a*2048.;
    let row=u32(y)*2048u;
    let j=row+(u32(x)&2047u);
    let h=row+((u32(x)+1u)&2047u);
    let rgb=mix(mix(unpack4x8unorm(intake[j]),unpack4x8unorm(intake[h]),fract(x)),
                mix(unpack4x8unorm(intake[j+2048u]),unpack4x8unorm(intake[h+2048u]),fract(x)),fract(y));
    let k=u32(a*8.)&7u;
    let s=mix(vessel[12u+k],vessel[12u+((k+1u)&7u)],fract(a*8.));
    let ring=1.-smoothstep(.25,1.25,abs(distance(pos.xy,dials[3].yz)-lens.w));
    let lit=intakeTint(rgb.xyz,y,s,vec4f(vessel[36],vessel[37],vessel[38],vessel[39]));
    return vec4f(mix(lit,vec3f(1.,.90,.77),ring*(.46+.54*dials[3].w)),1.);
}
struct Point {
    @builtin(position) pos:vec4f,
    @location(0) relative:vec2f,
    @location(1) params:vec4f,
    @location(2) @interpolate(flat) axis:vec2f,
    @location(3) @interpolate(flat) jet:vec4f,
}
@vertex fn mote(@builtin(instance_index) index:u32,@builtin(vertex_index) corner:u32)->Point {
    let offsets=array(vec2f(0,0),vec2f(1,0),vec2f(0,1),vec2f(0,1),vec2f(1,0),vec2f(1,1));
    let fly=sprites[index];
    let lens=dials[2];
    let lag=dials[4].x;
    let p=vec4f(fly.posGlow.xyz-fly.velocityEscape.xyz*lag,fly.posGlow.w);
    let depth=p.z+2.19;
    let zoom=520./(max(.02,depth)*lens.z);
    let uv=vec2f(-p.x*lens.x+p.y*lens.y,-dot(p.xy,lens.yx))*zoom;
    let id=fly.clock.y;
    let t=f32(bitcast<u32>(vessel[4]))/96.-lag;
    let r=coalRadius(zoom,id,1.);
    let axis=coalAxis(uv,id,t);
    let clock=10.3*dials[3].x;
    // Align the quad with the jet. A cold coal with clocks off consumes
    // no fragments, even though its oscillator remains in the simulation.
    let reach=select(3.,12.,p.w>.014);
    let bounds=max(vec3f(4.,6.,reach)*r,vec3f(clock));
    let local=mix(-bounds.xy,bounds.zy,offsets[corner]);
    let offset=axis*local.x+vec2f(-axis.y,axis.x)*local.y;
    let visible=depth>=.02 && (p.w>0. || clock>0.);
    let pos=vec4f((uv+offset)/vec2f(600.,-260.),select(-1.,0.,visible),1.);
    return Point(pos,local,vec4f(r,p.w,id,fly.clock.x),axis,combustion(id,t,p.w));
}
@fragment fn lantern(p:Point)->@location(0) vec4f {
    let dist=length(p.relative);
    var light=coalColor(p.relative/p.params.x,p.params.x,p.params.y,p.jet);
    if dials[3].x>0. && dist>7.7 && dist<10.3 {
        let v=p.axis*p.relative.x+vec2f(-p.axis.y,p.axis.x)*p.relative.y;
        let phase=fract(atan2(v.x,-v.y)/tau+1.);
        let arc=1.-smoothstep(.18,1.28,abs(dist-9.));
        if phase<p.params.w {light+=vec3f(.66,.76,.82)*arc;}
    }
    return vec4f(light,0.);
}

struct Contact {
    @builtin(position) pos:vec4f,
    @location(0) q:vec2f,
    @location(1) @interpolate(flat) params:vec3f,
}
@vertex fn strike(@builtin(instance_index) i:u32,@builtin(vertex_index) corner:u32)->Contact {
    let hit=sprites[i].strike;
    let age=hit.w-dials[4].x;
    if age<0. || age>=.5 {
        return Contact(vec4f(0.,0.,-1.,1.),vec2f(0.),vec3f(0.));
    }
    let lens=dials[2];
    let zoom=520./((hit.z+2.19)*lens.z);
    let uv=vec2f(-hit.x*lens.x+hit.y*lens.y,-dot(hit.xy,lens.yx))*zoom;
    let axis=normalize(uv);
    let r=strikeSize(zoom,1.);
    let offsets=array(vec2f(0,0),vec2f(1,0),vec2f(0,1),vec2f(0,1),vec2f(1,0),vec2f(1,1));
    let q=mix(vec2f(-3.,-5.),vec2f(13.,5.),offsets[corner]);
    let p=uv+r*(axis*q.x+vec2f(-axis.y,axis.x)*q.y);
    return Contact(vec4f(p/vec2f(600.,-260.),0.,1.),q,vec3f(r,age,sprites[i].clock.y));
}
@fragment fn discharge(p:Contact)->@location(0) vec4f {
    return vec4f(glassColor(p.q,p.params.x,p.params.y,p.params.z),0.);
}
