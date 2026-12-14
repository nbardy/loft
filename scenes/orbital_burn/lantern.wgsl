// Draw the live chamber directly from the tables written by collect.
struct Sprite { posGlow:vec4f, velocityEscape:vec4f, clock:vec4f }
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
    let j=u32(y)*2048u+(u32(a*2048.)&2047u);
    let rgb=mix(unpack4x8unorm(intake[j]),unpack4x8unorm(intake[j+2048u]),fract(y));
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
    @location(2) jet:vec3f,
}
@vertex fn mote(@builtin(instance_index) index:u32,@builtin(vertex_index) corner:u32)->Point {
    let offsets=array(vec2f(0,0),vec2f(1,0),vec2f(0,1),vec2f(0,1),vec2f(1,0),vec2f(1,1));
    let fly=sprites[index];
    let lens=dials[2];
    let p=fly.posGlow;
    let depth=p.z+2.19;
    let zoom=520./(max(.02,depth)*lens.z);
    let uv=vec2f(-p.x*lens.x+p.y*lens.y,-dot(p.xy,lens.yx))*zoom;
    let id=fly.clock.y;
    let t=f32(bitcast<u32>(vessel[4]))/96.;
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
    return Point(pos,local,vec4f(r,p.w,id,fly.clock.x),vec3f(axis,t));
}
@fragment fn lantern(p:Point)->@location(0) vec4f {
    let dist=length(p.relative);
    var light=coalColor(p.relative/p.params.x,p.params.x,p.params.y,p.params.z,p.jet.z);
    if dials[3].x>0. && dist>7.7 && dist<10.3 {
        let v=p.jet.xy*p.relative.x+vec2f(-p.jet.y,p.jet.x)*p.relative.y;
        let phase=fract(atan2(v.x,-v.y)/tau+1.);
        let arc=1.-smoothstep(.18,1.28,abs(dist-9.));
        if phase<p.params.w {light+=vec3f(.66,.76,.82)*arc;}
    }
    return vec4f(light,0.);
}
