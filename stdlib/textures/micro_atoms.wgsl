// All distances in millimetres, except the dimensionless packet chart.
// Orient/stretch the chart before sampling. The second lane is rejected power.
fn mc_packet(q: vec2f, scale: f32) -> vec2f {
    return mc_packet_at_pitch(q,mc_pitch(q)*scale);
}
fn mc_packet_at_pitch(q: vec2f, pitch: f32) -> vec2f {
    let keep = bandlimit_weight(1.55,pitch);
    let k = vec2i(floor(q));
    var sum = 0.;
    for (var j=-1;j<=1;j++) {
        for (var i=-1;i<=1;i++) {
            let o = vec2i(i,j);
            let id = vec3i(k+o,0);
            let d = fract(q)-vec2f(o)-vec2f(lattice(id+5),lattice(id+9));
            let window = (1.-smoothstep(.75,1.,length(d)))*exp(-4.1*dot(d,d));
            sum += window*cos(6.2831853*(1.40*d.y+lattice(id+13)));
        }
    }
    return vec2f(keep*sum,1.-keep*keep);
}

struct McCrystal {
    cell_id_hash: f32, edge_dist_mm: f32, grain_cleavage_normal: vec3f,
    grain_phase: f32, offset_mm: vec2f
}
alias loft_type_McCrystal = McCrystal;

fn mc_site(cell: vec2i, jitter: f32) -> vec2f {
    return vec2f(cell)+.5+jitter*(vec2f(lattice(vec3i(cell,7)),lattice(vec3i(cell,83)))-.5);
}
fn mc_polycrystal(p_mm: vec2f, scale_mm: f32, jitter: f32) -> McCrystal {
    let q = p_mm/scale_mm;
    let cell = vec2i(floor(q));
    // Each square contains one generator. The covering radius is sqrt(2),
    // so neighbours are at most 2*sqrt(2) apart. A 7x7 ring about the winner
    // includes every bisector that can bound this cell, even at full jitter.
    let j = saturate(jitter);
    var key = cell;
    var r2 = 4.;
    var near = vec2f(0);
    for (var y=-2;y<=2;y++) { for (var x=-2;x<=2;x++) {
        let k = cell+vec2i(x,y);
        let d = mc_site(k,j)-q;
        if dot(d,d)<r2 { key=k; near=d; r2=dot(d,d); }
    }}
    var edge = 2.;
    for (var y=-3;y<=3;y++) { for (var x=-3;x<=3;x++) {
        if x!=0 || y!=0 {
            let d = mc_site(key+vec2i(x,y),j)-q;
            edge=min(edge,dot(.5*(d+near),normalize(d-near)));
        }
    }}
    let tilt = vec2f(lattice(vec3i(key,21)),lattice(vec3i(key,39)))-.5;
    return McCrystal(lattice(vec3i(key,97)),max(0.,edge)*scale_mm,
        normalize(vec3f(1.22*tilt,1)),lattice(vec3i(key,69)),-near*scale_mm);
}

struct McPeen { height_mm: f32, cavity: f32, rim: f32, curvature: f32 }
alias loft_type_McPeen = McPeen;
fn mc_hammer_peen(p_mm: vec2f, cell_mm: f32, depth_mm: f32) -> McPeen {
    let q=p_mm/cell_mm;
    let cell=vec2i(floor(q));
    var h=0.; var bead=0.; var curvature=0.;
    for(var y=-2;y<=2;y++) { for(var x=-2;x<=2;x++) {
        let k=cell+vec2i(x,y);
        let seed=lattice(vec3i(k,47));
        let center=mc_site(k,.94);
        if any(abs(q-center)>vec2f(1.16)) { continue; }
        let a=6.2831853*lattice(vec3i(k,13));
        let axis=vec2f(cos(a),sin(a));
        let delta=q-center;
        let d=vec2f(dot(delta,axis),dot(delta,vec2f(-axis.y,axis.x))*(1.02+.45*seed));
        let radius=.73+.41*lattice(vec3i(k,17));
        let u=length(d)/radius;
        // Rationalized spherical-cap sag. An oblique blow stretches the
        // circular chart. Beyond a hemisphere, scale its depth vertically.
        let r=radius*cell_mm;
        let penetration=depth_mm*(.49+.51*seed);
        let center_z=max(0.,(r*r-penetration*penetration)/(2.*penetration));
        let sphere_r=length(vec2f(r,center_z));
        let t=max(0.,1.-u*u);
        let sag=-penetration*t*(sphere_r+center_z)/max(1e-8,sqrt(center_z*center_z+r*r*t)+center_z)
                *(1.-smoothstep(.82,1.,u));
        if sag<0. {
            // Successive overlapping peens flatten their common ridge over a
            // finite contact width. Symmetric smooth minimum leaves no seam.
            let width=min(.12*depth_mm,-sag);
            let blend=saturate(.5+.5*(h-sag)/width);
            h=mix(h,sag,blend)-width*blend*(1.-blend);
            curvature=mix(curvature,penetration*(sphere_r+center_z)/(r*r*sphere_r),blend);
        }
        bead=max(bead,(1.-smoothstep(.03,.19,abs(u-.98)))*(.40+.60*seed));
    }}
    let cavity=saturate(-h/depth_mm);
    let rim=bead*(1.-smoothstep(0.,.36,cavity));
    return McPeen(h+.055*depth_mm*rim,cavity,rim,curvature);
}

struct McChip { height_mm: f32, fracture: f32, lip: f32, terrace: f32 }
alias loft_type_McChip = McChip;
fn mc_conchoidal_chip(p_mm: vec2f, edge_sdf_mm: f32, scale_mm: f32) -> McChip {
    // Fan-shaped shell marks radiate from successive percussion points.
    let t=p_mm.x/scale_mm;
    let k=i32(floor(t));
    var shell=1e4;
    for(var i=-1;i<=1;i++) {
        let id=vec3i(k+i,114,3);
        let d=vec2f((t-f32(k+i)-lattice(id))*.78,edge_sdf_mm/scale_mm-.39-.75*lattice(id+5));
        shell=min(shell,length(d)+.22*lattice(id+11));
    }
    let edge=edge_sdf_mm+scale_mm*(.31*shell-.23);
    let face=1.-smoothstep(-.075*scale_mm,.03*scale_mm,edge);
    let lip=exp(-abs(edge)/(.075*scale_mm));
    let disruption=mc_grain(p_mm/(.64*scale_mm)+7.2,1.);
    let phase=2.4*shell+.31*disruption;
    let wave=fract(phase);
    let terrace=(wave-smoothstep(.82,1.,wave))*bandlimit_weight(1.,mc_pitch(vec2f(phase,0)))*smoothstep(-.46,.58,disruption);
    let depth=scale_mm*(.18+.49*saturate(-edge/scale_mm));
    return McChip(-depth*face+.047*scale_mm*lip+.082*scale_mm*terrace*face,face,lip,terrace);
}

// RGB extinction per mm. The three independent laminae interlock where their
// directions cross. Looking obliquely shifts the optical column through them.
fn mc_fibrous_veins(p_mm: vec3f, flow_dir: vec2f, scale_mm: f32) -> vec3f {
    let axis=flow_dir/max(length(flow_dir),1e-6);
    var pigment=vec3f(0);
    for(var i=0u;i<3u;i++) {
        let depth=array(0.,1.5,4.)[i];
        let angle=array(0.,.54,-.77)[i];
        let v=mat2x2f(cos(angle),sin(angle),-sin(angle),cos(angle))*axis;
        let q=p_mm.xy/scale_mm+vec2f(.32,-.18)*(p_mm.z-depth)/scale_mm;
        let chart=vec2f(dot(q,v),dot(q,vec2f(-v.y,v.x)));
        // One continuous cloud volume. Coarse inclusions remain correlated
        // through the optical column. Deeper fibrils have a wider point spread.
        let voxel=vec3f(q,(p_mm.z-depth)/scale_mm);
        let warp=vec3f(grain3(voxel*.46+4.1),grain3(voxel*.51-2.8),grain3(voxel*.57+9.4))-.5;
        let w=voxel+.83*warp;
        let cloud=.51*grain3(w*vec3f(.77,.90,.80)+11.)+
                  .32*grain3(w*1.89-6.)+.17*grain3(w*4.27+3.2);
        let bend=.48*mc_noise(chart/1.84+warp.xy,1.)+.14*mc_grain(chart*.92+3.1,1.);
        let draw=chart+vec2f(.26*warp.x,bend)+f32(i)*5.13;
        let strands=mc_noise(draw/vec2f(.57,.14+.047*depth),1.);
        let fibril=mc_packet(draw/vec2f(.38,.092+.042*depth),1.).x;
        let felt=mc_grain(draw/vec2f(.30,.24+.024*depth)+2.6,1.);
        let tuft=smoothstep(.39,.78,cloud+.16*strands+.075*fibril+.095*felt);
        // Growth is concentrated inside mineral-rich layers. The sparse
        // surface needles terminate inside their parent inclusion.
        let density=tuft*mix(.40,1.,smoothstep(.24,.77,cloud));
        pigment+=array(.26,.42,.58)[i]*density*exp(-vec3f(.23,.069,.15)*depth);
    }
    return pigment;
}

// height is signed displacement from the *local undeformed host*.
// Positive curvature opens toward air (mm^-1). Convex and worn areas stay bare.
fn mc_crevice_deposit(height_mm: f32, curvature: f32, wear_mask: f32, seed_noise: f32) -> f32 {
    let shelter=smoothstep(0.,.24,-height_mm)*smoothstep(0.,.075,curvature);
    return shelter*(1.-saturate(wear_mask))*smoothstep(.02,.70,seed_noise);
}
