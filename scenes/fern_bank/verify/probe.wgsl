//@import "../packed.wgsl"
//@import "../../../stdlib/domains/bedded_rock.wgsl"
//@import "../../../stdlib/domains/rock_bridge.wgsl"
//@import "../../../stdlib/noise/bcc_field.wgsl"
//@import "../../../stdlib/materials/karst.wgsl"
//@import "../../../stdlib/materials/stream_sand.wgsl"
//@import "../../../stdlib/botany/understory.wgsl"
//@import "../../../stdlib/botany/stream_orchid.wgsl"
//@import "../../../stdlib/botany/ribbon_grass.wgsl"
//@import "../../../stdlib/botany/river_bamboo.wgsl"
//@import "../../../stdlib/fauna/river_dace.wgsl"
//@import "../../../stdlib/lighting/sphere_occlusion.wgsl"
//@import "../../../stdlib/lighting/water_column.wgsl"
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
    let m = karst(v.p,v.n,17u,j,.00062*f32((i/4u)%8u),.005*f32(i-176u)-.05,2.,0.);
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

fn optics_probe(i:u32)->Pair {
    let q = wave_site(4u*i);
    let c = f32(i)/63.;
    let point = ripple_footprint(q.xy,mat2x2f(0.,0.,0.,0.),q.z);
    let broad = ripple_footprint(q.xy,mat2x2f(1.,0.,0.,1.),q.z);
    return Pair(vec4f(point,dielectric_fresnel(c,1./1.333)),vec4f(broad,dielectric_fresnel(c,1.333)));
}

// Two consecutive rows retain every channel from one sediment evaluation.
fn sand_probe(id:u32, i:u32) {
    let q = km_random(vec4u((i%64u)*37u)+vec4u(61u,239u,191u,631u));
    let line = array<f32,3>(.4,.025,-.31)[(i/64u)%3u];
    let s = stream_sand(vec3f(q.x*3.,0.,q.y*3.),us_up,line,select(.0002,.08,i>=192u),17u);
    OutRows[id] = Pair(vec4f(s.albedo,s.rough),vec4f(s.wet,s.coat,s.cavity,s.film_rough));
    OutRows[id+1u] = Pair(vec4f(s.normal,0.),vec4f(s.film_normal,0.));
}

// Split the pixel into four equal squares, leaving the crystal fixed.
fn crystal_probe(i:u32)->Pair {
    let seed = 17u+31u*(i/5u);
    let q = km_random(seed+vec4u(11,23,113,149));
    let tile = i%5u;
    let scale = select(2.,1.,tile==4u);
    let origin = vec2f(f32(tile&1u),f32((tile>>1u)&1u));
    let a = ss_crystal(scale*(.5+.61*q.xy)-origin,scale*(.37+.25*q.z),
                       us_up,seed,3.*q.w,.5+.5*q.yzw);
    return Pair(a.ink,a.moments);
}

fn orchid(i:u32, t:f32)->UnderstoryVertex {
    return stream_orchid_vertex(i,17u,vec3f(0.,0.,-1.16),vec3f(.36,.8,.48),.32,t);
}

// Check all 12 triangles in each block, including the six-sector pole fans.
fn orchid_mesh(block:u32, t:f32)->Pair {
    var stats = vec4f(0.,0.,1.,0.);
    var counts = vec4f(0.);
    var a:vec3f;
    var b:vec3f;
    for (var j=0u; j<36u; j++) {
        let v = orchid(36u*block+j,t);
        let bits = max(bitcast<vec3u>(abs(v.p)),bitcast<vec3u>(abs(v.n)));
        let kind = v.kind;
        let fields = vec4f(v.uv,v.tone,v.age);
        let ok = all(fields>=vec4f(0.)) && all(fields<=vec4f(1.))
                 && (kind==1. || (kind>=12. && kind<=16. && floor(kind)==kind));
        stats.x += f32(!ok || any(bits>=vec3u(0x7f800000u)));
        stats.y = max(stats.y,abs(length(v.n)-1.));
        if j%3u==0u { a=v.p; }
        else if j%3u==1u { b=v.p; }
        else { stats.z=min(stats.z,.5*length(cross(b-a,v.p-a))); }
        stats.w += f32(kind==15.);
        counts += vec4f(vec4f(kind)==vec4f(1.,12.,13.,14.));
    }
    return Pair(stats,counts);
}

// Recover attachments from drawn positions. The first 17 rows measure
// the scape, then four flower stalks, two bud stalks and five leaf bases.
fn orchid_joint(i:u32, t:f32)->Pair {
    var base = 1224u+30u*min(15u,i);
    var cols = 5u;
    var end = i==16u;
    if i>=59u {
        cols = 0u;
        base = 144u+216u*(i-59u)+12u;
    } else if i>=53u {
        let k = (i-53u)%3u;
        cols = select(3u,0u,k==2u);
        end = k==1u;
        base = 6408u+252u*((i-53u)/3u)+array<u32,3>(0u,54u,72u)[k];
    } else if i>=17u {
        let k = (i-17u)%9u;
        cols = select(4u,0u,k>=2u);
        end = k==1u;
        let offsets = array<u32,9>(0u,72u,108u,252u,396u,540u,684u,1032u,834u);
        base = 1704u+1176u*((i-17u)/9u)+offsets[k];
    }
    var sum = vec3f(0.);
    var first:UnderstoryVertex;
    for (var j=0u; j<=cols; j++) {
        let wrap = j==cols;
        let corner_id = select(select(0u,1u,wrap),select(5u,2u,wrap),end);
        let index = base+select(0u,6u*min(j,max(cols,1u)-1u)+corner_id,cols>0u);
        let v = orchid(index,t);
        if cols==0u { return Pair(vec4f(v.p,v.kind),vec4f(v.n,v.age)); }
        if j==0u { first=v; }
        if wrap {
            let centre = sum/f32(cols);
            return Pair(vec4f(centre,v.kind),vec4f(distance(first.p,v.p),distance(first.n,v.n),
                        distance(centre,v.p),v.uv.x-first.uv.x));
        }
        sum += v.p;
    }
    return Pair(vec4f(0.),vec4f(0.));
}

fn orchid_pigment(i:u32)->Pair {
    let uv = vec2f((f32(i%16u)+.5)/16.,.5);
    let m = stream_orchid_leaf(uv,12u+(i/16u)%5u,.60,.44,vec2f(select(.001,1.,i>=80u)),i%2u==1u);
    return Pair(vec4f(m.albedo,m.rough),vec4f(m.transmission,m.vein));
}

// Pair equal elevations on either side of the receiver's horizon.
fn sphere_probe(i:u32)->Pair {
    let s = array<f32,8>(0.,.03125,.25,.50,.75,.9375,.999755859375,1.)[i/8u];
    let a = s*array<f32,8>(0.,.0625,.375,.5,.75,.9375,.9990234375,1.)[i%8u];
    let b = mix(s,1.,array<f32,8>(0.,.0009765625,.0625,.125,.25,.5,.75,1.)[i%8u]);
    return Pair(vec4f(a,s,sphere_occlusion(a,s),sphere_occlusion(-a,s)),
                vec4f(b,s,sphere_occlusion(b,s),sphere_occlusion(-b,s)));
}

fn reed_vertex(i:u32, t:f32)->UnderstoryVertex {
    if i>=2u*ribbon_grass_vertices {
        return river_bamboo_vertex(i-2u*ribbon_grass_vertices,17u,vec3f(-2.,0.,.2),vec2f(.8,-1.7),5.,t);
    }
    let broad = i>=ribbon_grass_vertices;
    let v = ribbon_grass_vertex(i%ribbon_grass_vertices,17u,vec3f(0.,-.9,0.),
                                vec3f(.36,.8,.48),.72,t,broad);
    return UnderstoryVertex(v.p,v.n,v.uv,select(17.,18.,broad),v.age,v.tone);
}

// Retain the two ends of the first longitudinal edge, in draw order.
// The scorer can reconstruct ring centres, sockets and midribs directly
// without relying on the path or frame helpers that build the meshes.
fn reed_cell(id:u32, cell:u32) {
    var p:array<vec3f,12>;
    var kind = 0.;
    var faults = 0.;
    var error = 0.;
    for (var k=0u; k<6u; k++) {
        let a = reed_vertex(6u*cell+k,0.);
        let b = reed_vertex(6u*cell+k,2.7);
        p[k] = a.p;
        p[k+6u] = b.p;
        if k==0u { kind=a.kind; }
        let fields = vec4f(a.uv,a.age,a.tone);
        let unchanged = all(fields==vec4f(b.uv,b.age,b.tone)) && a.kind==kind && b.kind==kind;
        let positions = max(bitcast<vec3u>(abs(a.p)),bitcast<vec3u>(abs(b.p)));
        let normals = max(bitcast<vec3u>(abs(a.n)),bitcast<vec3u>(abs(b.n)));
        let valid = all(fields>=vec4f(0.)) && all(fields<=vec4f(1.))
                    && all(max(positions,normals)<vec3u(0x7f800000u));
        faults += f32(!unchanged || !valid);
        error = max(error,max(abs(length(a.n)-1.),abs(length(b.n)-1.)));
    }
    var area = 1.;
    for (var k=0u; k<12u; k+=3u) {
        area = min(area,.5*length(cross(p[k+1u]-p[k],p[k+2u]-p[k])));
    }
    OutRows[id] = Pair(vec4f(p[0],kind),vec4f(p[5],area));
    OutRows[id+1u] = Pair(vec4f(p[6],faults),vec4f(p[11],error));
}

fn reed_pigment(i:u32)->Pair {
    let u = array<f32,8>(0.,.125,.32,.487,.5,.56,.875,1.)[i%8u];
    let uv = vec2f(u,.5);
    let du = vec2f(select(.001,1.,i%16u>=8u));
    let back = i%32u>=16u;
    if i<64u || i>=160u {
        let broad = select(i>=32u,back,i>=160u);
        let m = ribbon_grass_leaf(uv,.37,.61,du,back && i<160u,broad);
        if i>=160u {
            let b = ribbon_grass_leaf(uv,.37,.61,du,true,broad);
            return Pair(vec4f(m.slope,b.slope),vec4f(b.transmission-m.transmission,b.rough-m.rough));
        }
        return Pair(vec4f(m.albedo,m.rough),vec4f(m.transmission,m.vein));
    }
    let m = river_bamboo_leaf(uv,17u+i/32u,.37,.61,du,back);
    return Pair(vec4f(m.albedo,m.rough),vec4f(m.transmission,m.vein));
}

// One metadata row per ray, then the whole segment and its two pieces.
fn column_probe(i:u32)->Pair {
    let k = i/4u;
    let j = i%4u;
    let g = 1./16777216.;
    // Signed depth, vertical direction, end distance, shadow boundary.
    let ray = array<vec4f,16>(
        vec4f(0.,-.625,2.,.625), vec4f(.375,0.,1.5,.75),
        vec4f(.625,.75,2.,1.25), vec4f(-.125,-.25,2.,.25),
        vec4f(-.125,0.,4.,2.), vec4f(.5*g,g,2.,.25),
        vec4f(-.5*g,-g,2.,.75), vec4f(0.,0.,2.,.5),
        vec4f(1.,.5,2.,1.), vec4f(1.,.5-2.*g,2.,1.),
        vec4f(1.,.5+2.*g,2.,1.), vec4f(3.5,1.,4.5,3.),
        vec4f(.5,.25,4.,.625), vec4f(.5,-.75,5.,1.25),
        vec4f(.625,.75,.75,.75-32.*g), vec4f(.25,-1.,12.,8.)
    )[k];
    var sigma = vec3f(1.43,.814,1.61);
    var down = vec3f(.674,.352,.71);
    if k>=8u && k<=10u { sigma=vec3f(.375,.625,1.125); down=2.*sigma; }
    if k==11u { down=vec3f(2.5,6.5,32.); }
    if k==12u { down=vec3f(0.); }
    if k==13u { sigma=vec3f(0.,.00001,.48); }
    if j==0u { return Pair(vec4f(sigma,ray.x),vec4f(down,ray.y)); }
    let a = select(0.,ray.w,j==3u);
    let b = select(ray.z,ray.w,j==2u);
    let light = water_column(ray.x,ray.y,a,b,sigma,down);
    return Pair(vec4f(light.transmission,a),vec4f(light.scatter,b));
}

// Keep the actual draw order. A fixed oblique viewer measures how the
// scales change colour during a stroke while fin and eye pigments stay put.
fn dace_pose(i:u32)->Pair {
    let phase = 1.570796327*f32(i/DACE_VERTICES);
    let v = river_dace_vertex(i%DACE_VERTICES,17u,.14,phase);
    let ndv = abs(dot(v.n,vec3f(.8,0,.6)));
    let m = river_dace_surface(v.uv,u32(v.kind),v.age,v.tone,vec2f(.001),ndv);
    return Pair(vec4f(v.p,v.kind),vec4f(v.n,m.albedo.b));
}

fn dace_skin(i:u32)->Pair {
    let u = f32(i%8u)*.125;
    let uv = select(vec2f(.36,u),vec2f(u,.5),i>=32u);
    let kind = 22u+max(1u,i/16u);
    let du = vec2f(select(.001,1.,i%16u>=8u));
    let m = river_dace_surface(uv,kind,.42,.37,du,select(1.,0.,i/16u==1u));
    return Pair(vec4f(m.albedo,m.rough),vec4f(m.transmission,0.));
}

// Independent forward scan of the same filtered surface. Sample fixed
// 61 µm intervals, interpolate sign changes and retain the first positive
// excursion. A small residual alone cannot distinguish a later branch.
fn crossing_probe(i:u32)->Pair {
    let u = .5+.5*km_random(vec4u(37u*(i/2u))+vec4u(11,97,83,313));
    let incline = array<f32,8>(.027,.031,.038,.045,.052,.067,.11,.19)[(i/2u)%8u];
    var dy = select(-incline,incline,i%2u==0u);
    var az = 6.28318531*u.x;
    let plane = select(.25+15.37*u.y,(.0061+.023*u.y)/incline,i<640u);
    var e = vec3f(3.*u.z-1.5,-dy*plane,4.*u.w-3.);
    var time = 7.*us_random(i/2u+521u);
    var waves = select(1.,.4,i>=896u);
    var pixel_angle = 1./(520.+2600.*us_random(i/2u+813u));
    if i<64u {
        // Centre pixel at 961×541 with a 36 mm lens, pitch -3 degrees.
        // Sweep backwards from the original grazing ray across a fold.
        e = vec3f(.3,-.02,.1);
        dy = .05233595624;
        az = 0.;
        pixel_angle = 1./961.;
        time = .09-f32(i)/32000.;
    } else if i<128u { waves=0.; }
    let along = vec2f(sin(az),-cos(az));
    let d = vec3f(along.x,0.,along.y)*sqrt(1.-dy*dy)+vec3f(0.,dy,0.);
    let fp = mat2x2f(vec2f(-along.y,along.x),-along/dy)*pixel_angle;
    let hit = ripple_crossing(e,d,fp,time,waves);
    let p = e+d*hit;
    let residual = p.y-waves*ripple_footprint(p.xz,fp*hit,time).x;
    let lo = (abs(e.y)-.00525)/abs(dy);
    let n = u32(ceil(.0105*16384./abs(dy)));
    var previous = 0.;
    var first = 0.;
    var leave = 0.;
    var peak = 0.;
    var count = 0u;
    for (var j=0u; j<=n; j++) {
        let t = lo+f32(j)/16384.;
        let q = e+d*t;
        let gap = sign(dy)*(q.y-waves*ripple_footprint(q.xz,fp*t,time).x);
        if previous<0. && gap>=0. {
            count++;
            if count==1u { first=t-(gap/(gap-previous))/16384.; }
        }
        if count==1u && leave==0. {
            peak = max(peak,gap);
            if gap<0. { leave=t-(gap/(gap-previous))/16384.; }
        }
        previous=gap;
    }
    return Pair(vec4f(hit,first,residual,dy),vec4f(waves,f32(count),leave,peak));
}

@compute @workgroup_size(64)
fn measure(@builtin(global_invocation_id) gid:vec3u) {
    let id = gid.x;
    if id>=arrayLength(&OutRows) { return; }
    if id>=105664u { OutRows[id] = crossing_probe(id-105664u); return; }
    if id>=97472u {
        let i=id-97472u;
        let v=i%2048u;
        let high=i/2048u;
        let tag=(high<<20u)|((v*13241u+41u)&1048575u);
        let xy=vec2f(f32(i%4096u),f32(4095u-i%4096u))/4095.*2.-1.;
        let uv=vec2f(f32((17u+29u*v)%2048u),f32(v))/2047.;
        let p=vec3f(f32(v)*.015-15.1,f32(v%291u)*.0521-6.7,7.63-f32(v)*.0093);
        let input=BankVertex(vec4f(p,f32(tag)),vec4f(xy,uv));
        let vertex=unpack_bank(pack_bank(input));
        let err=vec3f(vertex.x,vertex.y,vertex.z)-p;
        OutRows[id]=Pair(vec4f(err,f32(vertex.tag)-f32(tag)),
            vec4f(unpack2x16snorm(vertex.normal)-xy,unpack2x16unorm(vertex.chart)-uv));
        return;
    }
    if id>=97408u { OutRows[id] = dace_skin(id-97408u); return; }
    if id>=83584u { OutRows[id] = dace_pose(id-83584u); return; }
    if id>=83520u { OutRows[id] = column_probe(id-83520u); return; }
    if id>=75840u {
        if id%2u==0u { reed_cell(id,(id-75840u)/2u); }
        return;
    }
    if id>=75648u { OutRows[id] = reed_pigment(id-75648u); return; }
    if id>=75584u { OutRows[id] = sphere_probe(id-75584u); return; }
    if id>=75424u { OutRows[id] = orchid_pigment(id-75424u); return; }
    if id>=74912u {
        let j = (id-74912u)%256u;
        let t = select(0.,2.,id>=75168u);
        if j<192u { OutRows[id] = orchid_mesh(j,t); }
        else { OutRows[id] = orchid_joint(j-192u,t); }
        return;
    }
    if id>=74752u { OutRows[id] = crystal_probe(id-74752u); return; }
    if id>=73984u {
        if id%2u==0u { sand_probe(id,(id-73984u)/2u); }
        return;
    }
    if id>=73920u { OutRows[id] = optics_probe(id-73920u); return; }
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
        let m = karst(v.p,v.n,17u,joint,0.,.31,1.,0.);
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
