{{EMBER}}
@group(1) @binding(3) var<storage,read> Chamber:array<u32>;

fn bore(pos:vec2f)->vec4f {
    let rd=boreRay(pos,jitter);
    let alpha=boreAlpha(rd);
    if alpha<=0. {return vec4f(0.);}

    // A ray entering the lip hits the seat or the far cylinder root.
    // The far root remains correct when the eye is outside the cylinder.
    var xy=eye.xy+rd.xy*((-1.355-eye.z)/max(.00001,rd.z));
    var z=.835;
    if dot(xy,xy)>.434*.434 {
        let b=dot(eye.xy,rd.xy);
        let a=dot(rd.xy,rd.xy);
        let gap=.434*.434-dot(eye.xy,eye.xy);
        let d=(sqrt(max(0.,b*b+a*gap))-b)/max(a,1.e-10);
        xy=eye.xy+d*rd.xy;
        z=eye.z+rd.z*d+2.19;
    }

    // Wrap both angular taps at the seam. The coarse lighting grid
    // uses the same coordinates and its own wrap in lightCells().
    let x=fract(atan2(xy.y,xy.x+1.e-8)/6.28318530718)*2048.;
    let y=min(510.999,atan2(length(xy),z)/.00336);
    let row=u32(y)*2048u;
    let j=row+(u32(x)&2047u);
    let h=row+((u32(x)+1u)&2047u);
    let metal=mix(mix(unpack4x8unorm(Chamber[j]),unpack4x8unorm(Chamber[h]),fract(x)),
                  mix(unpack4x8unorm(Chamber[j+2048u]),unpack4x8unorm(Chamber[h+2048u]),fract(x)),fract(y));
    let cell=lightCells(x,y);
    let samples=vec4u(Chamber[cell.x],Chamber[cell.y],Chamber[cell.x+128u],Chamber[cell.y+128u]);
    return vec4f(boreRadiance(intakeTint(metal,x,y,samples)),alpha);
}
