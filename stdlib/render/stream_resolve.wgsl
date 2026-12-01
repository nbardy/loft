// Retained radiance and first-hit range on full-sphere octahedral maps.
// The caller supplies a river-coordinate chart, probe sites and scene ray queries.
@group(1) @binding(5) var<storage,{{POOL_ACCESS}}> PoolOptics:array<vec4f>;
const PROBE_GRID=vec2i(7,25);
const PROBE_WIDTH=96;
const PROBE_TEXELS=PROBE_WIDTH*PROBE_WIDTH;
fn probe_origin(cell:vec2i)->vec3f {
    return probe_site((vec2f(cell)+.5)/vec2f(PROBE_GRID));
}
fn oct_fold(q:vec2f)->vec2f {return (1-abs(q.yx))*select(vec2f(-1),vec2f(1),q>=vec2f(0));}
fn probe_index(cell:vec2i)->i32 {return (cell.x+cell.y*PROBE_GRID.x)*(PROBE_TEXELS+1);}
fn probe_texel(base:i32,uv:vec2i)->vec4f {
    let k=clamp(uv,vec2i(0),vec2i(PROBE_WIDTH-1));return PoolOptics[base+k.y*PROBE_WIDTH+k.x];
}
fn probe_uv(d:vec3f)->vec2f {
    let q=d/(abs(d.x)+abs(d.y)+abs(d.z));return (.5+.5*select(oct_fold(q.xz),q.xz,q.y>=0))*f32(PROBE_WIDTH)-.5;
}
fn sample_probe(cell:vec2i,p:vec3f,d:vec3f)->vec3f {
    let base=probe_index(cell);let offset=p-PoolOptics[base+PROBE_TEXELS].xyz;let uv=probe_uv(d);
    let range=probe_texel(base,vec2i(round(uv))).w;
    // Project the receiver ray back into the probe using its measured first
    // surface. A far sky sample approaches a direction-only environment map.
    let q=probe_uv(offset+d*max(.02,range-dot(offset,d)));let ij=vec2i(floor(q));let f=fract(q);
    return mix(mix(probe_texel(base,ij).rgb,probe_texel(base,ij+vec2i(1,0)).rgb,f.x),
        mix(probe_texel(base,ij+vec2i(0,1)).rgb,probe_texel(base,ij+vec2i(1)).rgb,f.x),f.y);
}
fn creek_radiance(p:vec3f,d:vec3f)->vec3f {
    let q=clamp(bed_chart(p.xz)*vec2f(PROBE_GRID)-.5,vec2f(0),vec2f(PROBE_GRID-1));let ij=vec2i(q);
    let next=min(ij+1,PROBE_GRID-1);let f=fract(q);
    return mix(mix(sample_probe(ij,p,d),sample_probe(vec2i(next.x,ij.y),p,d),f.x),
               mix(sample_probe(vec2i(ij.x,next.y),p,d),sample_probe(next,p,d),f.x),f.y);
}
fn sample_bed(xz:vec2f)->vec4f {
    let chart=bed_chart(xz)*vec2f(BED_SIZE)-.5;
    let base=vec2i(floor(chart));let f=fract(chart);var sum=vec4f(0);var norm=0.;
    for(var y=0;y<2;y++){for(var x=0;x<2;x++){
        let k=clamp(base+vec2i(x,y),vec2i(0),BED_SIZE-1);let tap=CreekBed[k.y*BED_SIZE.x+k.x];
        let w=select(1-f.x,f.x,x==1)*select(1-f.y,f.y,y==1)*tap.valid.x;
        sum+=tap.radiance_depth*w;norm+=w;
    }}
    return sum/max(norm,1e-8);
}
fn stream_transmission(p:vec3f,d:vec3f)->vec3f {
    // At the water-to-bed angles allowed by Snell, use successive vertical
    // projections onto the 4 x 10 cm bathymetric cache. Clamp the reach near banks.
    var t=.04;var bed=vec4f(0);
    for(var i=0;i<4;i++){
        bed=sample_bed(p.xz+d.xz*t);
        t=clamp((p.y-bed.w)/max(.25,-d.y),.004,1.6);
    }
    return bed.rgb*tannin_transmittance(t);
}
