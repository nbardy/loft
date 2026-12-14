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
    // Full off-axis intersection. The lens can be outside the cylinder,
    // so use the far wall reached after entering through the aperture.
    let seat=cam.eye.xy+rd.xy*((-1.355-cam.eye.z)/max(.00001,rd.z));
    var xy=seat;
    var z=.835;
    if dot(xy,xy)>sq(.434) {
        let b=dot(cam.eye.xy,rd.xy);
        let a=dot(rd.xy,rd.xy);
        let gap=sq(.434)-dot(cam.eye.xy,cam.eye.xy);
        let d=(sqrt(max(0.,b*b+a*gap))-b)/max(a,1.e-10);
        xy=cam.eye.xy+d*rd.xy;
        z=cam.eye.z+rd.z*d+2.19;
    }
    let u=fract(atan2(xy.y,xy.x+1.e-8)*.159154943);
    let row=min(510.999,atan2(length(xy),z)/.00336);
    let x=u*2048.;
    let j=u32(row)*2048u+(u32(x)&2047u);
    let h=u32(row)*2048u+((u32(x)+1u)&2047u);
    let metal=mix(mix(unpack4x8unorm(Chamber[j]),unpack4x8unorm(Chamber[h]),fract(x)),
                  mix(unpack4x8unorm(Chamber[j+2048u]),unpack4x8unorm(Chamber[h+2048u]),fract(x)),fract(row));
    let cell=lightCells(x,row);
    let tint=intakeTint(metal,x,row,vec4u(Chamber[cell.x],Chamber[cell.y],Chamber[cell.x+128u],Chamber[cell.y+128u]));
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
    let inside=burn.x<4. || region<0.;
    let rayPx=select(project(cam.eye+rd),uv,inside)*size.y*vec2f(1,-1);
    let glass=region==7. && (eye.z+rd.z*depth)>-2.11;
    var light=vec3f(0.);
    for(var k=0u;k<words;k++) {
        var mask=Swarm[start+k];
        while mask!=0u {
            let slot=32u*k+firstTrailingBit(mask);
            let j=16u+slot*8u;
            mask&=mask-1u;
            let energy=driveValue(j+3u);
            if energy<=0. {continue;}
            let tag=Swarm[occupied+512u+words*512u+slot];
            if (tag&0x80000000u)!=0u {
                // Glass points are already on the surface. A cooling bead
                // peels away along the projected surface normal.
                let hit=vec3f(driveValue(j),driveValue(j+1u),driveValue(j+2u));
                let z=dot(hit-eye,cam.front);
                if z<.02 || (z>depth && (!glass || z>depth+.86)) {continue;}
                let p=project(cam.position+hit);
                let n=vec3f(driveValue(j+4u),driveValue(j+5u),driveValue(j+6u));
                let axis=normalize((project(cam.position+hit+.04*n)-p)*vec2f(1,-1)+vec2f(1.e-8,0.));
                let r=strikeSize(size.y/(z*cam.tangent),size.y/520.);
                let offset=(uv-p)*vec2f(1,-1)*size.y/r;
                let q=vec2f(dot(axis,offset),dot(vec2f(-axis.y,axis.x),offset));
                if q.x < -3. || q.x>7. || abs(q.y)>5. {continue;}
                let leak=glassColor(q,r,driveValue(j+7u),f32(tag&0x7fffffffu));
                light+=leak*leak*energy*1.8;
                continue;
            }
            let lava=driveValue(j+7u);
            let origin=eye+select(vec3f(0.),quartzShift,glass && lava==0.);
            let delta=vec3f(driveValue(j),driveValue(j+1u),driveValue(j+2u))-origin;
            let z=dot(delta,cam.front);
            if z<.02 {continue;}
            let id=f32(tag);
            let behind=dot(rd,delta)>depth;
            if behind && (!glass || lava>0. || z>depth+.86) {continue;}
            let zoom=size.y/(z*cam.tangent);
            let centerPx=project(cam.eye+delta)*size.y*vec2f(1,-1);
            let offset=rayPx-centerPx;
            let physical=(.00375+.0009*energy)*(.92+.37*sqrt(flyPressure)+.46*lava)*zoom;
            let radius2=select(physical*physical+.39,sq(coalRadius(zoom,id,size.y/520.)),inside);
            if dot(offset,offset)>=25.*radius2 {continue;}
            let r=sqrt(radius2);
            let axis=coalAxis(id,burn.x);
            let q=vec2f(dot(axis,offset),dot(vec2f(-axis.y,axis.x),offset))/r;
            let fire=coalColor(q,r,combustion(id,burn.x,energy),inside);
            // Normalize the footprint of distant points instead of stretching
            // them with velocity. Shutter samples carry actual motion blur.
            let power=select((1.+.52*lava)*select(1.,.81,behind)*min(1.,1.56*physical/r),1.,inside);
            light+=fire*fire*1.85*power;
        }
    }
    return light;
}
