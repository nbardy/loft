// Use the same physical samples as the surface runoff. The film belongs
// to a material point. A moving shadow or camera cannot move it.
@group(1) @binding(0) var<storage,read_write> BedFilm:array<vec4f>;
@group(1) @binding(1) var<storage,read> RunoffSurface:array<vec4f>;
@group(1) @binding(2) var<storage,read> SandHistory:array<vec2f>;
@group(1) @binding(3) var<storage,read> SandPatch:array<vec2f>;
@group(1) @binding(4) var<storage,read> Ends:array<vec4f>;
fn patch_domain()->vec4f {return {{DOMAIN}}();}
fn bed_mix()->f32 {return {{MIXING}}();}
{{NOISE}}
{{SAMPLE}}
{{DEPOSIT}}
{{PATCH}}
{{TERRAIN}}
{{RESIDENCE}}
fn gap_at(i:u32,j:u32)->f32 {
    // The first seventeen stations live in the impact survey. Its
    // three lip stations have no correspondence on this part of the back.
    var p:vec3f;
    if i<1632u {p=Ends[i+1920u*j].xyz;}
    else {p=RunoffSurface[i-1632u+6144u*j].xyz;}
    return p.y-bed(p.xz,1.+f32(j)/24.);
}
@compute @workgroup_size(64) fn pickup(@builtin(global_invocation_id) id:vec3u) {
    let i=id.x;
    if i>=7776u {return;}
    let film={{POWDER}}();
    if film.x<=0. {BedFilm[i]=vec4f(0);return;}
    let stop=clamp((frame.eye.w-1.)*24.,0.,144.);
    var low=gap_at(i,0u);
    var load=select(0.,1.,low<=0.);
    var emerged=0.;
    var crossings=0.;
    for(var j=1u;j<=u32(ceil(stop));j++){
        let u=min(1.,stop-f32(j-1u));
        let high=mix(low,gap_at(i,j),u);
        if high>0. && low<=0. {
            emerged=1.+(f32(j-1u)-u*low/(high-low))/24.;
            crossings+=1.;
        }
        load=contact_film(load,vec2f(low,high),u/24.,.036,film.y);
        low=high;
    }
    let residual=load*exp(-max(0.,frame.eye.w-7.)/film.y);
    BedFilm[i]=vec4f(residual,emerged,low,crossings);
}
