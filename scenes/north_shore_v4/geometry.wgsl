{{CANOPY}}
{{WATER}}
{{SITE}}
{{GEOMETRY}}
{{TYPES}}
{{WELD}}
{{CARDS}}
{{SPRIGS}}
{{SHRUBS}}
struct Growth {p:vec4f,topology:vec4f}
struct Pipe {axis:vec4f,seam:vec4f,fork:vec4f}
@group(1) @binding(0) var<storage,read> Roots:array<vec4f>;
@group(1) @binding(1) var<storage,read> Habitat:array<EcoCell>;
@group(1) @binding(2) var<storage,read> TreeNodes:array<Growth>;
@group(1) @binding(3) var<storage,read> Pipes:array<Pipe>;
@group(1) @binding(4) var<storage,read_write> Patches:array<Patch>;
@group(1) @binding(6) var<storage,read> RockSites:array<u32>;
@group(1) @binding(5) var<storage,read_write> Prototypes:array<ProtoVertex>;
{{GROWTH}}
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
// Each cane consists of 24 bole patches and eight 58-patch lateral sprays.
const SHRUB_COUNT=64u*488u;
fn shrub_patch(i:u32,c:vec2f)->Vertex {
    let id=i/488u;let local=i%488u;var fork=0u;var organ=0u;var uv=patch_uv(local,4,6,c);
    if local>=24u {
        let arm=(local-24u)%58u;fork=1u+(local-24u)/58u;uv=patch_uv(arm,4,4,c);
        if arm>=16u {organ=1u+(arm-16u)/6u;uv=patch_uv(arm-16u,2,3,c);}
    }
    let p={{SHRUB}}(cane(id),fork,organ,uv);
    return vertex(p.p,p.normal,uv,select(BARK,SPRAY,organ!=0u),4096u+id*64u+fork*7u+organ);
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
    let depth=.056+.19*rnd(id+101u)+.048*sin(z*3.);
    let y=max(terrain(vec2f(x,z))-.017,creek_wave(vec2f(x,z)).x-depth);
    return vertex(vec3f(x+q.x,y+peb.y,z+q.y),vec3f(nn.x,n.y/scale.y,nn.y),uv,STONE,2048u+id);
}
fn pipe_end(i:u32)->BranchEnd {
    let a=Pipes[i];return BranchEnd(TreeNodes[i].p.xyz,a.axis.w,a.axis.xyz,a.seam.w,a.seam.xyz,a.fork.w);
}
fn crown(i:u32,c:vec2f)->Vertex {
    let node=1u+i/16u;let fork=TreeNodes[node].topology;
    if fork.y==0. {return blank(c);}
    let a=pipe_end(u32(fork.x));let b=pipe_end(node);let uv=patch_uv(i,8,2,c);
    let w=branch_surface(a,b,Pipes[u32(fork.x)].fork.x!=f32(node),uv,1.);
    let center=mix(a.center,b.center,uv.y);let taper=select(1.,mix(1.,.075,uv.y),Pipes[node].fork.z==0.);
    let p=vec3f(-2.46,.28,-5.6)+center+(w.p-center)*taper;
    return vertex(p,normalize(w.p-center+vec3f(.00001,0,0)),vec2f(w.bark_uv.x,fract(.125*w.bark_uv.y)),CEDAR,333u);
}
fn sword(id:u32)->Frond {
    let root=fern_root(id/12u);let age=frond_age(id);
    let a=f32(id%12u)*2.399963+TURN*rnd(id/12u+17u);
    var dir=vec3f(cos(a),0,sin(a));
    if id/12u==3u {
        let radial=normalize(vec3f(root.x-SHRINE.x,0,root.z-SHRINE.z));
        dir=normalize(dir-radial*1.62*min(0.,dot(dir,radial)));
    }
    let span=root.w*(.82+.51*rnd(id+99u));
    let side=normalize(cross(UP,dir)+UP*(rnd(id+311u)-.5)*.80);
    return Frond(root.xyz,.24*span,span*(dir*(.34+.61*age)+UP*(.75-.55*age)),.153*span,side,age);
}
fn sword_blade(i:u32,c:vec2f)->Vertex {
    let blade=i/8u;let uv=patch_uv(i,2,4,c);let id=blade/36u;
    let shape=vec2f(.5+.52*(uv.x-.5),uv.y);
    let v=frond_card(sword(id),1u+blade%36u,18u,false,shape,UP,.25);
    return vertex(v.p,v.normal,uv,FERN,1000u+blade);

}
fn bole_point(tree:u32,uv:vec2f)->vec3f {
    // Closely spaced basal rings resolve the short buttresses without
    // stretching their outermost tips halfway up the first internode.
    let t=uv.y*(.21+.79*uv.y);let axis=trunk_axis(tree,t);
    let v=trunk(tree,vec2f(uv.x,t));let r=stand(tree);
    let flare={{FLARE}}(max(0.,v.p.y-r.y),uv.x,r.w);
    return axis+(v.p-axis)*mix(1.,flare,.16);
}
fn bole(tree:u32,uv:vec2f)->Vertex {
    let p=bole_point(tree,uv);
    let du=bole_point(tree,uv+vec2f(.001,0))-bole_point(tree,uv-vec2f(.001,0));
    let dv=bole_point(tree,uv+vec2f(0,.001))-bole_point(tree,uv-vec2f(0,.001));
    return vertex(p,cross(dv,du),uv,select(BARK,CEDAR,cedar_species(tree)),tree);
}
fn v4_vertex(q:u32,c:vec2f)->Vertex {
    if q<65536u {
        if q>=20544u && q<25104u {
            let i=q-20544u;let tree=1u+i/48u;
            if tree<=8u {return blank(c);}
            return bole(tree,patch_uv(i,8,6,c));
        }
        if q>=25104u && q<33168u {
            let i=q-25104u;let id=i/12u;let uv=patch_uv(i,4,3,c);let b=limb(id,0.);
            if id/7u==0u {return blank(c);}
            if uv.y<=.334 {
                let e=limb(id,1./3.);let ax=normalize(limb(id,.343).xyz-e.xyz);
                let seam=normalize(cross(ax,UP));let root=stand(id/7u);
                let base=BranchEnd(b.xyz,root.w*.85,UP,b.y,vec3f(1,0,0),0.);
                let end=BranchEnd(e.xyz,e.w,ax,b.y+distance(b.xyz,e.xyz),seam,-.03);
                let weld=branch_surface(base,end,true,vec2f(uv.x,uv.y*3.),1.);
                // Match the inherited child's circumferential frame at the join.
                let normal=normalize(seam*cos(TURN*uv.x)+cross(ax,seam)*sin(TURN*uv.x));
                return vertex(weld.p,normal,uv,CEDAR,id/7u);
            }
        }
        // The earlier model used wide hanging curtains and an oversized fern
        // growing from the firebox. Limit epiphytes to thin, isolated strands.
        if q>=48528u && q<54072u {
            let close=q-48528u;
            if close<2688u {return bole(1u+close/336u,patch_uv(close,24,14,c));}
            if q%18u>1u {return blank(c);}
            let i=q-48528u;var uv=patch_uv(i,1,2,c);uv.x=.5+(uv.x-.5)*.20;
            return curtain(i/2u,uv);
        }
        if q>=54072u && q<54840u {
            var v=grow_vertex(q,c);v.p.y-=.026;return v;
        }
        if q>=43920u && q<44280u {
            let i=q-43920u;let id=i/6u;let uv=patch_uv(i,1,6,c);
            if id/12u==4u {return blank(c);}
            let stalk=frond_card(sword(id),0u,14u,false,uv,UP,.25);
            return vertex(stalk.p,stalk.normal,uv,FERN,id);
        }
        if q>=54840u && q<59448u {return sword_blade(q-54840u,c);}
        if q>=64952u && q<65312u {return blank(c);}
        return grow_vertex(q,c);
    }
    var i=q-65536u;
    if i<SHRUB_COUNT {return shrub_patch(i,c);} i-=SHRUB_COUNT;
    if i<34560u {return pebble(i,c);} i-=34560u;
    if i<383u*16u {return crown(i,c);} i-=383u*16u;
    if i<9216u {return sword_blade(4608u+i,c);} i-=9216u;
    if i<768u {
        let node=i/2u;let g=TreeNodes[node];if g.topology.y==0. || Pipes[node].fork.z>0. {return blank(c);}
        let uv=patch_uv(i,1,2,c);let axis=normalize(g.p.xyz-TreeNodes[u32(g.topology.x)].p.xyz);
        let side=normalize(cross(axis,vec3f(.02,1,.02)));
        let p=vec3f(-2.46,.28,-5.6)+g.p.xyz+axis*uv.y*.62+side*(uv.x-.5)*.51-UP*.21*uv.y*uv.y;
        return vertex(p,normalize(cross(side,axis)),uv,FAN,node+10360u);
    }
    return blank(c);
}
fn scatter_site(i:u32)->Patch {
    // Each acceleration block covers one small azimuth/latitude sector.
    // Jitter across the whole sector, including the edge of the moss skirt.
    let group=i/64u;let j=i%64u;
    var lower=0u;var upper=112u;
    while lower+1u<upper {
        let mid=(lower+upper)/2u;
        if u32(RockSites[mid])<=group {lower=mid;}else{upper=mid;}
    }
    let rock=lower;let sector=group-u32(RockSites[rock]);
    let count=max(1u,u32(RockSites[rock+1u])-u32(RockSites[rock]));
    let columns=max(1u,u32(sqrt(f32(count)*3.3)));let rows=(count+columns-1u)/columns;
    let u=(f32(sector%columns)+(f32(j%8u)+rnd(i+19u))/8.)/f32(columns);
    let t=(f32(sector/columns)+(f32(j/8u)+rnd(i+91u))/8.)/f32(rows);
    let edge=.26+.13*sin(TURN*u*3.+f32(rock))+.085*sin(TURN*u*7.+f32(rock));
    let chart=vec2f(fract(u),.5+asin(clamp(mix(edge,.9997,t),.01,.9997))/PI);
    let grid=select(vec2u(48,18),vec2u(12,8),rock>=8u);
    let coord=chart*vec2f(grid);let cell=min(vec2u(coord),grid-1u);
    let base=select(3072u+864u*rock,9984u+96u*(rock-8u),rock>=8u);
    let mesh=Patches[base+cell.y*grid.x+cell.x];let uv=fract(coord);
    // Use the same diagonal as raster and transport: a curved analytic
    // support can otherwise leave millimetre-scale plants in mid-air.
    let tri=select(1u,2u,uv.y>uv.x);
    let bary=select(vec3f(1.-uv.x,uv.x-uv.y,uv.y),vec3f(1.-uv.y,uv.x,uv.y-uv.x),tri==2u);
    let pt=bary.x*mesh.p[0].xyz+bary.y*mesh.p[tri].xyz+bary.z*mesh.p[tri+1u].xyz;
    let normal=normalize(bary.x*mesh.n[0].xyz+bary.y*mesh.n[tri].xyz+bary.z*mesh.n[tri+1u].xyz);
    let id=hash_u(i+71u);let angle=TURN*rnd(i+726u);
    let size=(.008+.013*rnd(id))*(.73+.49*grain3(pt*12.));
    let x=normalize(cross(normal,select(UP,vec3f(1,0,0),abs(normal.y)>.86)));
    let side=x*cos(angle)+cross(normal,x)*sin(angle);
    var p:Patch;
    p.p[0]=vec4f(pt-normal*.0006,size);p.p[1]=vec4f(side,f32(base+cell.y*grid.x+cell.x));
    p.p[2]=vec4f(normal,pack_uv(uv));p.p[3]=vec4f(cross(side,normal),0);
    p.n[0]=vec4f(normal,tag(MOSS,(id%128u)+128u*(i%4096u)));
    return p;
}
@compute @workgroup_size(64) fn moss(@builtin(global_invocation_id) gid:vec3u) {
    let i=MACRO+gid.x;if Patches[i].n[3].w<0. {return;}
    var shoot=scatter_site(gid.x);shoot.n[3].w=-1.;Patches[i]=shoot;
}
@compute @workgroup_size(64) fn populate(@builtin(global_invocation_id) gid:vec3u) {
    let i=gid.x;
    if Patches[i].n[3].w<0. {return;}
    if i<6144u {
        let second=(i%48u)>=24u;let origin=select(vec3f(0),vec3f(.42,.015,.25),second);
        let v=micro_sprig(origin,UP,.99,select(1.,.69,second),i/48u+select(331u,745u,second),i%24u);
        Prototypes[i]=ProtoVertex(vec4f(v.p,v.tip),vec4f(v.normal,f32(v.form)));
    }
    var p:Patch;
    if i<MACRO {
        for(var j=0u;j<4u;j++){
            let c=array<vec2f,4>(vec2f(0),vec2f(1,0),vec2f(1),vec2f(0,1))[j];
            let v=v4_vertex(i,c);p.p[j]=vec4f(v.p,pack_uv(v.uv));p.n[j]=vec4f(v.n,v.tag);
        }
    }
    p.n[3].w=-1.;Patches[i]=p;
}
