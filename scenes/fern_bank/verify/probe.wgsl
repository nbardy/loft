//@import "../../../stdlib/domains/bedded_rock.wgsl"
//@import "../../../stdlib/noise/bcc_field.wgsl"
//@import "../../../stdlib/materials/karst.wgsl"
//@import "../../../stdlib/lighting/ravine_canopy.wgsl"
//@import "../../../stdlib/lighting/directional_irradiance.wgsl"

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
    return ravine_merge_octant_12path(c[0],c[1],c[2],c[3],c[4],c[5],c[6],c[7]);
}

// One harmonic order in each colour, with offsets to keep radiance positive.
fn light_probe(i:u32)->Pair {
    var sh:DiffuseSH;
    for (var k=0u; k<48u; k++) {
        let w = sector_direction(k/2u,f32(k%2u));
        let l = dot(w,vec3f(.36,-.22,.25));
        let q = dot(w*w,vec3f(.31,-.28,-.03)) + dot(w*w.yzx,vec3f(.18,-.36,.22));
        project_irradiance(&sh,w,vec3f(.75,.65+l,1.+q)/48.);
    }
    let n = sector_direction(i/2u,f32(i%2u));
    return Pair(vec4f(n,length(n)),vec4f(diffuse_irradiance(sh,n),length(sh.mean-vec3f(.75,.65,1.))));
}

fn crust_probe(i:u32, point:vec3f)->Pair {
    let p = round(point*4096.)/16384.;
    let fp = .008*f32((i/4u)%8u);
    var fd:vec3f;
    for (var k=0u; k<3u; k++) {
        var d = vec3f(0.);
        d[k] = 1./16384.;
        fd[k] = (karst_crust(p+d,17u,fp).w-karst_crust(p-d,17u,fp).w)*8192.;
    }
    return Pair(karst_crust(p,17u,fp),vec4f(fd,fp));
}

fn film_probe(i:u32, v:BedrockVertex, j:vec4f)->Pair {
    let m = karst(v.p,v.n,17u,j,.00062*f32((i/4u)%8u),.005*f32(i-176u)-.05,2.);
    let rock = m.normal/dot(v.n,m.normal)-v.n;
    let film = m.film_normal/dot(v.n,m.film_normal)-v.n;
    let streak = film-(.086+.051*(1.-m.coat))*rock;
    return Pair(vec4f(m.film_normal,m.film_rough),vec4f(length(streak),length(film),m.coat,dot(v.n,m.film_normal)));
}

@compute @workgroup_size(64)
fn measure(@builtin(global_invocation_id) gid:vec3u) {
    let id = gid.x;
    if id>=arrayLength(&OutRows) { return; }
    if id>=8760u {
        let j=id-8760u;
        // Sample both signs on a dyadic grid, crossing cell boundaries.
        let p=round(km_random(vec4u(j*31u)+vec4u(1,2,3,4)).xyz*4096.)/1024.;
        let s=17u+j*717u;
        let value=bcc_noise(p,s);
        var slope:vec3f;
        for(var axis=0u;axis<3u;axis++){
            var step_d=vec3f(0);
            step_d[axis]=1./1024.;
            slope[axis]=512.*(bcc_noise(p+step_d,s).x-bcc_noise(p-step_d,s).x);
        }
        OutRows[id]=Pair(value,vec4f(slope,0.));
        return;
    }
    let broken = id>=4380u;
    let i = id%4380u;
    if broken && i<48u { OutRows[id] = light_probe(i); return; }
    var r = 80u;
    var form = select(2.,3.,broken);
    var index:u32;
    if i<256u {
        // Two fill states at each of 128 equator nodes on four sides.
        index = corner(1u+i/64u,vec2u(1u+5u*((i%64u)/2u)/2u,40u),r);
        if broken { index = corner(1u+i%4u,vec2u(1u+47u*i%79u,1u+31u*i%79u),r); }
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
            let v = bedrock_anchor(face,(vec2f(cell)+st)/f32(r),r,RADII,17u,form);
            OutRows[id] = Pair(vec4f(v.p,0.),vec4f(v.n,1.));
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
    } else if broken {
        index = corner(1u,vec2u(40u,39u+i-4376u),r);
    } else {
        form = min(2.,f32(i-4376u));
        index = corner(1u,vec2u(40u,select(40u,45u,i==4379u)),r);
    }
    let v = bedrock_vertex(index,r,RADII,17u,form);
    let j = bedrock_joint(v.p,RADII,17u);
    if broken && i<176u {
        OutRows[id] = crust_probe(i,v.p);
    } else if broken && i<256u {
        OutRows[id] = film_probe(i,v,j);
    } else if i<256u {
        let joint = vec4f(j.x,1.,f32(i%2u),j.w);
        let m = karst(v.p,v.n,17u,joint,0.,.31,1.);
        let other = dot(m.albedo,vec3f(1.))+m.coat+m.rough+m.moss;
        OutRows[id] = Pair(mip_probe(i),vec4f(m.height,m.cavity,other,length(m.normal)));
    } else {
        OutRows[id] = Pair(vec4f(v.p,j.x),vec4f(v.n,j.y*(1.-j.z)));
    }
}

@vertex fn screen(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
    return vec4f(vec2f(f32((i<<1u)&2u),f32(i&2u))*2.-1.,0.,1.);
}
@fragment fn chart(@builtin(position) p:vec4f)->@location(0) vec4f {
    return vec4f(Values[(u32(p.x)%16u)+16u*(u32(p.y)%16u)].a.rgb,1.);
}
