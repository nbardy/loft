{{CANOPY}}
{{WATER}}
{{SITE}}
{{GEOMETRY}}
{{TYPES}}
{{SHRUBS}}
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
fn bole_point(id:u32,uv:vec2f)->vec3f {
    let t=uv.y*(.22+.78*uv.y);let axis=trunk_axis(id,t);
    let v=trunk(id,vec2f(uv.x,t));let a=TURN*uv.x;
    let d=vec3f(cos(a),0,sin(a));let radius=stand(id).w;
    let h=v.p.y;let ring=vec3f(d.x*11.,h*.69,d.z*11.)+vec3f(f32(id)*.43);
    let field=grain3(ring+.91*grain3(ring*.34));
    let fibre=grain3(ring*vec3f(2.8,1.35,2.8)+2.1);
    let relief=.10*(field-.50)-.020*(1.-smoothstep(.012,.085,abs(fibre-.50)));
    return axis+(v.p-axis)*mix(1.,{{FLARE}}(h-stand(id).y,uv.x,radius),.16)
        +d*relief*min(1.,radius/.28)*(1.-.72*t);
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
fn water_site(uv:vec2f)->vec3f {
    let z=mix(-19.,6.5,uv.y);let x=creek(z)+(uv.x-.5)*5.3;
    return vec3f(x,creek_wave(vec2f(x,z)).x,z);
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
    case 1u,2u: {return boulder(id+select(0u,8u,kind==2u),uv);}
    case 3u: {
        let v=snag(uv,uv.y>.7);let p=v.p+v.n*.019*(grain3(v.p*vec3f(34,2.7,34))-.5);
        return Vertex(p,v.n,uv,v.tag);
    }
    case 4u,5u: {
        let tree=id+select(1u,9u,kind==5u);
        return vertex(bole_point(tree,uv),cross(bole_point(tree,uv+dv)-bole_point(tree,uv-dv),
            bole_point(tree,uv+du)-bole_point(tree,uv-du)),uv,select(BARK,CEDAR,cedar_species(tree)),tree);
    }
    case 6u: {if id<7u {return blank(uv);} return branch(id,uv);}
    case 7u: {
        let p=stone_point(id,uv);
        let n=cross(stone_point(id,uv+dv)-stone_point(id,uv-dv),stone_point(id,uv+du)-stone_point(id,uv-du));
        return vertex(p,n,uv,select(CARVED,BRONZE,id==7u),id);
    }
    case 8u: {return pebble(cell,c);}
    case 9u: {return vertex(water_site(uv),UP,uv,WATER,0u);}
    case 10u: {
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
    case 11u: {let p=shrub_surface(cane(id),0u,0u,uv);return vertex(p.p,p.normal,uv,BARK,id+4096u);}
    case 12u: {return grow_vertex(65312u+cell,c);}
    default: {
        let v=trunk(8u+id,uv);return Vertex(v.p+vec3f(-.8,0,-26.),v.n,uv,v.tag);
    }}
}
fn bake_surface(i:u32){
    var p:Patch;
    if i<CHARTS[14].x {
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
    let grid=CHARTS[1];let first=grid.x+grid.y*grid.z*rock;var level=-100.;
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
fn spray_site(i:u32)->Patch {
    var origin=vec3f(0);var along=vec3f(0,0,1);var side=vec3f(1,0,0);var scale=vec3f(1.);
    var family=0u;var organ=i;
    if i<5376u {
        let a=twig(i,vec2f(.5,0));let b=twig(i,vec2f(.5,1));let r=twig(i,vec2f(1.,0));
        if distance(a.p,b.p)<.03 {var dead:Patch;return dead;}
        origin=a.p;let delta=b.p-a.p;
        let horizontal=length(delta.xz);let length_m=max(.1,length(delta));
        family=u32(mat_id(a.tag)==SPRAY);
        // Pitch the whole spray, then let its axis bend down under its own weight.
        along=normalize(delta+UP*(.27*length_m));
        side=normalize(r.p-a.p-along*dot(r.p-a.p,along));
        // The inherited twig chart points left on some limbs. Gravity remains world-down.
        if dot(cross(along,side),UP)<0. {side=-side;}
        scale=vec3f(max(.10,distance(r.p,a.p)*2.),length_m,length_m);
    }else if i<6144u {
        let id=i-5376u;let root=fern_root(id/12u);
        if id/12u==4u {var dead:Patch;return dead;}
        let a=f32(id%12u)*2.399963+TURN*rnd(id/12u+17u);let age=frond_age(id);
        var dir=vec3f(cos(a),0,sin(a));
        if id/12u==3u {
            let outward=normalize(vec3f(root.x-SHRINE.x,0,root.z-SHRINE.z));
            dir=normalize(dir-outward*1.95*min(0.,dot(dir,outward)));
        }
        let span=root.w*(.79+.41*rnd(id+99u));origin=root.xyz;
        if id<48u {origin=fern_support(origin,array<u32,4>(2,1,3,0)[id/12u]);}
        side=normalize(cross(UP,dir));
        along=normalize(dir*(.39+.64*age)+UP*(.90-.59*age));scale=vec3f(span);family=2u;organ=id;
    }else{
        let k=i-6144u;let arm=shrub_axis(cane(k/8u),1u+k%8u);
        origin=arm.root;along=normalize(arm.heading);side=normalize(cross(UP,along));
        scale=vec3f(arm.leaf_length*3.8,length(arm.heading),length(arm.heading));
        family=1u;organ=4096u+k;
    }
    if i>=5376u+744u && i<6144u {
        let k=i-5376u-744u;let site=k/6u;
        let chart=array<vec2f,4>(vec2f(.38,.71),vec2f(.31,.84),vec2f(.08,.74),vec2f(.53,.90))[site];
        let u=chart+vec2f(.005*rnd(k),.007*rnd(k+17u));let support=boulder(0u,u);
        origin=support.p+.001*support.n;
        let radial=normalize(vec3f(support.n.x,0,support.n.z));
        let a=f32(k%6u)*2.39996+.78*f32(site);
        along=normalize(vec3f(cos(a),.18+.55*rnd(k+19u),sin(a))+.73*radial);
        var span=.19+.20*rnd(k+51u);
        if site==0u || site==1u {
            along=normalize(.79*radial+.53*vec3f(cos(a),-.57-.68*rnd(k+9u),sin(a)));
            span=.32+.18*rnd(k+51u);
        }
        side=normalize(cross(UP,along));scale=vec3f(span);
    }
    return instance(origin,side,normalize(cross(along,side)),along,scale,family*8u+(hash_u(i+61u)%8u),
        array<u32,3>(FAN,SPRAY,FERN)[family],organ);
}
fn rooted_colony(idx:u32,uv:vec2f,i:u32,lamp:bool)->Patch {
    let mesh=Patches[idx];
    let tri=select(1u,2u,uv.y>uv.x);
    let b=select(vec3f(1.-uv.x,uv.x-uv.y,uv.y),vec3f(1.-uv.y,uv.x,uv.y-uv.x),tri==2u);
    let pt=b.x*mesh.p[0].xyz+b.y*mesh.p[tri].xyz+b.z*mesh.p[tri+1u].xyz;
    let n=normalize(b.x*mesh.n[0].xyz+b.y*mesh.n[tri].xyz+b.z*mesh.n[tri+1u].xyz);
    let chart=b.x*unpack_uv(mesh.p[0].w)+b.y*unpack_uv(mesh.p[tri].w)+b.z*unpack_uv(mesh.p[tri+1u].w);
    let v=grain3(pt*4.1+4.);let cover=stone_cover(pt,n,chart,u32(mesh.n[0].w)/16u,lamp);
    var dead:Patch;
    if cover<.12 || rnd(i+179u)>cover*(.44+.53*smoothstep(.26,.65,v)) {return dead;}
    let az=TURN*rnd(i+782u);let x=normalize(cross(n,select(UP,vec3f(1,0,0),abs(n.y)>.9)));
    let side=x*cos(az)+cross(n,x)*sin(az);
    let species=select(3u,4u,rnd(i+73u)<smoothstep(.43,.74,v)*.59);
    let size=(.87+.25*rnd(i+31u))*select(1.,.47,lamp);
    var colony=instance(pt-n*.00045,side,n,cross(side,n),vec3f(size),species*8u+hash_u(i)%8u,MOSS,i);
    colony.p[0].w=f32(idx);colony.n[2].w=pack_uv(uv);return colony;
}
fn moss_site(i:u32)->Patch {
    if i%32u==0u {
        let grid=CHARTS[7];let piece=array<u32,10>(1,2,3,5,9,10,11,11,12,13)[hash_u(i+27u)%10u];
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
    let grid=select(CHARTS[1],CHARTS[2],rock>=8u);
    let coord=chart*vec2f(grid.yz);let cell=min(vec2u(coord),grid.yz-1u);
    let idx=grid.x+grid.y*grid.z*select(rock,rock-8u,rock>=8u)+cell.y*grid.y+cell.x;
    return rooted_colony(idx,fract(coord),i,false);
}
fn bake_plant(i:u32){
    var p:Patch;
    if i<MOSS_START {p=spray_site(i-MACRO);}
    else if i<MOSS_START+MOSS_COUNT {p=moss_site(i-MOSS_START);}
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
