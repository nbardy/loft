{{CORE}}
@group(1) @binding(0) var<storage,read_write> ContinuumBank:array<ContinuumRow>;
@group(1) @binding(1) var<storage,read> ContinuumStatus:array<ContinuumState>;
fn continuum_load(i:u32)->ContinuumRow {return ContinuumBank[i];}
fn tissue_rand(i:u32)->f32{return f32(continuum_hash(i)>>8u)/16777216.;}

// Finite, tapered fissures across the dry layer. Fibres in the inner donor
// follow the direction of travel. Both donors are periodic in metres.
fn tissue_height(p:vec2f,seed:u32,wet:bool)->vec2f {
    var z=0.;
    var cut=0.;
    for(var i=0u;i<54u;i++){
        let k=seed+11u*i;
        let c=vec2f(tissue_rand(k),tissue_rand(k+1u));
        let d=(fract(p/1.024-c+.5)-.5)*1.024;
        let q=select(d,d.yx,wet);
        let span=.04+.32*tissue_rand(k+2u);
        if abs(q.x)>span {continue;}
        let u=q.x/span;
        let width=.006+.018*tissue_rand(k+3u);
        let bend=.32*(tissue_rand(k+4u)-.5)*u+.016*sin(5.*u+6.*c.x);
        let v=(q.y+bend)/width;
        let mask=1.-smoothstep(.14,1.,abs(u));
        let crease=mask*exp(-v*v);
        let shoulder=mask*exp(-.31*(v-1.7)*(v-1.7));
        z+=select(-.0042*crease+.0014*shoulder,.0027*crease-.0006*shoulder,wet);
        cut=max(cut,crease);
    }
    let y=select(p.y,p.x,wet)*6.2831853/1.024;
    let x=select(p.x,p.y,wet)*6.2831853/1.024;
    let ridge=y*16.+2.8*sin(2.*x+y)+1.1*cos(x*3.-y);
    return vec2f(z+.0013*sin(ridge)+.0005*sin(2.*ridge+x*3.),cut);
}
@compute @workgroup_size(64) fn deposit(@builtin(global_invocation_id) gid:vec3u){
    if ContinuumStatus[0].dirty==0u {return;}
    let i=gid.x;
    let bank=i>>16u;
    let state={{INPUTS}}();
    let seed=continuum_hash(state.seed+bank);
    let p=(vec2f(f32(i&255u),f32((i>>8u)&255u))+.5)*.004;
    let wet=bank!=0u;
    let c=tissue_height(p,seed,wet);
    let e=vec2f(.002,0);
    let slope=vec2f(tissue_height(p+e,seed,wet).x-tissue_height(p-e,seed,wet).x,
                    tissue_height(p+e.yx,seed,wet).x-tissue_height(p-e.yx,seed,wet).x)/.004;
    let r=select(.72+.11*c.y,.36-.07*c.y,wet);
    let change=c.x*6.-.032*c.y;
    let t=ContinuumTexel(vec4f(change*vec3f(1,.46,.28),c.y),vec4f(slope,1000.*c.x,r*r*r*r),
                         vec4f(slope.xxy*slope.xyy,c.y));
    ContinuumBank[continuum_level_offset(bank,0u)+(i&65535u)]=continuum_pack_texel(t,.25);
}
