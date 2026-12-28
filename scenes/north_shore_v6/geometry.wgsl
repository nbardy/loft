{{CANOPY}}
{{WATER}}
{{SITE}}
{{GEOMETRY}}
{{TYPES}}
{{SHRUBS}}
{{RELIEF}}
@group(1) @binding(0) var<storage,read> Roots:array<vec4f>;
@group(1) @binding(1) var<storage,read> Habitat:array<EcoCell>;
@group(1) @binding(2) var<storage,read> RockSites:array<u32>;
@group(1) @binding(3) var<storage,read_write> Patches:array<Patch>;
{{GROWTH}}
{{COLONIES}}
fn blank(c:vec2f)->Vertex {return vertex(vec3f(0,-1,0),UP,c,0u,0u);}
fn cane(id:u32)->ShrubCane {
    let clump=id/4u;let limb_id=id%4u;
    var z=2.55-f32(clump/2u)*1.20;var x=creek(z)+select(-1.,1.,(clump&1u)!=0u)*(2.0+.61*rnd(clump));
    if clump==0u {x=-2.43;z=1.38;} if clump==1u {x=2.92;z=.12;}
    if clump==2u {x=-2.95;z=-2.44;} if clump==3u {x=2.15;z=-2.13;}
    if z> -3.5 {x=select(min(x,-2.46),max(x,2.92),(clump&1u)!=0u);}
    let a=TURN*rnd(clump+931u)+2.4*f32(limb_id);
    let reach=.58+.61*rnd(id+21u);let height=1.49+1.17*rnd(id+31u);
    return ShrubCane(vec3f(x,terrain(vec2f(x,z))-.01,z),height*(.23+.13*rnd(id)),
        vec3f(cos(a)*reach*1.25,height,sin(a)*reach),(.068+.043*rnd(id+52u)),id*701u+9u);
}
fn pebble(i:u32,c:vec2f)->Vertex {
    let id=i/24u;let cell=vec2f(f32(id%15u),f32(id/15u));
    let z=5.4-(cell.y+.75*rnd(id+43u))*.193;
    let x=creek(z)+(cell.x-7.+.8*(rnd(id+731u)-.5))*.179;
    let uv=patch_uv(i,6,4,c);let a=TURN*uv.x;let lat=PI*(uv.y-.5);
    let n=vec3f(cos(lat)*cos(a),sin(lat),cos(lat)*sin(a));
    let scale=(.082+.081*rnd(id+7u))*vec3f(1.16,.53+.26*rnd(id+83u),.91);
    let peb=sign(n)*pow(abs(n),vec3f(.85))*scale*(1.+.085*cos(3.*a+f32(id))*cos(lat));
    let rot=TURN*rnd(id+58u);let ring=mat2x2f(cos(rot),sin(rot),-sin(rot),cos(rot));
    let q=ring*peb.xz;let nn=ring*(n/scale).xz;
    let depth=.141+.152*rnd(id+101u)+.032*sin(z*3.);
    let y=creek_wave(vec2f(x,z)).x-depth;
    return vertex(vec3f(x+q.x,y+peb.y,z+q.y),vec3f(nn.x,n.y/scale.y,nn.y),uv,STONE,2048u+id);
}
fn ground_point(xz:vec2f)->vec3f {
    let erode=(fb(xz*6.7)-.5)*.11;
    return vec3f(xz.x,terrain(xz)+erode,xz.y);
}
// xyz is the displaced position; w travels with the same vertex through both
// integrators. Bark needs only the angle for its UV since height is metric.
fn bole_point(id:u32,uv:vec2f)->vec4f {
    let v=clamp(uv.y,0.,1.);let t=v*(.22+.78*v);
    let axis=trunk_axis(id,t);let root=stand(id);
    let a=TURN*fract(uv.x);let h=axis.y-root.y;
    var sculpt:vec2f;
    if cedar_species(id) {sculpt={{CEDAR_RELIEF}}(a,h,root.w,id);}
    else {sculpt={{BROAD_RELIEF}}(a,h,root.w,id);}
    // The tapered wood core of a young cedar can be thinner than a basal
    // fissure at the crown. Attenuate the relief on those final internodes.
    let crown=1.-.40*smoothstep(.78,1.,t);
    let ring=circle(a)*(root.w*(1.-.84*t)+crown*sculpt.x);
    return vec4f(axis+vec3f(ring.x,0,ring.y),sculpt.y);
}
fn snag_point(uv:vec2f)->vec4f {
    let chart=vec2f(fract(uv.x),clamp(uv.y,0.,1.));
    let p=snag(chart,false).p;let a=TURN*chart.x;let root=stand(0u);
    let relief={{CEDAR_RELIEF}}(a,p.y-root.y,root.w,0u);
    // The torn lip inherits the outer displacement, fading into the hollow.
    let shell=1.-smoothstep(8./12.,10./12.,chart.y);
    let ring=circle(a)*(shell*relief.x);
    return vec4f(p+vec3f(ring.x,0,ring.y),shell*relief.y);
}
fn stone_point(piece:u32,uv:vec2f)->vec3f {
    let ring=array<vec2f,17>(vec2f(0,.43),vec2f(.072,.46),vec2f(.155,.32),vec2f(.22,.239),
        vec2f(.47,.193),vec2f(.535,.318),vec2f(.584,.34),vec2f(.639,.305),vec2f(1.0,.32),
        vec2f(1.042,.34),vec2f(1.079,.529),vec2f(1.146,.55),vec2f(1.196,.397),
        vec2f(1.316,.20),vec2f(1.341,.095),vec2f(1.418,.139),vec2f(1.572,.003));
    let root=vec3f(SHRINE.x,shrine_floor()-.009,SHRINE.z);
    let a=TURN*uv.x+.3927;let radial=vec3f(cos(a),0,sin(a));let t=uv.y;
    if piece>=16u {
        let off=.26*circle(PI*.25+f32(piece-16u)*PI*.5);let k=radial*.046;
        let taper=1.+.11*pow(abs(2.*t-1.),4.);
        let p=root+vec3f(off.x,.636+t*.377,off.y)+k*taper;
        return p+radial*.004*(grain3(p*36.)-.5);
    }
    if piece==7u {return root+radial*mix(.078,.033,t)+vec3f(-.032,.636+.050*t,.062);}
    let low=ring[piece];let high=ring[piece+1u];
    var profile=mix(low,high,t);
    // Round the join inside each adjacent segment. Both evaluate the same displaced ring.
    let prev=ring[max(1u,piece)-1u];let next=ring[min(16u,piece+2u)];
    if piece!=0u && piece!=8u && t<.13 {profile+=.028*(prev-low+high-low)*pow(1.-t/.13,2.);}
    if piece<15u && piece!=6u && t>.87 {profile+=.028*(low-high+next-high)*pow((t-.87)/.13,2.);}
    let eaves=smoothstep(1.012,1.087,profile.x)*(1.-smoothstep(1.175,1.33,profile.x));
    let corners=cos(a*4.+.54);
    var p=root+radial*(profile.y*(1.+.068*eaves*corners))+UP*(profile.x+.047*eaves*corners);
    let fluted=smoothstep(1.34,1.43,profile.x);
    p+=radial*.004*cos(10.*a+.42)*fluted*(1.-t*f32(piece==15u));
    let fracture=grain3(p*18.3)+.39*grain3(p*56.7)-.695;
    // A continuous 3D vector field keeps the faces welded even where a moulding has a hard normal.
    return p+.012*fracture*radial+UP*(.012*fracture+.004*(grain3(p*93.)-.5))*max(.16,eaves);
}
// Three-sided tapered filaments grow in small colonies along the underside of the crossing cedar.
fn pendant(id:u32,uv:vec2f)->Vertex {
    let tuft=id/3u;let seed=id*71u+689u;
    let t=(f32(tuft)+.22+.50*rnd(tuft*17u+313u))*.098+.013*(rnd(seed)-.5);
    // Anchor to the same polygonal surface as the five-segment limb at grazing incidence.
    let station=clamp(t*5.,0.,4.999);
    let a=limb(7u,floor(station)/5.);let b=limb(7u,(floor(station)+1.)/5.);
    let wood=mix(a,b,fract(station));
    let lateral=(rnd(seed+1u)-.5)*1.15*wood.w;
    let base=wood.xyz+vec3f(0,-sqrt(max(0.,wood.w*wood.w-lateral*lateral))*.88,lateral);
    let fall=(.13+.32*rnd(tuft+83u))*(.48+.74*rnd(seed+2u));
    let v=uv.y;let wind=vec2f(.025*sin(3.7*v+5.*rnd(seed)),.012*sin(6.1*v+4.*rnd(seed+3u)));
    let c=base+vec3f(wind.x,-fall,wind.y)*v;
    let radius=(.0017+.0024*rnd(seed+4u))*(1.-.95*v);
    let ring=circle(TURN*uv.x+f32(id));
    let normal=vec3f(ring.x,.012,ring.y);
    return vertex(c+radius*normal,normal,uv,BEARD,id);
}
fn water_site(uv:vec2f)->vec3f {
    let z=mix(-19.,6.5,uv.y);let x=creek(z)+(uv.x-.5)*5.3;
    return vec3f(x,creek_wave(vec2f(x,z)).x,z);
}
// Intersect each chart direction with a convex set of fracture planes. Wide
// feet continue into the bank instead of turning back under a moss overhang.
fn mantle_point(rock:u32,uv:vec2f)->vec3f {
    let r=rock_shape(rock);
    let t=clamp(uv.y,0.,1.);let pole=t==0. || t==1.;
    let u=select(fract(uv.x),0.,pole);
    // Creek foam follows the shared obstacle profile. Close the two tiny
    // latitude rings at a common vertex without changing the waterline.
    if rock==1u || rock==3u || rock==7u {
        let p=rock_point(rock,vec2f(u,t));
        return select(p,vec3f(r.x,p.y,r.z),pole);
    }
    let lat=PI*(t-.5);let ring=circle(TURN*u)*select(cos(lat),0.,pole);
    let d=vec3f(ring.x,sin(lat),ring.y);
    let rake=.16-.39*rnd(rock);
    let x=d.x+rake*d.z;let z=d.z-.72*rake*d.x;
    let walls=max(abs(x)+.06*d.y,abs(z)+.115*d.y);
    let corners=max(abs(.54*x+.77*z),abs(.74*x-.66*z)+.046*x);
    let crown=d.y+.084*x+.057*z;
    let shoulder=max(.64*abs(x)+.56*d.y,.63*abs(z)+.63*d.y);
    let split=max(.47*x+.46*z+.57*d.y,-.54*x+.47*z+.54*d.y);
    let bound=max(max(walls,corners),max(max(crown,-.76*d.y),max(shoulder,split)));
    let axes=r.w*vec3f(1.16+.47*rnd(rock),.66+.21*rnd(rock+14u),.83+.33*rnd(rock+35u));
    let q=d*axes/bound;
    let p=r.xyz+q;
    let bed=grain3(p*3.8+.47*f32(rock));
    let moss=smoothstep(.57,.74,t);
    // Shallow flaking follows the slant of the stone. Vary its reach
    // along the face so that no cut runs all the way around the rock.
    let layers=grain3(vec3f(p.x,4.*p.y+.57*p.x,p.z)*3.1+.36*bed);
    let relief=r.w*(.091*(bed-.5)+.053*(layers-.5)+.019*(grain3(p*10.6)-.5));
    let tuft=moss*min(1.,2.*r.w)*(.047+.035*(grain3(p*7.3)-.5));
    var stone=p+d*(relief+tuft);
    if rock==0u {
        stone+=d*(.024*face_mat(vec2f(u,t)));
        // The pedestal's lowest open ring is radius .43 at floor minus
        // 9 mm. Seat the entire ring before easing into the sloping cap.
        let seat=smoothstep(.47,.79,length(q.xz));
        if d.y>0. {stone.y=mix(shrine_floor()+.006,stone.y,seat);}
    }
    return stone;
}
fn surface_vertex(kind:u32,id:u32,cell:u32,c:vec2f,uv:vec2f)->Vertex {
    let du=vec2f(.0007,0);let dv=du.yx;
    switch kind {
    case 0u: {
        let xz=mix(vec2f(-17,-26),vec2f(17,7),uv);
        let dx=ground_point(xz+du*24.)-ground_point(xz-du*24.);
        let dz=ground_point(xz+dv*24.)-ground_point(xz-dv*24.);
        return vertex(ground_point(xz),cross(dz,dx),uv,SOIL,0u);
    }
    case 1u,2u,3u: {
        let rock=id+array<u32,3>(0u,1u,4u)[kind-1u];
        // A one-cell secant bevels the ridges. At a welded pole the
        // circumferential secant vanishes, so use the cap normal there.
        let step_uv=.5/vec2f(CHARTS[kind].yz);
        let dx=vec2f(step_uv.x,0);let dy=vec2f(0,step_uv.y);
        let n=cross(mantle_point(rock,uv+dy)-mantle_point(rock,uv-dy),
                    mantle_point(rock,uv+dx)-mantle_point(rock,uv-dx));
        let normal=select(n,UP*sign(uv.y-.5),uv.y==0. || uv.y==1.);
        return vertex(mantle_point(rock,uv),normal,uv,STONE,rock);
    }
    case 4u: {return boulder(id+8u,uv);}
    case 5u: {
        let p=snag_point(uv);
        let n=cross(snag_point(uv+dv).xyz-snag_point(uv-dv).xyz,
                    snag_point(uv+du).xyz-snag_point(uv-du).xyz);
        let inner=(cell/CHARTS[5].y)*3u>=2u*CHARTS[5].z;
        return vertex(p.xyz,n,vec2f(uv.x,p.w),select(CEDAR,HEART,inner),0u);
    }
    case 6u,7u: {
        var tree=0u;
        if kind==6u {tree=HERO_CEDARS[id];}else{tree=MIDDLE_BOLES[id];}
        let p=bole_point(tree,uv);
        let n=cross(bole_point(tree,uv+dv).xyz-bole_point(tree,uv-dv).xyz,
                    bole_point(tree,uv+du).xyz-bole_point(tree,uv-du).xyz);
        return vertex(p.xyz,n,vec2f(uv.x,p.w),select(BARK,CEDAR,cedar_species(tree)),tree);
    }
    case 8u: {return trunk(id+9u,uv);}
    case 9u: {if id<7u {return blank(uv);} return branch(id,uv);}
    case 10u: {
        let p=stone_point(id,uv);
        let n=cross(stone_point(id,uv+dv)-stone_point(id,uv-dv),stone_point(id,uv+du)-stone_point(id,uv-du));
        return vertex(p,n,uv,select(CARVED,BRONZE,id==7u),id);
    }
    case 11u: {return pebble(cell,c);}
    case 12u: {return vertex(water_site(uv),UP,uv,WATER,0u);}
    case 13u: {
        if id>=448u {
            let p=water_site(vec2f(uv.x,(f32(id-448u)+uv.y)/176.));return vertex(vec3f(p.x,-2.,p.z),-UP,uv,WATER,1u);
        }
        var edge=vec2f(0);var n=UP;
        if id<352u {
            let e=id/176u;edge=vec2f(f32(e),(f32(id%176u)+uv.x)/176.);n=vec3f(2.*f32(e)-1.,0,0);
        }else{
            let e=(id-352u)/48u;edge=vec2f((f32(id%48u)+uv.x)/48.,f32(e));n=vec3f(0,0,2.*f32(e)-1.);
        }
        let p=water_site(edge);return vertex(vec3f(p.x,mix(-2.,p.y,uv.y),p.z),n,uv,WATER,1u);
    }
    case 14u: {let p=shrub_surface(cane(id),0u,0u,uv);return vertex(p.p,p.normal,uv,BARK,id+4096u);}
    case 15u: {
        // The fallen cedar follows the cut bank. A broadside log across the
        // whole channel reads as a flat black bar in the reflected sky.
        let a=vec2f(-3.53,-3.76);let b=vec2f(-2.36,-7.86);
        let axis=mix(a,b,uv.y);
        let h=mix(terrain(a),terrain(b),uv.y)+.14-.14*sin(PI*uv.y);
        let angle=TURN*uv.x;let across=normalize(vec2f(a.y-b.y,b.x-a.x));
        let n=cos(angle)*vec3f(across.x,0,across.y)+sin(angle)*UP;
        let r=(.26-.105*uv.y)*(.94+.06*cos(5.*angle));
        return vertex(vec3f(axis.x,h,axis.y)+r*n,n,uv,CEDAR,150u);
    }
    case 16u: {
        let v=trunk(8u+id,uv);return Vertex(v.p+vec3f(-.8,0,-26.),v.n,uv,v.tag);
    }
    default: {return pendant(id,uv);}
    }
}
fn bake_surface(i:u32){
    var p:Patch;
    if i<CHARTS[18].x {
        var k=0u;while i>=CHARTS[k+1u].x {k++;}
        let grid=CHARTS[k];let cell=i-grid.x;let id=cell/(grid.y*grid.z);
        for(var j=0u;j<4u;j++){
            let c=array<vec2f,4>(vec2f(0),vec2f(1,0),vec2f(1),vec2f(0,1))[j];
            let uv=patch_uv(cell,grid.y,grid.z,c);
            let v=surface_vertex(k,id,cell,c,uv);
            p.p[j]=vec4f(v.p,pack_uv(v.uv));p.n[j]=vec4f(v.n,v.tag);
        }
    }
    p.n[3].w=-1.;Patches[i]=p;
}
fn instance(origin:vec3f,side:vec3f,up:vec3f,along:vec3f,scale:vec3f,proto:u32,m:u32,id:u32)->Patch {
    var p:Patch;p.p[0]=vec4f(origin,1);p.p[1]=vec4f(side*scale.x,0);
    p.p[2]=vec4f(up*scale.y,0);p.p[3]=vec4f(along*scale.z,0);
    p.n[0].w=tag(m,id);p.n[1].w=f32(proto);return p;
}
fn fern_support(root:vec3f,rock:u32)->vec3f {
    let grid=rock_grid(rock);let first=grid.x;var level=-100.;
    for(var i=0u;i<grid.y*grid.z;i++){
        let m=Patches[first+i];
        for(var j=1u;j<=2u;j++){
            let e=m.p[j].xyz-m.p[0].xyz;let f=m.p[j+1u].xyz-m.p[0].xyz;
            let d=root.xz-m.p[0].xz;let det=e.x*f.z-f.x*e.z;if abs(det)<1.e-9 {continue;}
            let u=(d.x*f.z-d.y*f.x)/det;let v=(e.x*d.y-e.z*d.x)/det;
            if min(u,v)>=0. && u+v<=1. {level=max(level,m.p[0].y+u*e.y+v*f.y);}
        }
    }
    return vec3f(root.x,select(root.y,level+.004,level> -99.),root.z);
}
// A chart root follows the same (0,2) diagonal as the TLAS and the visible rock.
fn patch_surface(idx:u32,uv:vec2f)->Vertex {
    let mesh=Patches[idx];
    let tri=select(1u,2u,uv.y>uv.x);
    let b=select(vec3f(1.-uv.x,uv.x-uv.y,uv.y),vec3f(1.-uv.y,uv.x,uv.y-uv.x),tri==2u);
    let pt=b.x*mesh.p[0].xyz+b.y*mesh.p[tri].xyz+b.z*mesh.p[tri+1u].xyz;
    let n=normalize(b.x*mesh.n[0].xyz+b.y*mesh.n[tri].xyz+b.z*mesh.n[tri+1u].xyz);
    let chart=b.x*unpack_uv(mesh.p[0].w)+b.y*unpack_uv(mesh.p[tri].w)+b.z*unpack_uv(mesh.p[tri+1u].w);
    return Vertex(pt,n,chart,mesh.n[0].w);
}
fn crevice_support(chart:vec2f)->Vertex {
    let grid=CHARTS[1];let coord=chart*vec2f(grid.yz);let cell=vec2u(coord);
    return patch_surface(grid.x+cell.x+cell.y*grid.y,fract(coord));
}
fn spray_site(i:u32)->Patch {
    var origin=vec3f(0);var along=vec3f(0,0,1);var side=vec3f(1,0,0);var scale=vec3f(1.);
    var family=0u;var organ=i;var variant=hash_u(i+61u)%8u;
    if i<5376u {
        let a=twig(i,vec2f(.5,0));let b=twig(i,vec2f(.5,1));let r=twig(i,vec2f(1.,0));
        if distance(a.p,b.p)<.03 {var dead:Patch;return dead;}
        origin=a.p;let delta=b.p-a.p;
        let length_m=max(.1,length(delta));
        family=u32(mat_id(a.tag)==SPRAY);
        // Pitch the whole spray, then let its axis bend down under its own weight.
        along=normalize(delta+UP*(.27*length_m));
        side=normalize(r.p-a.p-along*dot(r.p-a.p,along));
        // The inherited twig chart points left on some limbs. Gravity remains world-down.
        if dot(cross(along,side),UP)<0. {side=-side;}
        // The low maple and the crossing bough form a broken silhouette
        // in front of the distant boles. Leave space below the crossing.
        let branch_id=i/8u;
        let width=select(1.,1.32,branch_id/7u==4u || branch_id==7u);
        scale=vec3f(max(.10,distance(r.p,a.p)*2.)*width,length_m,length_m);
    }else if i==5376u+47u {
        // The front ledge has its own rhizome. A stalk rooted on the crown
        // sinks behind the convex moss shoulder before it reaches this face.
        let foot=crevice_support(vec2f(.3983,.7083));
        origin=foot.p+.001*foot.n;along=normalize(vec3f(-.118,-.956,.270));
        side=normalize(cross(UP,along));scale=vec3f(.80,.83,.83);
        family=2u;variant=3u;organ=47u;
    }else if i<6144u {
        let id=i-5376u;var root=fern_root(id/12u);

        // Repeat rhizomes along the banks, keeping each whorl rooted in
        // one place. Their overlapping arcs break up the bare soil edge.
        let clump=id/12u;
        if clump>=5u && clump<14u {
            let site=array<vec3f,9>(
                vec3f(-2.41,.84,1.09),vec3f(1.53,1.81,.92),
                vec3f(-3.08,-.85,1.15),vec3f(1.91,-1.04,1.27),
                vec3f(-3.18,-2.28,1.35),vec3f(-2.16,-5.25,1.12),
                vec3f(.23,-4.10,.74),vec3f(2.58,.45,1.32),vec3f(-1.80,2.46,.90))[clump-5u];
            root=vec4f(ground_point(site.xy)-UP*.014,site.z);
        }
        let a=f32(id%12u)*2.399963+TURN*rnd(id/12u+17u);let age=frond_age(id);
        var dir=vec3f(cos(a),0,sin(a));
        if id/12u==3u {
            let outward=normalize(vec3f(root.x-SHRINE.x,0,root.z-SHRINE.z));
            // Fronds facing the pedestal grow along its sides. Reflecting them
            // across the crown stacks the mature blades on the same front ledge.
            let sideways=cross(UP,outward);let into=max(0.,-dot(dir,outward));
            let hand=select(-1.,1.,dot(dir,sideways)>=0.);
            dir=normalize(dir+into*(1.10*outward+hand*sideways));
        }
        // Older blades retain the exported cantilever reach across the front of the rock.
        var span=root.w*(.93+.57*rnd(id+99u))*mix(.78,1.,age);origin=root.xyz;
        if id>=42u && id<47u {span*=array<f32,5>(.84,.73,.58,.97,.63)[id-42u];}
        if id<48u {origin=fern_support(origin,array<u32,4>(2,1,3,0)[id/12u]);}
        if id/12u==4u {
            // The inherited clump-four coordinates are on the lantern cup, high above this notch.
            let foot=crevice_support(vec2f(.278,.576));
            origin=foot.p+foot.n*.004;
            let turn=(f32((id*5u)%12u)-5.5)*.25+.19*(rnd(id+5u)-.5);
            let radial=normalize(vec3f(foot.n.x,0,foot.n.z));
            dir=normalize(radial*cos(turn)+cross(UP,radial)*sin(turn));
            span=(.36+.17*rnd(id+91u))*mix(.83,1.,age);
            if id==49u {
                // An upturned crozier clears the shoulder, then leans across the dark stone.
                dir=normalize(vec3f(-.60,0,.80));span=.66;
            }
        }
        if id==24u {
            // The creek-stone juvenile leans over the pool. Solve its metric span
            // from the actual rooting triangle to the free tip, using the juvenile cantilever.
            let tip=vec3f(-.023,1.65,2.69)-origin;
            let pitch=atan2(tip.y,length(tip.xz))-1.3134;
            dir=normalize(vec3f(tip.x,0,tip.z))*cos(pitch)+UP*sin(pitch);
            span=length(tip);
        }
        side=normalize(cross(UP,dir));
        along=dir;
        scale=span*vec3f(.77+.20*rnd(id+81u),1.,1.);family=2u;organ=id;variant=u32(round(7.*age));
    }else{
        let k=i-6144u;let arm=shrub_axis(cane(k/8u),1u+k%8u);
        origin=arm.root;along=normalize(arm.heading);side=normalize(cross(UP,along));
        scale=vec3f(arm.leaf_length*3.8,length(arm.heading),length(arm.heading));
        family=1u;organ=4096u+k;
    }
    if i>=5376u+744u && i<6144u {
        let k=i-5376u-744u;let site=k/6u;let crown=3u+(site/2u);
        if k%6u>=crown {var empty:Patch;return empty;}
        let chart=array<vec2f,4>(vec2f(.318,.615),vec2f(.334,.826),vec2f(.226,.573),vec2f(.149,.712))[site];
        let foot=crevice_support(chart+.002*vec2f(rnd(k),rnd(k+17u)));
        origin=foot.p+foot.n*.002;
        let radial=normalize(vec3f(foot.n.x,0,foot.n.z));let tangent=cross(UP,radial);
        // Keep every rhizome's fans in the air-facing half-space of its own ledge.
        let hand=f32(k%6u)/f32(crown-1u)*2.-1.;let turn=1.20*hand+.15*(rnd(k+7u)-.5);
        along=normalize(radial*cos(turn)+tangent*sin(turn));side=cross(UP,along);
        let span=array<f32,4>(.18,.21,.17,.23)[site]*(.66+.64*rnd(k+51u));
        scale=span*vec3f(.76,1.,1.);variant=3u+(hash_u(k+71u)%5u);
    }
    return instance(origin,side,normalize(cross(along,side)),along,scale,family*8u+variant,
        array<u32,3>(FAN,SPRAY,FERN)[family],organ);
}
fn rooted_colony(idx:u32,uv:vec2f,i:u32,lamp:bool)->Patch {
    let foot=patch_surface(idx,uv);
    let pt=foot.p;let n=foot.n;
    let v=grain3(pt*4.1+4.);let cover=stone_cover(pt,n,foot.uv,u32(foot.tag)/16u,lamp);
    var dead:Patch;
    if cover<.12 || rnd(i+179u)>cover*(.44+.53*smoothstep(.26,.65,v)) {return dead;}
    let az=TURN*rnd(i+782u);let x=normalize(cross(n,select(UP,vec3f(1,0,0),abs(n.y)>.9)));
    let side=x*cos(az)+cross(n,x)*sin(az);
    let species=select(3u,4u,rnd(i+73u)<smoothstep(.43,.74,v)*.59);
    let size=(.63+.79*rnd(i+31u))*select(1.,.47,lamp);
    var colony=instance(pt-n*.00045,side,n,cross(side,n),vec3f(size),species*8u+hash_u(i)%8u,MOSS,i);
    colony.p[0].w=f32(idx);colony.n[2].w=pack_uv(uv);return colony;
}
fn moss_site(i:u32)->Patch {
    if i%32u==0u {
        let grid=CHARTS[10];let piece=array<u32,10>(1,2,3,5,9,10,11,11,12,13)[hash_u(i+27u)%10u];
        let index=grid.x+(piece*grid.z+hash_u(i+19u)%grid.z)*grid.y+hash_u(i+91u)%grid.y;
        return rooted_colony(index,vec2f(rnd(i+51u),rnd(i+79u)),i,true);
    }
    let group=i/64u;let j=i%64u;var lower=0u;var upper=112u;
    while lower+1u<upper {let mid=(lower+upper)/2u;if RockSites[mid]<=group {lower=mid;}else{upper=mid;}}
    let rock=lower;let sector=group-RockSites[rock];let count=max(1u,RockSites[rock+1u]-RockSites[rock]);
    let cols=max(1u,u32(sqrt(f32(count)*3.3)));let rows=(count+cols-1u)/cols;
    let u=(f32(sector%cols)+(f32(j%8u)+rnd(i+19u))/8.)/f32(cols);
    let t=(f32(sector/cols)+(f32(j/8u)+rnd(i+91u))/8.)/f32(rows);
    let edge=.12+.145*sin(TURN*u*3.+f32(rock))+.083*sin(TURN*u*7.+f32(rock));
    let chart=vec2f(fract(u),.5+asin(clamp(mix(edge,.9997,t),-.1,.9997))/PI);
    let grid=rock_grid(rock);
    let coord=chart*vec2f(grid.yz);let cell=min(vec2u(coord),grid.yz-1u);
    let idx=grid.x+cell.y*grid.y+cell.x;
    // The chart reserves more trials for visible rocks. Cap accepted density in m²
    // before the coverage test so collars of neighbouring tufts admit shafts of sky.
    let mesh=Patches[idx];
    let patch_area=.5*(length(cross(mesh.p[1].xyz-mesh.p[0].xyz,mesh.p[2].xyz-mesh.p[0].xyz))+
                       length(cross(mesh.p[2].xyz-mesh.p[0].xyz,mesh.p[3].xyz-mesh.p[0].xyz)));
    let sin_lat=mix(edge,.9997,t);
    let area=patch_area*f32(grid.y*grid.z)*(1.-edge)/(PI*sqrt(max(.0001,1.-sin_lat*sin_lat)));
    if rnd(i+449u)>1480.*area/f32(64u*cols*rows) {var empty:Patch;return empty;}
    return rooted_colony(idx,fract(coord),i,false);
}
fn chart_index(grid:vec4u,chart:vec2f)->u32 {
    let cell=min(vec2u(chart*vec2f(grid.yz)),grid.yz-1u);
    return grid.x+cell.y*grid.y+cell.x;
}
fn dress(idx:u32,uv:vec2f,i:u32,proto:u32,scale:vec3f,material:u32)->Patch {
    let foot=patch_surface(idx,uv);let n=foot.n;
    let x=normalize(cross(n,select(UP,vec3f(1,0,0),abs(n.y)>.9)));
    let az=TURN*rnd(i+623u);let side=x*cos(az)+cross(n,x)*sin(az);
    var p=instance(foot.p+.0005*n,side,n,cross(side,n),scale,proto,material,i);
    p.p[0].w=f32(idx);p.n[2].w=pack_uv(uv);return p;
}
fn litter_site(idx:u32,uv:vec2f,i:u32,rock:bool,area_per_site:f32)->Patch {
    var empty:Patch;let foot=patch_surface(idx,uv);
    if foot.n.y<select(.19,.46,rock) || foot.p.y<select(.075,.115,rock) {return empty;}
    let k=rnd(i+99u)/area_per_site;let sticks=select(85.,45.,rock);
    // Larger debris lodges in the lee of the shrine boulder at the bank toe.
    let pocket=select(0.,1.-smoothstep(.14,.67,distance(foot.p.xz,SHRINE.xz+vec2f(-.29,1.19))),!rock);
    let size=.55+.93*rnd(i+13u);
    if k<sticks {
        if rnd(i+481u)<pocket*.19 {
            return dress(idx,uv,i,SHED_FAN,vec3f(.69+.48*rnd(i+17u)),HEART);
        }
        let proto=select(NEEDLE,TWIG,rnd(i+41u)<.09+.14*pocket);
        return dress(idx,uv,i,proto,vec3f(1.12*size,1.12*size,size),HEART);
    }
    let fans=select(8.6,1.65,rock);
    if k<sticks+fans {
        if grain3(foot.p*2.7)<.42 {return empty;}
        let l=.07+.15*rnd(i+29u);
        return dress(idx,uv,i,SHED_FAN,vec3f(l/.15),HEART);
    }
    let cover=select(soil_cover(foot.p,foot.n),stone_cover(foot.p,foot.n,foot.uv,u32(foot.tag)/16u,false),rock);
    if k<sticks+fans+select(8.,6.,rock) && distance(foot.p.xz,SHRINE.xz)>.52 && rnd(i)<.45*cover {
        return dress(idx,uv,i,SORREL_PLANT,vec3f(.74*size),SPRAY);
    }
    return empty;
}
fn floor_site(i:u32,moss:bool)->Patch {
    let j=select(i-BANK_LITTER,i-BANK_MOSS,moss);let rows=select(96u,128u,moss);
    let tile=(vec2f(f32(j%128u),f32(j/128u))+vec2f(rnd(i+51u),rnd(i+93u)))/vec2f(128.,f32(rows));
    let xz=mix(vec2f(-4.,-8.),vec2f(4.,4.),tile);
    let chart=(xz-vec2f(-17,-26))/vec2f(34,33);let grid=CHARTS[0];
    let idx=chart_index(grid,chart);let uv=fract(chart*vec2f(grid.yz));let foot=patch_surface(idx,uv);
    let area=96./(128.*f32(rows)*max(.28,foot.n.y));
    if !moss {return litter_site(idx,uv,i,false,area);}
    var empty:Patch;let cover=soil_cover(foot.p,foot.n);
    if rnd(i+17u)>=140.*area*cover*cover*.93 {return empty;}
    let proto=24u+hash_u(i)%16u;
    return dress(idx,uv,i,proto,vec3f(.63+.78*rnd(i+33u)),MOSS);
}
fn rock_litter(i:u32)->Patch {
    let j=i-ROCK_LITTER;let rock=j/2048u;let grid=rock_grid(rock);
    let cell=j%2048u;let chart=(vec2f(f32(cell%64u),f32(cell/64u))+vec2f(rnd(i+9u),rnd(i+27u)))/vec2f(64,32);
    let idx=chart_index(grid,chart);let m=Patches[idx];
    let area=.5*(length(cross(m.p[1].xyz-m.p[0].xyz,m.p[2].xyz-m.p[0].xyz))+
                 length(cross(m.p[2].xyz-m.p[0].xyz,m.p[3].xyz-m.p[0].xyz)));
    return litter_site(idx,fract(chart*vec2f(grid.yz)),i,true,max(1e-8,area*f32(grid.y*grid.z)/2048.));
}
fn face_colony(i:u32)->Patch {
    var empty:Patch;if rnd(i+177u)>.28 {return empty;}
    let j=i-FACE_MOSS;let left=j<720u;
    let center=select(vec2f(.267,.566),vec2f(.385,.552),left);
    let radii=select(vec2f(.039,.035),vec2f(.019,.038),left);
    let a=TURN*rnd(i+83u);let delta=circle(a)*sqrt(rnd(i+49u));
    let chart=center+radii*delta*(.95+.13*sin(5.*a));
    let grid=CHARTS[1];let size=(.82+.70*rnd(i+71u))*(.63+.60*face_mat(chart));
    return dress(chart_index(grid,chart),fract(chart*vec2f(grid.yz)),i,24u+hash_u(i)%16u,vec3f(size),MOSS);
}
fn timber_site(i:u32)->Patch {
    let j=i-TIMBER;let snag_site=j<1024u;var grid=CHARTS[5];
    if !snag_site {
        // Uniformly visit the same eight trees irrespective of their chart sizes.
        let slot=(j/256u)%8u;
        if slot<2u {grid=organ_grid(CHARTS[6],slot);}
        else {grid=organ_grid(CHARTS[7],slot-2u);}
    }
    let chart=vec2f(rnd(i+19u),rnd(i+37u)*select(.51,.667,snag_site));
    let idx=chart_index(grid,chart);let uv=fract(chart*vec2f(grid.yz));let foot=patch_surface(idx,uv);
    var empty:Patch;if mat_id(foot.tag)!=CEDAR || abs(foot.n.y)>.72 {return empty;}
    let size=.44+1.06*rnd(i+7u);
    if rnd(i+79u)<.64 {
        if soil_cover(foot.p,UP)*exp(-max(0.,foot.p.y-terrain(foot.p.xz))*.91)<rnd(i) {return empty;}
        return dress(idx,uv,i,24u+hash_u(i)%16u,vec3f(size),MOSS);
    }
    let side=normalize(cross(UP,foot.n));let axis=cross(foot.n,side);
    let splinter=snag_site && chart.y>.42;
    var p=instance(foot.p-.001*foot.n,side,axis,foot.n,vec3f(.4+.93*rnd(i+73u),size*select(1.,.52,splinter),size),RIBBON,HEART,i);
    p.p[0].w=f32(idx);p.n[2].w=pack_uv(uv);return p;
}
fn wake_site(i:u32)->Patch {
    var empty:Patch;let j=i-WAKE;let rock=j/48u;let r=rock_shape(rock);
    let water_y=creek_wave(r.xz).x;
    if abs(r.y-water_y)>.90*r.w {return empty;}
    let u=(f32(j%48u)+rnd(i+19u))/48.;
    let grid=rock_grid(rock);
    var lo=.001;var hi=.999;var foot:Vertex;
    for(var k=0u;k<8u;k++){
        let t=(lo+hi)*.5;let chart=vec2f(u,t);
        foot=patch_surface(chart_index(grid,chart),fract(chart*vec2f(grid.yz)));
        if foot.p.y<creek_wave(foot.p.xz).x {lo=t;}else{hi=t;}
    }
    if abs(foot.p.y-creek_wave(foot.p.xz).x)>.025 {return empty;}
    let outward=normalize(foot.p.xz-r.xz);
    let xz=foot.p.xz+outward*(.007+.062*rnd(i+31u));
    let water=CHARTS[12];let chart=bed_chart(xz);
    if any(chart<=vec2f(0)) || any(chart>=vec2f(1)) {return empty;}
    return dress(chart_index(water,chart),fract(chart*vec2f(water.yz)),i,BUBBLES,vec3f(.56+.89*rnd(i+63u)),TURF);
}
fn bake_plant(i:u32){
    var p:Patch;
    if i<MOSS_START {p=spray_site(i-MACRO);}
    else if i<BANK_MOSS {p=moss_site(i-MOSS_START);}
    else if i<ROCK_LITTER {p=floor_site(i,i<BANK_LITTER);}
    else if i<FACE_MOSS {p=rock_litter(i);}
    else if i<TIMBER {p=face_colony(i);}
    else if i<WAKE {p=timber_site(i);}
    else if i<DRESSED_END {p=wake_site(i);}
    p.n[3].w=-1.;Patches[i]=p;
}
@compute @workgroup_size(64) fn populate(@builtin(global_invocation_id) g:vec3u){
    if Patches[g.x].n[3].w<0. {return;}
    for(var i=g.x;i<MACRO;i+=16384u){bake_surface(i);}
}
@compute @workgroup_size(64) fn plants(@builtin(global_invocation_id) g:vec3u){
    if Patches[MACRO+g.x].n[3].w<0. {return;}
    for(var i=MACRO+g.x;i<CAPACITY;i+=16384u){bake_plant(i);}
}
