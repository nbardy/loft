//@import "../../stdlib/core/frame_uniform.wgsl"
//@import "../../stdlib/lighting/directional_irradiance.wgsl"
//@import "../../stdlib/lighting/ravine_canopy.wgsl"
//@import "site.wgsl"
//@import "valley.wgsl"
//@import "view.wgsl"
//@import "field.wgsl"
//@import "../../stdlib/domains/plunge.wgsl"

@group(1) @binding(3) var<storage,read> LightCells:array<vec4f>;
@group(1) @binding(4) var<storage,read> Occupied:array<u32>;
@group(2) @binding(0) var<storage,read_write> Footprints:array<atomic<u32>>;
@group(2) @binding(1) var<storage,read_write> OutCells:array<vec4f>;
@group(2) @binding(2) var<storage,read_write> OutProbes:array<DiffuseSH>;

@compute @workgroup_size(128) fn empty_medium(@builtin(global_invocation_id) g:vec3u) {
    if Controls[6].y!=0. {atomicStore(&Footprints[g.x],0u);}
}

// Each microtriangle contributes a fixed-point projected area. A second
// integer selects a representative normal and pigment. Use triangle id
// to break ties rather than letting GPU dispatch order decide the colour.
@compute @workgroup_size(64) fn cover(@builtin(global_invocation_id) g:vec3u) {
    if Controls[6].y==0. || studio()==4u {return;}
    if !wilderness() && g.x>=BASE_COUNT/3u {return;}
    let a=vertex_at(g.x*3u);
    if a.tag==0u {return;}
    let q=cell_at(position(a));
    let x=cell_at(position(vertex_at(g.x*3u+1u)))-q;
    let y=cell_at(position(vertex_at(g.x*3u+2u)))-q;
    let area=.5*length(cross(x,y));
    if area<.000002 {return;}
    let span=sqrt(max(dot(x,x),max(dot(y,y),dot(x-y,x-y))));
    let r=u32(clamp(ceil(1.46*span),1.,12.));
    let mass=u32(max(1.,round(8192.*area/f32(r*r))));
    // Both tables together submit under 2^22 triangles. Reserve
    // 22 bits for identity, including zero for an unoccupied cell.
    let rank=(min(1023u,mass)<<22u)|(g.x+1u);
    for(var j=0u;j<r;j++){
        for(var i=0u;i<2u*(r-j)-1u;i++){
            let uv=(vec2f(f32(i/2u),f32(j))+f32((i&1u)+1u)/3.)/f32(r);
            let p=q+uv.x*x+uv.y*y;
            if all(p>=vec3f(0)) && all(p<vec3f(DIM)) {
                let at=index_3d(vec3u(p),DIM)*2u;
                atomicAdd(&Footprints[at],mass);
                atomicMax(&Footprints[at+1u],rank);
            }
        }
    }
}
struct Donor { p:vec3f, n:vec3f, tint:vec3f, opacity:f32, leaf:bool }
fn donor(i:u32)->Donor {
    let amount=f32(Occupied[2u*i])/8192.;
    let choice=(Occupied[2u*i+1u]&4194303u)-1u;
    let vertex=vertex_at(choice*3u);
    let tag=vertex.tag;
    // Fish and botanical charts share the high bits. A silver flank
    // occludes the far side and returns a neutral diffuse component.
    let leaf=tag>=BLADE && tag<25u*BLADE;
    let p=cell_base()+cell_width()*(vec3f(cell_3d(i,DIM))+.5);
    let n=normal_of(vertex);
    let green=step(2.5,Controls[0].z)*smoothstep(.28,.86,n.y);
    var tint=mix(vec3f(.154,.138,.119),vec3f(.085,.128,.029),green);
    if tag==BED {tint=vec3f(.184,.139,.088);}
    if woody(tag) {tint=vec3f(.091,.061,.04);}
    if leaf {tint=vec3f(.118,.232,.04);}
    if tag>=25u*BLADE {tint=vec3f(.134,.149,.138);}
    let opacity=1.-exp(-amount*select(2.85,1.02,leaf));
    return Donor(p,n,tint,opacity,leaf);
}
// The aerated stream is an extended secondary source in the canyon.
// Estimate its intercepted fraction over one cell, in the same units as
// the opaque donors. Changes in sky or solar power carry into both views.
fn water_donor(i:u32)->vec4f {
    if !wilderness() {return vec4f(0.);}
    let p=cell_base()+cell_width()*(vec3f(cell_3d(i,DIM))+.5);
    if abs(p.x-LIP.x)>1.29 || p.z<LIP.z-.25 || p.z>LIP.z+2.01 ||
        p.y<level() || p.y>LIP.y+.23 {return vec4f(0.);}
    let jet=Plunge(LIP,FALL_WIDTH,THROW_M,level());
    let density=plunge_density(jet,p,clock_s(),cell_width());
    let intercept=1.-exp(-cell_width()*dot(density,vec3f(1.)));
    if intercept<.0001 {return vec4f(0.);}
    let sun=depth_test(on_shadow_map(p));
    let flux=outside(p,UP)*.542+key_rgb()*sun*.287;
    return vec4f(flux*intercept*Controls[5].y,intercept);
}
@compute @workgroup_size(64) fn inject(@builtin(global_invocation_id) g:vec3u) {
    if Controls[6].y==0. {return;}
    if Occupied[2u*g.x]==0u {OutCells[g.x]=water_donor(g.x);return;}
    let a=donor(g.x);
    let facing=dot(a.n,sunlight());
    let cosine=max(select(0.,-.52*facing,a.leaf),facing);
    let solar=sun_path(a.p+a.n*(cell_width()*.42),a.n,.004,4u);
    let sun=solar.w+solar.rgb;
    let energy=key_rgb()*(cosine*sun*Controls[5].y*a.opacity);
    OutCells[g.x]=vec4f(a.tint*energy,a.opacity);
}
@compute @workgroup_size(64) fn return_light(@builtin(global_invocation_id) g:vec3u) {
    if Controls[6].y==0. || Occupied[g.x*2u]==0u || Controls[5].y==0. {return;}
    let a=donor(g.x);
    let light=incident_probe(a.p+a.n*(.94*cell_width()));
    var fill=diffuse_irradiance(light,a.n);
    if a.leaf {fill+=.42*diffuse_irradiance(light,-a.n);}
    let indirect=a.tint*(Controls[5].y*a.opacity)*fill;
    OutCells[g.x]+=vec4f(indirect,0.);
}

const MIP_START=array<u32,4>(0u,307200u,345600u,350400u);
fn reduce_cells(i:u32,depth:u32) {
    if Controls[6].y==0. {return;}
    let dims=DIM/(1u<<depth);
    if i>=dims.x*dims.y*dims.z {return;}
    let parent=cell_3d(i,dims);
    let base=MIP_START[depth-1u]+index_3d(parent*2u,dims*2u);
    let y=dims.x*2u;
    let z=y*dims.y*2u;
    let v=ravine_merge_octant_12path(OutCells[base],OutCells[base+1u],OutCells[base+y],OutCells[base+y+1u],
        OutCells[base+z],OutCells[base+z+1u],OutCells[base+z+y],OutCells[base+z+y+1u]);
    OutCells[MIP_START[depth]+i]=v;
}
@compute @workgroup_size(64) fn half_size(@builtin(global_invocation_id) g:vec3u) {reduce_cells(g.x,1u);}
@compute @workgroup_size(64) fn quarter_size(@builtin(global_invocation_id) g:vec3u) {reduce_cells(g.x,2u);}
@compute @workgroup_size(64) fn eighth_size(@builtin(global_invocation_id) g:vec3u) {reduce_cells(g.x,3u);}

fn cell_sample(p:vec3f,depth:u32)->vec4f {
    let span=1u<<depth;
    let size=DIM/span;
    let coord=clamp(p/f32(span)-.5,vec3f(0.),vec3f(size-1u));
    let lo=min(vec3u(coord),size-2u);
    let frac=coord-vec3f(lo);
    let base=MIP_START[depth]+index_3d(lo,size);
    let dy=size.x;
    let dz=dy*size.y;
    let a=mix(LightCells[base],LightCells[base+1u],frac.x);
    let b=mix(LightCells[base+dy],LightCells[base+dy+1u],frac.x);
    let c=mix(LightCells[base+dz],LightCells[base+dz+1u],frac.x);
    let d=mix(LightCells[base+dz+dy],LightCells[base+dz+dy+1u],frac.x);
    return mix(mix(a,b,frac.y),mix(c,d,frac.y),frac.z);
}

fn integrate_cone(origin:vec3f,d:vec3f)->vec3f {
    var t=.78;
    var tr=1.;
    var color=vec3f(0.);
    for(var step_i=0u;step_i<24u;step_i++){
        let pos=origin+d*t;
        if any(pos<vec3f(0.)) || any(pos>=vec3f(DIM)) || tr<.008 {break;}
        let depth=u32(clamp(round(log2(.362*t)),0.,3.));
        let sample_v=cell_sample(pos,depth);
        color+=tr*sample_v.rgb;
        tr*=1.-sample_v.a;
        t+=f32(1u<<depth);
    }
    return color+tr*outside(cell_base()+origin*cell_width(),d);
}
@compute @workgroup_size(64) fn gather(@builtin(global_invocation_id) g:vec3u) {
    if Controls[6].y==0. {return;}
    let q=vec3f(cell_3d(g.x,DIM/2u)*2u+1u);
    var sh:DiffuseSH;
    for(var j=0u;j<48u;j++){
        let direction=sector_direction(j/2u,f32(j&1u));
        let rgb=integrate_cone(q,direction);
        project_irradiance(&sh,direction,rgb/48.);
    }
    OutProbes[g.x]=sh;
}
