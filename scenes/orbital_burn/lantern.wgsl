// Draw the live chamber directly from the tables written by collect.
// Dials[2] holds the lens. Dials[3] is clocks, brush center and contact.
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
    let f=.48+1.37*s*s;
    let ring=1.-smoothstep(.25,1.25,abs(distance(pos.xy,dials[3].yz)-lens.w));
    let lit=rgb.xyz*vec3f(f,.36+.56*f,.52+.27*f);
    return vec4f(mix(lit,vec3f(1.,.90,.77),ring*(.46+.54*dials[3].w)),1.);
}
struct Point {
    @builtin(position) pos:vec4f,
    @location(0) relative:vec2f,
    @location(1) params:vec3f,
}
@vertex fn mote(@builtin(instance_index) index:u32,@builtin(vertex_index) corner:u32)->Point {
    let offsets=array(vec2f(-1,-1),vec2f(1,-1),vec2f(-1,1),vec2f(-1,1),vec2f(1,-1),vec2f(1,1));
    let fly=sprites[index];
    let lens=dials[2];
    let p=fly.posGlow;
    let depth=p.z+2.19;
    let zoom=520./(max(.02,depth)*lens.z);
    let uv=vec2f(-p.x*lens.x+p.y*lens.y,-dot(p.xy,lens.yx))*zoom;
    let size=(.00235+.0036*p.w)*(.76+.96*sqrt(vessel[11]))*zoom;
    let r=length(vec3f(size,.011*(.44-depth)*zoom,.65));
    let offset=offsets[corner]*max(5.*r,10.3*dials[3].x);
    let intensity=min(1.,1.68*p.w+.30*min(1.,p.w/.009))*min(1.,1.42*size/r);
    let pos=vec4f((uv+offset)/vec2f(600.,-260.),select(-1.,0.,depth>=.02),1.);
    return Point(pos,offset,vec3f(r,intensity,fly.clock.x));
}
@fragment fn lantern(p:Point)->@location(0) vec4f {
    let dist=length(p.relative);
    let u=dist/p.params.x;
    let body=exp(-.91*u*u);
    let halo=max(0.,exp(-.149*u*u)-.024);
    var light=(vec3f(.80,.96,.22)*body+vec3f(.27,.21,.049)*halo+
               vec3f(.61,.67,.86)*exp(-3.9*u*u))*p.params.y;
    if dials[3].x>0. && dist>7.7 && dist<10.3 {
        let phase=fract(atan2(p.relative.x,-p.relative.y)/tau+1.);
        let arc=1.-smoothstep(.18,1.28,abs(dist-9.));
        if phase<p.params.z {light+=vec3f(.66,.76,.82)*arc;}
    }
    return vec4f(light,0.);
}
