// Draw the live chamber directly from the tables written by collect.
struct Sprite { posGlow:vec4f, velocityEscape:vec4f, clock:vec4f, strike:vec4f }
@group(0) @binding(0) var<storage,read> dials:array<vec4f>;
@group(0) @binding(1) var<storage,read> vessel:array<f32>;
@group(0) @binding(2) var<storage,read> sprites:array<Sprite>;
@group(0) @binding(3) var<storage,read> intake:array<u32>;
// Compute and render bind the same buffer in separate passes. Only
// the final 8,192 words are writable lighting samples.
@group(0) @binding(4) var<storage,read_write> litIntake:array<u32>;
const tau=6.28318530718;
const center=vec2f(600.,260.);
// One dispatch per displayed frame, including interpolation-only frames.
// The lab is on axis, with its eye 0.835 units behind the intake seat.
@compute @workgroup_size(8,8)
fn illuminate(@builtin(global_invocation_id) id:vec3u) {
    let a=f32(id.x)*tau/128.;
    let theta=f32(id.y)*8.*.00336;
    let radial=vec2f(cos(a),sin(a));
    var p=vec3f(.835*tan(theta)*radial,-1.355);
    var n=vec3f(0.,0.,-1.);
    if theta>atan(.434/.835) {
        p=vec3f(.434*radial,-2.19+.434/tan(theta));
        n=vec3f(-radial,0.);
    }
    let view=normalize(vec3f(0.,0.,-2.19)-p);
    let r=reflect(-view,n);
    let f=.04+.96*pow(1.-saturate(dot(n,view)),5.);
    let count=bitcast<u32>(vessel[1]);
    var sum=vec2f(0.);
    for(var j=0u;j<count;j++) {
        let coal=sprites[j].posGlow;
        if coal.w<=0. {continue;}
        let motion=sprites[j].velocityEscape;
        let delta=coal.xyz-motion.xyz*dials[4].x-p;
        let d2=dot(delta,delta);
        let l=delta*inverseSqrt(max(1.e-9,d2));
        let incident=coal.w*(1.-motion.w)*max(0.,dot(n,l))/(d2+.0009);
        let lobe=1.+80.*max(0.,1.-dot(r,l));
        sum+=vec2f(incident,incident/(lobe*lobe));
    }
    let power=sum*vec2f(.00011,.0023*f);
    litIntake[lightOffset+id.y*128u+id.x]=pack2x16unorm(sqrt(power/(1.+power)));
}
@vertex fn screen(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
    return vec4f(f32(i&1u)*4.-1.,f32(i&2u)*2.-1.,0.,1.);
}
@fragment fn chamber(@builtin(position) pos:vec4f)->@location(0) vec4f {
    let d=(pos.xy-center)*vec2f(1.,-1.);
    let lens=dials[2];
    let a=fract(1.5-(atan2(d.y,d.x)+atan2(lens.y,lens.x))/tau);
    let y=min(510.999,atan(length(d)*lens.z/520.)/.00336);
    // Wrap along the glass so a slow roll cannot jump a texel at the seam.
    let x=a*2048.;
    let row=u32(y)*2048u;
    let j=row+(u32(x)&2047u);
    let h=row+((u32(x)+1u)&2047u);
    let rgb=mix(mix(unpack4x8unorm(intake[j]),unpack4x8unorm(intake[h]),fract(x)),
                mix(unpack4x8unorm(intake[j+2048u]),unpack4x8unorm(intake[h+2048u]),fract(x)),fract(y));
    let cell=lightCells(x,y);
    let samples=vec4u(intake[cell.x],intake[cell.y],intake[cell.x+128u],intake[cell.y+128u]);
    let ring=1.-smoothstep(.25,1.25,abs(distance(pos.xy,dials[3].yz)-lens.w));
    let lit=intakeTint(rgb,x,y,samples);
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
    let axis=coalAxis(id,t);
    let clock=10.3*dials[3].x;
    // No fragments for a cold coal, unless its clock is visible.
    let extent=max(5.*r,clock);
    let local=(2.*offsets[corner]-1.)*extent;
    let offset=axis*local.x+vec2f(-axis.y,axis.x)*local.y;
    let visible=depth>=.02 && (p.w>0. || clock>0.);
    let pos=vec4f((uv+offset)/vec2f(600.,-260.),select(-1.,0.,visible),1.);
    return Point(pos,local,vec4f(r,p.w,id,fly.clock.x),axis,combustion(id,t,p.w));
}
@fragment fn lantern(p:Point)->@location(0) vec4f {
    let dist=length(p.relative);
    var light=coalColor(p.relative/p.params.x,p.params.x,p.jet,true);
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
    let q=mix(vec2f(-3.,-5.),vec2f(7.,5.),offsets[corner]);
    let p=uv+r*(axis*q.x+vec2f(-axis.y,axis.x)*q.y);
    return Contact(vec4f(p/vec2f(600.,-260.),0.,1.),q,vec3f(r,age,sprites[i].clock.y));
}
@fragment fn discharge(p:Contact)->@location(0) vec4f {
    return vec4f(glassColor(p.q,p.params.x,p.params.y,p.params.z),0.);
}
