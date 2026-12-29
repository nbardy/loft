// The bed is a height field. Its continuation through the hollow mouth
// must not form a second opaque surface. Measure a signed clearance
// on the deformed liner, shared by the camera, sun and ray mesh.
struct Node { pos:vec4f, uv:vec4f }
@group(1) @binding(0) var<storage,read_write> BedCut:array<f32>;
@group(1) @binding(1) var<storage,read_write> Shell:array<Node>;
@group(1) @binding(2) var<storage,read> Aperture:array<vec4f>;
@group(1) @binding(3) var<storage,read> BurrowSpine:array<BurrowStation>;
@group(1) @binding(4) var<storage,read> Caps:array<vec4f>;
@group(1) @binding(5) var<storage,read> Breach:array<vec4f>;
@group(1) @binding(6) var<storage,read> Roof:array<vec4f>;
{{PATH}}
{{RIM_SAMPLE}}

// Follow one meridian from the inner roll at 416 to the pole at 576.
// Intersect with the local cross section of the curved spine. The
// axial extent varies with angle, especially in a cleft between lips.
fn meridian(i:u32,axis:vec3f,centre:vec3f)->vec3f {
    var lo=416u;
    var hi=576u;
    var a=Shell[241u*lo+i].pos.xyz-centre;
    if dot(a,axis)<=0. {return a;}
    var b=Shell[241u*hi+i].pos.xyz-centre;
    for(var k=0u;k<8u;k++){
        if hi<=lo+1u {break;}
        let j=(hi+lo)/2u;
        let p=Shell[241u*j+i].pos.xyz-centre;
        if dot(p,axis)>0. {lo=j;a=p;}else{hi=j;b=p;}
    }
    return mix(a,b,saturate(dot(a,axis)/max(.00001,dot(a-b,axis))));
}

fn bed_clearance(p:vec3f,t:f32)->f32 {
    let amount={{COUPLING}}();
    if amount<=0. || t<0. || t>6. || p.x>=0. {return 1.;}
    let k=u32(12.*t)*2u;
    let lip=mix(Aperture[k],Aperture[k+2u],fract(t*12.));
    if distance(p,lip.xyz)>36. {return 1.;}
    let gap=rim_distance(p,t);
    if gap.y>1.5 {return 1.;}
    var s=192.;
    var base=burrow_frame(s);
    for(var j=0u;j<4u;j++) {
        s=clamp(s+dot(p-base.p,base.axis),173.,208.);
        base=burrow_frame(s);
    }
    let plane=p-base.axis*dot(p-base.p,base.axis);
    let radial=plane-base.p;
    let r=length(radial);
    if r>15. || s<=173. {return 1.;}
    let ray=radial/max(.0001,r);
    let side=cross(base.axis,ray);
    // Intersect a ray with the moving cross section. Use the outermost
    // crossing at a fold. A fixed bore left rings of bed behind the
    // teeth as the liner flared. Keep the cut just inside the flesh.
    let detached={{RELEASE}}()>0.;
    let step=select(4u,2u,detached);
    var a=meridian(240u-step,base.axis,base.p);
    var prev=dot(a,side);
    var radius=0.;
    for(var j=0u;j<240u;j+=step){
        let b=meridian(j,base.axis,base.p);
        let next=dot(b,side);
        if (prev<0.)!=(next<0.) {
            radius=max(radius,dot(ray,mix(a,b,prev/(prev-next))));
        }
        a=b;
        prev=next;
    }
    let depth=-gap.y;
    if detached {
        // The rolled lip narrows to 31 cm. Inset the cut by half
        // the diagonal of a 72 cm sand cell. At the rim a point
        // must be inside both the aperture and the moving liner.
        // Blending the two distances there could cut through a fold.
        let margin=.72*.70710678;
        let front=gap.x+margin;
        // Once past the roll the thick lining can swallow the
        // remaining edge. A fixed inset leaves arcs between the fangs.
        let sidewall=r-radius+mix(margin,-.56,smoothstep(1.6,4.2,depth));
        let bore=mix(max(front,sidewall),sidewall,smoothstep(1.32,3.5,depth));
        return max(max(margin-depth,bore),174.-s)+14.*(1.-amount);
    }
    let wall=r-radius-.56;
    let reach=mix(gap.x-.32,wall,smoothstep(.1,1.7,depth));
    return max(max(.13-depth,reach),174.-s)+14.*(1.-amount);
}

// Each pair is (solid depth, air gap). A ghost has the original
// unbroken layer. It can receive edge samples, never release sand.
{{SLAB_BASIS}}
fn cover_depths(cell:vec2i,k:u32,u:f32)->vec4f {
    if any(cell<vec2i(0)) || any(cell>=vec2i(64,48)) {return vec4f(4.2,0.,0.,0.);}
    let i=u32(cell.x+64*cell.y);
    let a=3072u*k+i;
    let solid=4.2+mix(Breach[a].x,Breach[a+3072u].x,u);
    let void_m=mix(Roof[a].y,Roof[a+3072u].y,u);
    let cap=Caps[i];
    return vec4f(solid,void_m,cap.x+Caps[i+3072u].x,cap.w-cap.x);
}

// On cell centres B2 splits the charge 1:6:1. On a half knot
// B2 and the linear surface both split 1:1. For each centre pair
// i,j take at most the local depth, returning exactly the unused
// part of the reverse transfer. The two corrections cancel in the
// triangle integral and both remaining thicknesses stay nonnegative.
fn floor_drop(p:vec2f)->vec2f {
    let raw=(p-vec2f(-27.,0.))/.72+vec2f(31.5,23.5);
    if any(raw<=vec2f(-1.5)) || any(raw>=vec2f(64.5,48.5)) {return vec2f(0.);}
    let q=.5*round(2.*raw);
    let grid=vec2i(floor(q+.5));
    let same=fract(q)==vec2f(0.);
    let phase=frame.eye.w*24.;
    var drop=vec2f(0.);
    for(var j=0;j<9;j++){
        let cell=grid+vec2i(j%3-1,j/3-1);
        let w=slab_basis(q-vec2f(cell));
        if w==0. {continue;}
        let b=cover_depths(cell,u32(phase),fract(phase));
        let a=cover_depths(select(cell,grid,same),u32(phase),fract(phase));
        drop+=w*(min(a.xy,b.zw)+max(vec2f(0.),a.zw-b.xy));
    }
    return vec2f(drop.x+drop.y,drop.x);
}
@compute @workgroup_size(64) fn intersect_cover(@builtin(global_invocation_id) id:vec3u){
    if id.x>=49601u {return;}
    let j=150721u+id.x;
    var p=Shell[j].pos.xyz;
    if {{RELEASE}}()>0. && frame.eye.w>0. && frame.eye.w<6. && p.x<0. {
        let drop=floor_drop(p.xz);
        p.y-=drop.x;
        // The empty space under a suspended slab adds to the
        // displacement but cannot expose an extra band of mineral.
        Shell[j].uv.z-=drop.y;
        // This invocation owns its bed vertex. meridian only reads
        // the disjoint range of liner vertices in the same buffer.
        Shell[j].pos.y=p.y;
    }
    BedCut[id.x]=bed_clearance(p,frame.eye.w);
}
