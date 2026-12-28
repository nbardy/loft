//@import "../../../stdlib/domains/bedded_rock.wgsl"
//@import "../../../stdlib/materials/karst.wgsl"
//@import "../../../stdlib/lighting/transmittance_mip.wgsl"

struct Pair { a:vec4f, b:vec4f }
@group(2) @binding(0) var<storage,read_write> OutRows:array<Pair>;
@group(1) @binding(0) var<storage,read> Values:array<Pair>;
const RADII = vec3f(.86,.48,.63);

// Select one submitted vertex at a grid node, including the last row and column.
fn corner(face:u32, ij:vec2u, r:u32)->u32 {
    let cell = min(ij,vec2u(r-1u));
    let k = ij-cell;
    return 6u*((face*r+cell.y)*r+cell.x)+select(k.x,5u-3u*k.x,k.y!=0u);
}

fn mip_probe(mask:u32)->vec4f {
    var c:array<vec4f,8>;
    for (var i=0u; i<8u; i++) {
        let rgb = vec3f((vec3u(i)>>vec3u(0,1,2))&vec3u(1));
        c[i] = vec4f(rgb,1.)*f32((mask>>i)&1u);
    }
    return axial_mip(c[0],c[1],c[2],c[3],c[4],c[5],c[6],c[7]);
}

@compute @workgroup_size(64)
fn measure(@builtin(global_invocation_id) gid:vec3u) {
    let i = gid.x;
    if i>=arrayLength(&OutRows) { return; }
    var r = 80u;
    var form = 2.;
    var index:u32;
    if i<256u {
        // Two fill states at each of 128 equator nodes on four sides.
        index = corner(1u+i/64u,vec2u(1u+5u*((i%64u)/2u)/2u,40u),r);
    } else if i<2200u {
        let edge = (i-256u)/81u;
        let t = (i-256u)%81u;
        let end = (edge%2u)*r;
        index = corner(edge/4u,select(vec2u(end,t),vec2u(t,end),edge%4u>=2u),r);
    } else if i<3224u {
        // The anchor, then its three vertices in draw order.
        let a = (i-2200u)/4u;
        let k = (i-2200u)%4u;
        let face = (a/2u)%6u;
        let cell = vec2u((53u*a+5u)%r,(79u*a+37u)%r);
        if k==0u {
            let st = select(vec2f(.875,.375),vec2f(.375,.875),a%2u==1u);
            let v = bedrock_anchor(face,(vec2f(cell)+st)/f32(r),r,RADII,17u,2.);
            OutRows[i] = Pair(vec4f(v.p,0.),vec4f(v.n,1.));
            return;
        }
        index = corner(face,cell,r)+3u*(a%2u)+k-1u;
    } else if i<4376u {
        // Above res 54 geometry is fixed. Probe two centred differences
        // on that continuous surface without allocating a finer mesh.
        let a = (i-3224u)/9u;
        var offsets = array<vec2i,9>(vec2i(0),vec2i(1,0),vec2i(-1,0),vec2i(0,1),vec2i(0,-1),
                        vec2i(2,0),vec2i(-2,0),vec2i(0,2),vec2i(0,-2));
        let ij = vec2u((1597u*a+67u)%4091u,(881u*a+42u)%4091u)+2u;
        r = 4096u;
        index = corner(a%6u,vec2u(vec2i(ij)+offsets[(i-3224u)%9u]),r);
    } else {
        form = min(2.,f32(i-4376u));
        index = corner(1u,vec2u(40u,select(40u,45u,i==4379u)),r);
    }
    let v = bedrock_vertex(index,r,RADII,17u,form);
    let j = bedrock_joint(v.p,RADII,17u);
    if i<256u {
        let joint = vec4f(j.x,1.,f32(i%2u),j.w);
        let m = karst(v.p,v.n,17u,joint,0.,.31,1.);
        let other = dot(m.albedo,vec3f(1.))+m.coat+m.rough+m.moss;
        OutRows[i] = Pair(mip_probe(i),vec4f(m.height,m.cavity,other,length(m.normal)));
    } else {
        OutRows[i] = Pair(vec4f(v.p,j.x),vec4f(v.n,j.y*(1.-j.z)));
    }
}

@vertex fn screen(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
    return vec4f(vec2f(f32((i<<1u)&2u),f32(i&2u))*2.-1.,0.,1.);
}
@fragment fn chart(@builtin(position) p:vec4f)->@location(0) vec4f {
    return vec4f(Values[(u32(p.x)%16u)+16u*(u32(p.y)%16u)].a.rgb,1.);
}
