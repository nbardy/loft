// Engine study fork of ../../../orbital_burn/bore.wgsl: draws the feed tubes (FEED_CAP, block in gen/view.wgsl)
// over the painted bore, which is all the throat view shows before the hull appears at 4 s.
{{EMBER}}
@group(1) @binding(3) var<storage,read> Chamber:array<u32>;

fn bore(pos:vec2f)->vec4f {
    let rd=boreRay(pos,jitter);
    let alpha=boreAlpha(rd);
    if alpha<=0. {return vec4f(0.);}

    // A ray entering the lip hits the seat or the far cylinder root.
    // The far root remains correct when the eye is outside the cylinder.
    var reach=(-1.355-eye.z)/max(.00001,rd.z);
    var xy=eye.xy+rd.xy*reach;
    var z=.835;
    if dot(xy,xy)>.434*.434 {
        let b=dot(eye.xy,rd.xy);
        let a=dot(rd.xy,rd.xy);
        let gap=.434*.434-dot(eye.xy,eye.xy);
        let d=(sqrt(max(0.,b*b+a*gap))-b)/max(a,1.e-10);
        xy=eye.xy+d*rd.xy;
        reach=d;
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
    var tint=intakeTint(metal,x,y,samples);
    if FEED_CAPS>0u {
        let hit=feedHit(eye,rd,reach);
        if hit.w>=0. {tint=hit.rgb;}
    }
    return vec4f(boreRadiance(tint),alpha);
}

// Engine study: the feed tubes seen from the throat before the hull is drawn. Each is a chain of capsules
// (FEED_CAP in the block), dark metal lit by the swarm's light cells in its direction, its mouth glowing.
fn feedCapsule(ro:vec3f,rd:vec3f,pa:vec3f,pb:vec3f,r:f32)->f32 {
    let ba=pb-pa; let oa=ro-pa;
    let baba=dot(ba,ba); let bard=dot(ba,rd); let baoa=dot(ba,oa); let rdoa=dot(rd,oa); let oaoa=dot(oa,oa);
    let a=baba-bard*bard; let b=baba*rdoa-baoa*bard; let c=baba*oaoa-baoa*baoa-r*r*baba;
    let h=b*b-a*c;
    if h<0. {return -1.;}
    let t=(-b-sqrt(h))/max(a,1.e-12);
    let y=baoa+t*bard;
    if y>0. && y<baba {return t;}
    let oc=select(ro-pb,oa,y<=0.);
    let b2=dot(rd,oc); let c2=dot(oc,oc)-r*r; let h2=b2*b2-c2;
    if h2>0. {return -b2-sqrt(h2);}
    return -1.;
}
fn feedHit(ro:vec3f,ray:vec3f,reach:f32)->vec4f {
    let rd=normalize(ray);
    var best=reach*length(ray);
    var k=-1;
    for(var i=0u;i<FEED_CAPS;i++) {
        let t=feedCapsule(ro,rd,FEED_CAP[2u*i].xyz,FEED_CAP[2u*i+1u].xyz,FEED_CAP[2u*i].w);
        if t>0. && t<best {best=t;k=i32(i);}
    }
    if k<0 {return vec4f(0.,0.,0.,-1.);}
    let pa=FEED_CAP[2*k].xyz; let pb=FEED_CAP[2*k+1].xyz; let r=FEED_CAP[2*k].w;
    let p=ro+best*rd;
    let along=saturate(dot(p-pa,pb-pa)/dot(pb-pa,pb-pa));
    let n=(p-mix(pa,pb,along))/r;
    let x=fract(atan2(p.y,p.x+1.e-8)/6.28318530718)*2048.;
    let y=min(510.999,atan2(length(p.xy),p.z+2.19)/.00336);
    let cell=lightCells(x,y);
    let samples=vec4u(Chamber[cell.x],Chamber[cell.y],Chamber[cell.x+128u],Chamber[cell.y+128u]);
    let facing=saturate(-dot(n,rd));
    // Copper: the swarm's light in its direction plus a warm grazing rim. The mouth is a glowing collar around a
    // dark bore (only the rim of the end cap glows).
    var c=intakeTint(vec4f(.55*(1.-facing)+.1,.32,0.,0.),x,y,samples)*(.35+.65*(1.-facing))
        +vec3f(.5,.2,.07)*.07*(1.-facing)*(1.-facing);
    if FEED_CAP[2*k+1].w>.5 && along>.86 {c=select(vec3f(.004,.002,.001),vec3f(1.,.3,.06)*(.6+.6*facing),facing<.8);}
    return vec4f(c,best);
}
