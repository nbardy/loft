// SPDX-License-Identifier: Apache-2.0
//@import "ravine_rest.wgsl"
//@import "../../stdlib/materials/continuum_nature_pages.wgsl"
//@import "../../stdlib/materials/stream_sand.wgsl"

// Fine occupancy uses signed distances to the same rest charts. The bridge is a curved
// solid around the sampled spine, so the window transmits sky and rear-bank bounce.
fn bridge_gap(p:vec3f) -> vec2f {
    var t = 0.;
    var best = 1e6;
    var a = spine(0.);
    for(var j=0;j<24;j++) {
        let b = spine(f32(j+1)/24.);
        let s = saturate(dot(p-a,b-a)/max(1e-12,dot(b-a,b-a)));
        let r = distance(p,mix(a,b,s));
        if r<best { best=r; t=(f32(j)+s)/24.; }
        a=b;
    }
    let center = spine(t);
    let d = unit(spine(t+.001)-spine(t-.001));
    let side = unit(cross(vec3f(0,0,1),d));
    let v = unit(p-center);
    let angle = atan2(dot(v,cross(d,side)),dot(v,side)+1e-8);
    let rim = support(4u,vec2f(t,fract(angle/RS_TAU))).p;
    return vec2f(best-distance(rim.xyz,center),rim.w);
}
fn geology(p:vec3f) -> vec4f {
    let bed = support(0u,bed_uv(p.xz)).p;
    let wall_uv = vec2f((p.z+19.)/25.4,(p.y+2.)/14.);
    let east = p.x>creek(p.z);
    let w = support(select(1u,2u,east),wall_uv).p;
    let rear = support(3u,vec2f((p.x+6.)/12.,(p.y+3.)/rear_height(p.x))).p;
    var donor = vec2f(select(p.x-w.x,w.x-p.x,east),w.w);
    let dr = d_rear(p,rear.z);
    if dr<donor.x { donor=vec2f(dr,rear.w); }
    if abs(p.z+11.)<1.7 && p.x>0. && p.y<4.6 {
        let r = bridge_gap(p);
        if r.x<donor.x { donor=r; }
    }
    if p.y<3. {
        for(var i=0u;i<18u;i++) {
            let s = rock(i);
            let d = p-s.xyz;
            if dot(d,d)>wh_sq(1.75*s.w+.2) { continue; }
            let radii = rock_axes(i)*s.w;
            let bed_offset = br_bed(d.xz,radii,br_key(stone_seed(i+5u))).w;
            let v = unit(vec3f(d.x,(d.y-bed_offset)/select(.90,.80,i==1u),d.z)/radii);
            let uv = vec2f(fract(atan2(v.z,v.x+1e-8)/RS_TAU),acos(clamp(v.y,-1.,1.))/RS_PI);
            let shell = support(5u+i,uv).p;
            let r = length(d)-distance(s.xyz,shell.xyz);
            if r<donor.x { donor=vec2f(r,shell.w); }
        }
    }
    let sand = p.y-bed.y<donor.x;
    if sand { donor=vec2f(p.y-bed.y,bed.w); }
    if donor.x>=.17 { return vec4f(0); }
    // The 30 cm voxel sees an entire moss tile. Use the measured page
    // means here, leaving the resolved joint and nap to the shaded pass.
    let mat = cn_read_mip(CN_SLOT_MOSS,vec2f(0),cn_max_mip()).pigment_phase.rgb;
    var mineral = cn_read_mip(CN_SLOT_KARST,vec2f(0),cn_max_mip()).pigment_phase.rgb;
    let wet = ri_wet_shelf(p.y,.5,0.,1.);
    mineral *= 1.-.62*wet.x;
    if sand { mineral=stream_sand(bed.xyz,UP,bed.y,CG_PITCH,17u).albedo; }
    let albedo = mix(mineral,mat*vec3f(.72,.72,.82),donor.y);
    return vec4f(albedo,1.)*(1.-smoothstep(-.17,.17,donor.x));
}
fn canopy_voxel(p:vec3f) -> vec4f {
    var wood = 0.;
    var trans = 1.;
    for(var i=0u;i<22u;i++) {
        if distance(p,segment(i,7u).n.xyz)>3.6 { continue; }
        for(var j=0u;j<18u;j++) {
            let ab = segment(i,j);
            let d = ab.n.xyz-ab.p.xyz;
            let f = saturate(dot(p-ab.p.xyz,d)/max(1e-12,dot(d,d)));
            let r = distance(p,ab.p.xyz+f*d)-mix(ab.p.w,ab.n.w,f);
            wood = max(wood,(1.-smoothstep(-.16,.16,r))*min(1.,7.*ab.p.w));
            if j==12u || j==17u {
                let cluster = (p-ab.n.xyz+UP*.12)/vec3f(1.04,.90,1.06);
                let ap = canopy_aperture(ab.n.xyz);
                trans *= 1.-select(.09,.24,i<9u)*(1.-.42*ap)*(1.-smoothstep(.21,1.18,length(cluster)));
            }
        }
    }
    let green = (1.-wood)*(1.-trans);
    return vec4f(wood*vec3f(.105,.061,.024)+green*vec3f(.033,.063,.025),wood+green);
}
@compute @workgroup_size(8,8,1) fn inject_cs(@builtin(global_invocation_id) id:vec3u) {
    let p = cg_center(cg_unaddr(id.xy,CG_DIMS));
    var vox = geology(p);
    if p.y>3.5 && vox.a<1. { vox+=(1.-vox.a)*canopy_voxel(p); }
    if abs(p.x-LIP.x)<1.7 && abs(p.z-LIP.z-1.25)<1.65 && p.y<LIP.y+.25 && p.y>-.1 {
        // A filtered, fixed-time donor keeps animation out of the load bake.
        let density = plunge_density(RAV_PLUNGE,p,0.,CG_PITCH);
        let alpha = 1.-exp(-CG_PITCH*dot(density,vec3f(.68,.94,1.)));
        // The return pass treats linear RGB in excess of opacity as emitted whitewater.
        vox = vec4f(alpha*vec3f(1.33,1.51,1.48),alpha)+(1.-alpha)*vox;
    }
    textureStore(VoxOut,id.xy,vox);
}
