// See packSwarm in sparks.js. The table is small enough to refresh on a
// seek. Evaluate only emitters whose swept footprints cross this 32x16 bin.
@group(1) @binding(2) var<storage,read> Swarm:array<u32>;
@group(1) @binding(3) var<storage,read> Chamber:array<u32>;
var<private> knotWords:u32;
var<private> knot:u32;
var<private> blendTime:f32;
fn swarmWord(i:u32)->f32 {return bitcast<f32>(Swarm[i]);}
fn driveValue(i:u32)->f32 {
    return mix(swarmWord(knot+i),swarmWord(knot+i+knotWords),blendTime);
}
// The trailing shutter stamp is positive even for frame zero. All-zero
// inputs identify the standalone Loft runner, which has no browser host.
fn bareFlight()->bool {return Swarm[3u]==0u;}
fn setupDrive(t:f32) {
    if bareFlight() {
        let open=smoothstep(3.8,14.,t);
        let boost=smoothstep(12.96,13.19,t);
        let hush=smoothstep(12.47,12.66,t)*(1.-smoothstep(12.93,13.06,t));
        let pilot=.14*smoothstep(9.,12.44,t)*(1.-.93*hush);
        let idle=(.19+.051*sin(3.*t)+.10*open)*(1.-.77*hush);
        burn=vec4f(t,open,mix(idle,1.,boost),mix(pilot,1.,boost));
        fieldMotion=1.1*open;
        return;
    }
    let index=select(0u,1u,t>=swarmWord(2u));
    knotWords=16u+8u*Swarm[0];
    knot=8u+index*knotWords;
    let a=swarmWord(1u+index);
    blendTime=saturate((t-a)/max(1.e-6,swarmWord(2u+index)-a));
    flyPressure=driveValue(3u);
    fieldMotion=mix(swarmWord(4u+index),swarmWord(5u+index),blendTime);
    emberLight=vec4f(driveValue(12u),driveValue(13u),driveValue(14u),driveValue(15u));
    burn=vec4f(t,driveValue(0u),driveValue(1u),driveValue(2u));
    for(var j=0u;j<8u;j++) {flyLight[j]=driveValue(4u+j);}
}
fn intakeLight(rd:vec3f)->vec3f {
    let xy=rd.xy+vec2f(1.e-8,0.);
    let u=fract(atan2(xy.y,xy.x)*.159154943);
    let row=min(510.999,atan2(length(xy),rd.z)/.00245);
    let j=u32(row)*2048u+(u32(u*2048.)&2047u);
    let metal=mix(unpack4x8unorm(Chamber[j]),unpack4x8unorm(Chamber[j+2048u]),fract(row)).rgb;
    let flux=.48+1.37*sq(chamberLight(xy));
    let tint=metal*vec3f(flux,.36+.56*flux,.52+.27*flux);
    return tint*tint*.62;
}
var<private> quartzShift:vec3f;
fn firelight(uv:vec2f,rd:vec3f,depth:f32,region:f32)->vec3f {
    if burn.x>14. {return vec3f(0.);}
    let size=vec2f(frame.size.xy);
    let screenUV=uv*vec2f(size.y/size.x,-1.)+.5;
    let tile=min(vec2u(clamp(screenUV,vec2f(0),vec2f(1))*vec2f(32,16)),vec2u(31,15));
    let cell=tile.x+32u*tile.y;
    let occupied=8u+3u*knotWords;
    if Swarm[occupied+cell]==0u {return vec3f(0.);}
    let words=(Swarm[0]+31u)/32u;
    let start=occupied+512u+words*cell;
    let eye=cam.eye-cam.position;
    let plane=rd/max(.001,dot(rd,cam.front));
    let glass=region==7. && (eye.z+rd.z*depth)>-2.11;
    var light=vec3f(0.);
    for(var k=0u;k<words;k++) {
        var mask=Swarm[start+k];
        while mask!=0u {
            let j=16u+(32u*k+firstTrailingBit(mask))*8u;
            mask&=mask-1u;
            let lava=driveValue(j+7u);
            let origin=eye+select(vec3f(0.),quartzShift,glass && lava==0.);
            let delta=vec3f(driveValue(j),driveValue(j+1u),driveValue(j+2u))-origin;
            let z=dot(delta,cam.front);
            if z<.02 {continue;}
            let energy=driveValue(j+3u);
            // The baseline glow belongs only to a live mote. A zero-energy
            // streak must also be black when a neighbor keeps its tile active.
            if energy<=0. {continue;}
            let tail=-vec3f(driveValue(j+4u),driveValue(j+5u),driveValue(j+6u))*(.019+(.073+.049*energy)*lava);
            // Evaluate on the image plane. A ray-distance radius grows
            // off axis and would cross tile boundaries in the wide macro.
            let offset=delta-z*plane;
            let end=delta+tail;
            let side=end*(z/max(.001,dot(end,cam.front)))-delta;
            let core=(.00235+.0036*energy)*(.76+.96*sqrt(flyPressure)+.45*lava);
            let blur=select(0.,.011*abs(.44-z),burn.x<3.0);
            let radius2=sq(core)+sq(blur)+sq(.57*pixelAngle()*z);
            // Minimize distance plus a cost for age. This also regularizes
            // the tail when projected velocity vanishes at a turning point.
            let s=saturate(-dot(offset,side)/(dot(side,side)+3.*radius2));
            let behind=dot(rd,delta+s*tail)>depth;
            if behind && (!glass || lava>.0 || z>depth+.86) {continue;}
            let d=offset+s*side;
            let q=dot(d,d)/radius2;
            if q>25. {continue;}
            let power=min(2.54*energy,.12+1.16*energy)*(1.-.93*s*s)*select(1.,.81,behind)*sq(core)/radius2;
            let fire=mix(vec3f(.96,1.,.31),vec3f(1.,.088,.003),lava);
            let heat=mix(vec3f(1.,1.,.61),vec3f(1.,.52,.075),lava);
            light+=power*(6.*heat*exp(-q*(2.24+1.7*s)-2.*s*s)+fire*(.66*exp(-q*.58)+.048*exp(-q*.135)));
        }
    }
    return light;
}
