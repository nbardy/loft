@group(1) @binding(1) var<storage,read> Mesh:array<Vertex>;
@group(1) @binding(2) var<storage,read> Probes:array<DiffuseSH>;
@group(1) @binding(6) var<storage,read> Banks:array<vec4u>;
const BASE_COUNT=5588736u;
fn vertex_at(i:u32)->Vertex {
    if i<BASE_COUNT {return Mesh[i];}
    if !wilderness() {return Vertex(0.,0.,0.,0u,0u,0u);}
    return unpack_bank(Banks[i-BASE_COUNT]);
}
const DIM=vec3u(80,48,80);
fn cell_width()->f32 {return select(.0525,.24,wilderness());}
fn cell_base()->vec3f {return select(vec3f(-2.1,-.3675,-2.1),vec3f(-9.6,-1.44,-14.6),wilderness());}
fn cell_at(p:vec3f)->vec3f {return (p-cell_base())/cell_width();}
fn index_3d(ijk:vec3u,dims:vec3u)->u32 {return ijk.x+dims.x*(ijk.y+dims.y*ijk.z);}
fn cell_3d(i:u32,dims:vec3u)->vec3u {return vec3u(i%dims.x,(i/dims.x)%dims.y,i/(dims.x*dims.y));}
fn bit_corner(i:u32)->vec3u {return (vec3u(i)>>vec3u(0,1,2))&vec3u(1);}

fn add_probe(a:ptr<function,DiffuseSH>,b:DiffuseSH,w:f32) {
    (*a).mean+=b.mean*w;
    (*a).x+=b.x*w;(*a).y+=b.y*w;(*a).z+=b.z*w;
    (*a).xx+=b.xx*w;(*a).yy+=b.yy*w;
    (*a).xy+=b.xy*w;(*a).yz+=b.yz*w;(*a).zx+=b.zx*w;
}
fn incident_probe(p:vec3f)->DiffuseSH {
    let dims=DIM/2u;
    let q=clamp(.5*cell_at(p)-.5,vec3f(0),vec3f(dims-1u));
    let ijk=min(vec3u(q),dims-2u);
    let v=q-vec3f(ijk);
    var sh:DiffuseSH;
    for(var j=0u;j<8u;j++){
        let o=bit_corner(j);
        let w=select(1.-v,v,o==vec3u(1));
        add_probe(&sh,Probes[index_3d(ijk+o,dims)],w.x*w.y*w.z);
    }
    return sh;
}
fn probe_mix(p:vec3f)->f32 {
    let grid=cell_at(p);
    let border=min(grid,vec3f(DIM)-grid);
    return smoothstep(.5,4.,min(border.x,min(border.y,border.z)));
}
fn sky_cosine(p:vec3f,n:vec3f)->vec3f {
    let up=.5+.5*n.y;
    let d=safe_unit(.71*n+UP);
    return mix(vec3f(.066,.065,.049)*Controls[5].z,outside(p,d),up);
}
