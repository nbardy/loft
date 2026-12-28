//@import "../../../stdlib/domains/bedded_rock.wgsl"
//@import "../../../stdlib/domains/rock_bridge.wgsl"
//@import "../../../stdlib/noise/bcc_field.wgsl"
//@import "../../../stdlib/materials/karst.wgsl"
//@import "../../../stdlib/lighting/ravine_canopy.wgsl"
//@import "../../../stdlib/lighting/directional_irradiance.wgsl"
//@import "../../../stdlib/lighting/ripple_focus.wgsl"
//@import "../../../stdlib/domains/plunge.wgsl"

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

// Extremal projected edge crossing, including an edge lying on the scan line.
fn crossing(a:vec2f, b:vec2f, y:f32, sense:f32)->f32 {
    if y<min(a.y,b.y) || y>max(a.y,b.y) { return -10.; }
    if a.y==b.y { return max(sense*a.x,sense*b.x); }
    return sense*mix(a.x,b.x,(y-a.y)/(b.y-a.y));
}

// Each row covers half a ring. Match both endpoints of every opposite
// half-edge against the submitted draw, including the pole fans and wrap.
fn bridge_strip(tile:u32, seed:u32)->Pair {
    let i = tile%96u;
    let sense = select(-1.,1.,i<48u);
    var faults = vec4f(0.,0.,0.,10.);
    var hits = vec4f(-10.);
    for (var t=0u; t<32u; t++) {
        let j = 32u*(tile/96u)+t;
        let base = 6u*(i+96u*j);
        let up = 6u*(i+96u*((j+1u)%64u));
        let paired = 6u*(i+96u*(j^1u));
        // The exposed end of a cap strip returns along the adjacent sector.
        var ids = array<u32,12>(base,base+1u,base+2u,base+3u,base+4u,base+5u,up,up+1u,
            select(base+9u,paired+2u,i==95u),select(base+11u,paired+1u,i==95u),paired+5u,paired+3u);
        var v:array<BedrockVertex,12>;
        for (var k=0u; k<select(10u,12u,i==0u); k++) {
            let a = rock_bridge_vertex(ids[k],seed);
            v[k] = a;
            let bits = max(bitcast<vec3u>(abs(a.p)),bitcast<vec3u>(abs(a.n)));
            faults.x += f32(any(bits>=vec3u(0x7f800000u)));
            faults.y = max(faults.y,abs(length(a.n)-1.));
        }
        var links = array<vec2u,8>(vec2u(0,3),vec2u(2,4),vec2u(5,6),vec2u(4,7),
                                    vec2u(1,8),vec2u(2,9),vec2u(3,10),vec2u(5,11));
        for (var k=0u; k<select(6u,8u,i==0u); k++) {
            let a = v[links[k].x];
            let b = v[links[k].y];
            faults.z = max(faults.z,max(distance(a.p,b.p),distance(a.n,b.n)));
        }
        for (var k=0u; k<6u; k++) {
            let a = v[k].p;
            let b = v[(k/3u)*3u+(k+1u)%3u].p;
            if k%3u==0u {
                let n = cross(b-a,v[k+2u].p-a);
                faults.w = min(faults.w,.5*select(length(n),-n.y,i==0u || i==95u));
            }
            hits = max(hits,vec4f(crossing(a.xy,b.xy,0.,sense),crossing(a.xy,b.xy,.6,sense),
                                  crossing(a.xy,b.xy,.9,sense),crossing(a.yx,b.yx,.18,-1.)));
        }
    }
    return Pair(faults,hits);
}

fn bridge_root(row:u32, seed:u32)->Pair {
    let a = row/8u;
    let tri = (row/4u)%2u;
    let k = row%4u;
    let u = select((a*53u+1u)%96u,95u*((a/2u)%2u),a<8u);
    let ij = vec2u(u,(47u*a+63u)%64u);
    var v:BedrockVertex;
    if k==0u {
        let f = select(vec2f(.875,.375),vec2f(.375,.875),tri==1u);
        v = rock_bridge_anchor((vec2f(ij)+f)/vec2f(96,64),seed);
    } else {
        v = rock_bridge_vertex(6u*(ij.x+96u*ij.y)+3u*tri+k-1u,seed);
    }
    return Pair(vec4f(v.p,0.),vec4f(v.n,1.));
}

// Use the same signed dyadic coordinates, times and footprints for the
// two currents and the depth-zero refraction check.
fn wave_site(i:u32)->vec4f {
    let v = km_random(vec4u(53u*i)+vec4u(107u,83u,31u,773u));
    let pixels = array<f32,4>(0.,.003,.009,.019);
    return vec4f(round(4096.*v.xy)/8192.,.31*(v.z+1.),pixels[i%4u]);
}

fn wave_probe(i:u32)->Pair {
    let site = wave_site(i%256u);
    let curved = i>=256u;
    let w = ripple_surface(site.xy,site.w,site.z,curved);
    var diff:vec2f;
    for (var k=0u; k<2u; k++) {
        var d = vec2f(0.);
        d[k] = 1./2048.;
        let a = ripple_surface(site.xy+d,site.w,site.z,curved).x
              - ripple_surface(site.xy-d,site.w,site.z,curved).x;
        let b = ripple_surface(site.xy+2.*d,site.w,site.z,curved).x
              - ripple_surface(site.xy-2.*d,site.w,site.z,curved).x;
        diff[k] = (8.*a-b)*(2048./12.);
    }
    return Pair(vec4f(w,site.w),vec4f(diff,site.xy));
}

fn focus_probe(i:u32)->Pair {
    var site = wave_site(i);
    var depth = 0.;
    if i>=256u {
        let j = i-256u;
        let v = km_random(vec4u((j%4096u)*71u)+vec4u(11u,113u,641u,83u));
        let depths = array<f32,3>(.08,.35,1.10);
        depth = depths[(j/4096u)%3u];
        site = vec4f(4.*v.xy,4.*(v.z+1.),select(.003,.019,j>=12288u));
    }
    let p = vec3f(site.x,.25-depth,site.y);
    let ray = ripple_focus(p,vec3f(-.64,.60,.48),depth,site.w,site.z);
    return Pair(vec4f(ray.light,ray.path),vec4f(ray.entry-p,ray.gain));
}

// Keep these constructors local. Metal cannot lower the global
// composite initializer emitted for a constant struct in this path.
fn gorge()->Plunge {return Plunge(vec3f(-.91,2.56,-11.50),.436,.732,0.);}
fn fall_fraction(i:u32)->f32 {
    return array<f32,8>(0.,.0625,.25,.4375,.625,.8125,.96875,1.)[i];
}

fn fall_axis(i:u32)->Pair {
    let f = pl_flight(gorge());
    let s = sqrt(f.scale);
    let drop = f.drop*fall_fraction(i);
    let age = 2.*drop/(.43+sqrt(.43*.43+19.62*drop));
    let p = gorge().lip+f.scale*vec3f(0.,-drop,f.speed*age);
    return Pair(s*vec4f(f.duration,f.speed,f.impact,age),vec4f(p,f.scale));
}

// Integrate from +Z along -Z over the full volume. Keep the first moment
// of curtain extinction separate from the wider splash and drifting mist.
fn fall_ray(i:u32)->Pair {
    let a = gorge();
    let s = pl_flight(a).scale;
    let x = a.lip.x+a.width*((f32(i%128u)+.5)/128.-.5);
    let y = mix(a.lip.y,a.level,fall_fraction(1u+(i/512u)%6u));
    let time = .183*f32((i/128u)%4u);
    let fp = select(.003,.019,i>=3072u);
    let dz = (a.reach+1.26*s)/128.;
    var tau = vec3f(0.);
    var moment = 0.;
    var low = 1e9;
    var split = vec2f(0.);
    var peak = 0.;
    for (var j=0u; j<128u; j++) {
        let z = a.reach+1.02*s-(f32(j)+.5)*dz;
        let c = plunge_density(a,vec3f(x,y,a.lip.z+z),time,fp);
        let total = c.x+c.y+c.z;
        tau += c;
        moment += c.x*z;
        low = min(low,min(c.x,min(c.y,c.z)));
        split[j%2u] += total;
        peak = max(peak,total);
    }
    return Pair(dz*vec4f(tau,moment),vec4f(low,2.*dz*split,peak));
}

@compute @workgroup_size(64)
fn measure(@builtin(global_invocation_id) gid:vec3u) {
    let id = gid.x;
    if id>=arrayLength(&OutRows) { return; }
    if id>=67776u { OutRows[id] = fall_ray(id-67776u); return; }
    if id>=67768u { OutRows[id] = fall_axis(id-67768u); return; }
    if id>=42936u { OutRows[id] = focus_probe(id-42936u); return; }
    if id>=42424u { OutRows[id] = wave_probe(id-42424u); return; }
    if id>=41528u {
        let tile = (id-41528u)%448u;
        let seed = select(17u,17u+184u*641u,id>=41976u);
        if tile<192u { OutRows[id] = bridge_strip(tile,seed); }
        else { OutRows[id] = bridge_root(tile-192u,seed); }
        return;
    }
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
