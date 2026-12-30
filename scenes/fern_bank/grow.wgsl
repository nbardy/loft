//@import "../../stdlib/core/frame_uniform.wgsl"
//@import "../../stdlib/domains/bedded_rock.wgsl"
//@import "../../stdlib/noise/bcc_field.wgsl"
//@import "../../stdlib/materials/karst.wgsl"
//@import "../../stdlib/botany/understory.wgsl"
//@import "../../stdlib/botany/stream_orchid.wgsl"
//@import "../../stdlib/botany/epiphytes.wgsl"
//@import "../../stdlib/fauna/river_dace.wgsl"
//@import "site.wgsl"
//@import "valley.wgsl"
//@import "cliffs.wgsl"
//@import "../../stdlib/domains/rock_bridge.wgsl"
//@import "../../stdlib/botany/fan_palm.wgsl"
//@import "riparian.wgsl"
//@import "../../stdlib/botany/maidenhair.wgsl"
//@import "../../stdlib/botany/cuticle.wgsl"
//@import "../../stdlib/botany/river_bamboo.wgsl"
//@import "../../stdlib/botany/ribbon_grass.wgsl"
//@import "../../stdlib/botany/washed_leaf.wgsl"
//@import "../../stdlib/lighting/ripple_focus.wgsl"
//@import "fringe.wgsl"
//@import "banks.wgsl"

@group(1) @binding(1) var<storage,read> Sites:array<Root>;
@group(1) @binding(2) var<storage,read> Terrain:array<Vertex>;
@group(2) @binding(0) var<storage,read_write> OutSites:array<Root>;
@group(2) @binding(1) var<storage,read_write> OutMesh:array<Vertex>;

fn point(p:vec3f,n:vec3f,uv:vec2f,code:u32)->BankVertex {
    return BankVertex(vec4f(p,f32(code)),vec4f(oct(n),uv));
}
fn gone()->BankVertex { return BankVertex(vec4f(0),vec4f(0)); }
fn empty_root()->Root {return Root(vec4f(0),vec4f(0));}
fn plant_code(kind:u32,age:f32,tone:f32)->u32 {
    let t=vec2u(round(clamp(vec2f(age,tone),vec2f(0),vec2f(1))*255.));
    return (kind+1u)*BLADE+t.x*256u+t.y;
}
fn tuft_key(index:u32)->u32 {return seed_of_bank()+index*557u;}
fn stone_corner(i:u32,res:u32,first:u32)->BankVertex {
    let count=36u*res*res;
    let id=first+i/count;
    let s=stone(id);
    let v=bedrock_vertex(i%count,res,s.size,s.key,Controls[0].y);
    if wilderness() && (id==174u || id==177u || id==173u) {
        return living_rock(cut_shoulder(v,id,s),id,s,res);
    }
    if wilderness() && id==6u && bend().x>0. {
        // Rolling abrasion softens the outline of the detached block.
        // Scale each dimensionless radius r to (1-k)r+k. The radial
        // eigenvalue is 1-k, giving the inverse transpose below.
        let q=v.p/s.size;
        let r=length(q);
        let k=.469*bend().x;
        let p=v.p*(1.-k+k/r);
        let n=v.n+(k*dot(v.n,v.p)/((1.-k)*r*r*r))*(q/s.size);
        return living_rock(BedrockVertex(p,normalize(n)),id,s,res);
    }
    return living_rock(v,id,s,res);
}
fn living_rock(v:BedrockVertex,id:u32,s:Stone,res:u32)->BankVertex {
    let m=yaw_matrix(s.yaw);
    let p=s.centre+m*v.p;
    let joint=rock_joint(id,v.p,s);
    let growth=select(saturate(Controls[0].z-2.),0.,bed_load(id));
    let h=growth*karst_habitat(v.p,v.n,s.key,joint,p.y-level(),moisture(p,id));
    // Carry the living mat out to the silhouette. Only bend the normal
    // with frequencies that the submitted grid resolves.
    let area_scale=sqrt(s.size.x*s.size.z);
    let mat=km_band(v.p,v.n,vec3f(8.3,9.4,10.1),s.key+753u,area_scale*1.64/f32(res));
    let pad=h*smoothstep(.064,.43,area_scale);
    let crest=select(.021,.039,wilderness() && id==1u);
    let height=pad*(.012+crest*(1.+mat.value));
    let n=safe_unit(v.n-crest*pad*mat.grad);
    return point(p+m*(v.n*height),m*n,vec2f(h,0),id);
}
fn cliff_vertex(i:u32)->BankVertex {
    if i>=405504u {
        let s=stone(BRIDGE);
        let v=rock_bridge_vertex(i-405504u,s.key);
        let scaled=BedrockVertex(v.p*REVEAL,normalize(v.n/REVEAL));
        // Keep the original branch free of the deformed normal transform.
        if bend().x==0. {return living_rock(scaled,BRIDGE,s,64u);}
        return living_rock(erode_arch(scaled),BRIDGE,s,64u);
    }
    let rear=i>=331776u;
    let id=181u+i/165888u;
    let grid=select(vec2u(144,192),vec2u(128,96),rear);
    let j=(i%165888u)/6u;
    let uv=(vec2f(vec2u(j%grid.x,j/grid.x))+quad(i))/vec2f(grid);
    return living_rock(cliff_node(uv,id),id,stone(id),48u);
}
fn beach_vertex(i:u32)->BankVertex {
    let ij=vec2u((i/6u)%128u,i/768u);
    let grid=vec2f(ij)+quad(i);
    let uv=grid/vec2f(128,160);
    let xz=select(uv*vec2f(10.,12.)-vec2f(5.,8.),floor_node(grid),wilderness());
    let h=.009;
    let dx=shore(xz+vec2f(h,0))-shore(xz-vec2f(h,0));
    let dz=shore(xz+vec2f(0,h))-shore(xz-vec2f(0,h));
    return point(horizontal(xz,shore(xz)),normalize(vec3f(-dx,2.*h,-dz)),vec2f(0),BED);
}

fn rock_site(id:u32,face:u32,uv:vec2f)->Root {
    var start=0u;
    if id>=173u {start=800256u+20736u*(id-173u);}
    else if id>=2u {start=230400u+20736u*(id-2u);}
    // The exposed shoulder spends the remaining 62,208 vertices of
    // the full-precision binding. Keep attachment addressing identical.
    if wilderness() && id>174u {start+=62208u;}
    let res=select(select(24u,HERO_RES,id==1u),48u,id==174u && wilderness());
    let q=saturate(uv)*f32(res);
    let ij=min(vec2u(q),vec2u(res-1u));
    let d=q-vec2f(ij);
    let k=start+6u*(ij.x+res*(ij.y+res*face));
    return anchor(k,d);
}
fn cliff_site(id:u32,uv:vec2f)->Root {
    var start=RIDGE_START+165888u*(id-181u);
    var grid=vec2u(144,192);
    if id==183u {grid=vec2u(128,96);}
    if id==BRIDGE {start=RIDGE_START+405504u;grid=vec2u(96,64);}
    let q=saturate(uv)*vec2f(grid);
    let ij=min(vec2u(q),grid-1u);
    return anchor(start+6u*(ij.x+ij.y*grid.x),q-vec2f(ij));
}
fn anchor(k:u32,d:vec2f)->Root {
    let a=Terrain[k];
    let b=Terrain[k+select(1u,5u,d.y>d.x)];
    let c=Terrain[k+2u];
    return on_triangle(a,b,c,d);
}
fn on_triangle(a:Vertex,b:Vertex,c:Vertex,d:vec2f)->Root {
    let w=vec3f(1.-max(d.x,d.y),abs(d.y-d.x),min(d.x,d.y));
    let p=position(a)*w.x+position(b)*w.y+position(c)*w.z;
    let n=normal_of(a)*w.x+normal_of(b)*w.y+normal_of(c)*w.z;
    let cover=dot(w,vec3f(unpack2x16unorm(a.chart).x,unpack2x16unorm(b.chart).x,unpack2x16unorm(c.chart).x));
    return Root(vec4f(p,1.),vec4f(safe_unit(n),saturate(cover)));
}
fn fern_site(index:u32)->Root {
    if Controls[0].w<1.5 || studio()==1u {return empty_root();}
    if wilderness() {return river_fern(index);}
    if studio()>=2u {
        if index!=0u {return empty_root();}
        return Root(vec4f(0.,0.,0.,.92),vec4f(UP,1.));
    }
    let ids=array<u32,8>(1u,1u,1u,2u,4u,5u,6u,9u);
    let uv=array<vec2f,8>(vec2f(.24,.64),vec2f(.13,.27),vec2f(.818,.93),
        vec2f(.32,.39),vec2f(.41,.74),vec2f(.22,.65),vec2f(.65,.17),vec2f(.68,.92));
    let sizes=array<f32,8>(.761,.51,.28,.418,.45,.942,1.1,.89);
    var site=rock_site(ids[index],0u,uv[index]);
    site.pos.w=sizes[index];
    return site;
}
fn moss_site(index:u32,k:u32)->Root {
    if Controls[0].w<.5 || Controls[0].z<2.5 || (!wilderness() && studio()>=2u) {return empty_root();}
    let id=select(1u,2u+(index%8u),index>=4104u);
    if studio()==1u && id!=1u {return empty_root();}
    let face=select(0u,1u+u32(rand(k+61u)*4.),rand(k+7u)>.53);
    let uv=vec2f(rand(k+1u),rand(k+2u));
    var r=rock_site(id,face,uv);
    // Acceptance × projected area follows H, with shorter shoots at
    // colony margins. Size and coverage share one triangle-interpolated H.
    let probability=sqrt(r.axis.w);
    if rand(k+3u)>=probability {return empty_root();}
    r.pos.w=(.012+.024*rand(k+19u))*sqrt(probability);
    return r;
}
fn root_site(i:u32)->Root {
    if studio()==4u {return empty_root();}
    if i>=FIRST_FAN {
        if !wilderness() {return empty_root();}
        if i>=DEPOSITS && i<DEPOSITS+192u {
            let s=stone(clast_id(i-DEPOSITS));
            return Root(vec4f(s.centre,s.yaw),vec4f(s.size,on_bar(s.centre.xz)));
        }
        return slope_site(i,tuft_key(i));
    }
    if i>=7360u {return fibre_site(i-7360u,tuft_key(i));}
    if i<8u {return fern_site(i);}
    if wilderness() && i>=8u+NEAR_MOSS && i<6152u {return hillside(i-8u-NEAR_MOSS,tuft_key(i));}
    if i<6152u {return moss_site(i,tuft_key(i));}
    if !outdoors() || Controls[0].w<2.5 {return empty_root();}
    if i<7016u {return twig_site(i-6152u,tuft_key(i));}
    if Controls[0].w<3.5 {return empty_root();}
    if i<7208u {return canopy_site(i-7016u,tuft_key(i));}
    if i<7336u {return vine_site(i-7208u,tuft_key(i));}
    return empty_root();
}
@compute @workgroup_size(64) fn plant_sites(@builtin(global_invocation_id) g:vec3u) {
    if Controls[6].x!=0. {OutSites[g.x]=root_site(g.x);}
}

fn understory(i:u32,moss:bool)->BankVertex {
    let count=select(US_FERN_VERTICES,US_BRYOPHYTE_VERTICES,moss);
    let index=select(0u,8u,moss)+i/count;
    let r=Sites[index];
    if r.pos.w<=0. {return gone();}
    var v:UnderstoryVertex;
    if moss {
        v=bryophyte_vertex(i%count,tuft_key(index),r.pos.xyz,r.axis.xyz,r.pos.w,clock_s());
    } else {
        if studio()==3u && (i/5184u)!=6u {return gone();}
        v=fern_vertex(i%count,tuft_key(index),r.pos.xyz,r.axis.xyz,r.pos.w,clock_s());
    }
    return point(v.p,v.n,v.uv,plant_code(u32(v.kind),v.age,v.tone));
}

// The trees fork into seven primary boughs per trunk. Each bough bears
// seven smaller shoots. Their attachment follows the piecewise linear
// stem centreline, even when curvature is high.
struct Branch { base:vec3f, chord:vec3f, bend:vec3f, radius:f32 }
fn branch_axis(b:Branch,t:f32)->vec3f {return b.base+t*(b.chord+(1.-t)*b.bend);}
fn branch_at(b:Branch,t:f32)->vec3f {
    let a=floor(t*8.)*.125;
    return mix(branch_axis(b,a),branch_axis(b,a+.125),8.*(t-a));
}
fn trunk(id:u32)->Branch {
    let k=tuft_key(id+92u);
    let side=select(-1.,1.,id%2u==0u);
    if wilderness() {
        let tree=riparian_tree(id,k,side);
        if bend().x>0. && side>0. {return move_root(id,tree,bend().x);}
        return tree;
    }
    let x=side*(1.57+1.99*rand(k));
    let z=.22-4.12*rand(k+1u);
    let xz=vec2f(x,z);
    let r=.058+.161*rand(k+8u);
    let foot=horizontal(xz,shore(xz)-.44);
    let tilt=vec2f(-side*(.247+rand(k+2u)),rand(k+3u)-.5);
    return Branch(foot,horizontal(tilt,3.14+2.26*rand(k+7u)),
        horizontal(polar(rand(k+4u)*TURN)*.78,.07),r);
}
fn limb(id:u32)->Branch {
    let tree=trunk(id/7u);
    let k=tuft_key(id+211u);
    let station=f32(id%7u)+rand(k);
    let t=select(station*.095+.246,station*.081+.398,wilderness());
    let root=branch_at(tree,t);
    if wilderness() && id==14u {
        return Branch(root,vec3f(-2.22,-.23,.739),vec3f(-.73,-1.941,-.426),.046);
    }
    if wilderness() && id==22u {
        return Branch(root,vec3f(.791,1.074,1.377),vec3f(.43,-.17,.891),.052);
    }
    let yaw=f32(id)*2.39996323+rand(k+9u)*.6;
    let horizontal_axis=polar(yaw)*(.72+rand(k+4u)*.91);
    let rise=.166+.682*rand(k+15u);
    let span=select(1.,1.139,wilderness());
    return Branch(root,span*horizontal(horizontal_axis,rise),span*horizontal(.54*polar(yaw+1.76),-.72),
        tree.radius*(.12+.19*rand(k+1u)));
}
fn tube_position(b:Branch,t:f32,q:f32,w:f32)->BankVertex {
    let z=safe_unit(b.chord+b.bend*(1.-2.*t));
    let guide=select(UP,vec3f(0.,0.,1.),abs(normalize(b.chord).y)>.77);
    let x=safe_unit(cross(guide,z));
    let axis=polar(TURN*fract(q));
    let n=x*axis.x+cross(z,x)*axis.y;
    let r=b.radius*(1.-t*w);
    let code=select(TIMBER,trunk_code(b.radius,length(b.chord)),wilderness() && b.radius>.018);
    return point(branch_axis(b,t)+n*r,n,vec2f(q,t),code);
}
fn branch_vertex(i:u32)->BankVertex {
    let id=i/384u;
    let j=i%384u/6u;
    let uv=(vec2f(f32(j%8u),f32(j/8u))+quad(i))*.125;
    if id<16u {return tube_position(trunk(id),uv.y,uv.x,.68);}
    return tube_position(limb(id-16u),uv.y,uv.x,.91);
}

fn twig_site(id:u32,k:u32)->Root {
    if id<80u {
        if wilderness() {return stream_shoot(id,k);}
        // Little wood sorrel at the seam between soil and boulder.
        if id<30u {
            var r=rock_site(1u,0u,vec2f(.68,.48)+.18*vec2f(rand(k)-.5,rand(k+1u)-.5));
            r.pos.w=.047+.102*rand(k+6u);
            return r;
        }
        let xz=vec2f(.66,.26)+vec2f(.079,.618)*rand(k)+vec2f(.55,.05)*(rand(k+10u)-.5);
        let y=shore(xz);
        if y<level()+.01 {return empty_root();}
        return Root(vec4f(horizontal(xz,y-.009),.11+.17*rand(k+4u)),vec4f(UP,.5));
    }
    let parent=limb((id-80u)/7u);
    let t=.216+.78*(f32((id-80u)%7u)+rand(k))/7.;
    let az=TURN*rand(k+17u);
    let dir=normalize(parent.chord*.47+horizontal(polar(az),.96*rand(k+2u)-.24));
    let end=branch_at(parent,t);
    return Root(vec4f(end,(.21+.52*rand(k+7u))*select(1.,1.201,wilderness())),vec4f(dir,rand(k+3u)));
}
fn twig(id:u32,r:Root,k:u32)->Branch {
    let small_shoot=id<80u;
    let axis=horizontal(polar(TURN*rand(k+32u)),0.);
    let v=r.axis.xyz+select(axis*.49,axis*.32,small_shoot);
    let g=select(.64,-.15,small_shoot);
    return Branch(r.pos.xyz,r.pos.w*normalize(v),r.pos.w*(g*UP+.46*axis),r.pos.w*select(.009,.011,small_shoot));
}
fn twig_vertex(i:u32)->BankVertex {
    let id=i/144u;
    let r=Sites[6152u+id];
    if r.pos.w==0. {return gone();}
    let b=twig(id,r,tuft_key(6152u+id));
    let j=i%144u/6u;
    let uv=(vec2f(f32(j%3u),f32(j/3u))+quad(i))/vec2f(3,8);
    return tube_position(b,uv.y,uv.x,.9);
}

fn leaf_vertex(i:u32)->BankVertex {
    let id=i/576u;
    let r=Sites[6152u+id];
    if r.pos.w==0. {return gone();}
    let k=tuft_key(6152u+id);
    let j=i%576u/72u;
    let w=k+301u*j;
    let shoot=twig(id,r,k);
    let micro=id<80u;
    let flower=micro && !wilderness() && id%11u==2u;
    if micro && j>=select(3u,5u,flower) {return gone();}
    let axis=select((f32(j)+.53)*.119+rand(w+16u)*.051,1.,micro);
    let root=branch_at(shoot,axis);
    let sign=select(1.,-1.,j%2u==0u);
    let side=f32(j)*TURN/select(3.,5.,flower);
    let angle=select(.746*sign+.43*(rand(w)-.5),side+TURN*rand(k+58u),micro);
    let along=atan2(shoot.chord.z,shoot.chord.x)+angle;
    let h=horizontal(polar(along),0.);
    let across=cross(UP,h);
    let tilt=mix(-.53,.59,rand(w+5u))+select(0.,.25,micro);
    let tip=normalize(h+UP*tilt);
    let mid=normalize(cross(tip,across));
    let bank=(rand(w+2u)-.5)*1.53;
    let x=across*cos(bank)+mid*sin(bank);
    let up=cross(tip,x);
    let overhead=wilderness() && (id-80u)/7u==14u;
    let length_m=select((.096+.121*rand(w+8u))*select(1.,select(1.081,2.371,overhead),wilderness()),
                        r.pos.w*(.199+.211*rand(w+8u)),micro);
    let ij=i%72u/6u;
    let uv=(vec2f(f32(ij%2u),f32(ij/2u))+quad(i))/vec2f(2,6);
    let t=uv.y;
    let u=uv.x*2.-1.;
    let ratio=select(.218+.16*rand(w+7u),.524,micro)*select(1.,.751,overhead);
    let width=length_m*ratio*pow(max(0.,4.*t*(1.-t)),.73)*(.81+.22*sign*(t-.5));
    let curl=.71+rand(w+6u)*.58;
    let droop=select(.0,.267*length_m*t*t,overhead);
    let gust=.064*sin(clock_s()*1.9+r.pos.z+1.2*r.pos.x+rand(w)*2.);
    let p=root+length_m*(t*tip+(curl*t*(1.-t)*.44+gust*t*t)*up)+width*(x*u-up*abs(u)*.29)-UP*droop;
    let n=normalize(up+u*x*.39-tip*(curl*(1.-2.*t)*.44+2.*gust*t));
    return point(p,n,uv,plant_code(select(4u,5u,flower),rand(w+5u),rand(k+10u)));
}

fn terrain_vertex(i:u32)->BankVertex {
    let which=studio();
    if which==4u {
        if i>=6u {return gone();}
        let uv=quad(i);
        return point(vec3f((uv-.5)*3.,0.),vec3f(0,0,1),uv,SECTION);
    }
    if (which>=2u && !wilderness()) || (which==1u && i>=230400u) {return gone();}
    if i<230400u {return stone_corner(i,80u,1u);}
    if i<396288u {return stone_corner(i-230400u,24u,2u);}
    if i<562176u {return stone_corner(i-396288u,12u,10u);}
    if i<677376u {return stone_corner(i-562176u,5u,42u);}
    if i<800256u {return beach_vertex(i-677376u);}
    if wilderness() && i>=820992u {
        if i<903936u {return stone_corner(i-820992u,48u,174u);}
        return stone_corner(i-903936u,24u,175u);
    }
    if i>=966144u {return gone();}
    return stone_corner(i-800256u,24u,173u);
}
fn plant_vertex(i:u32)->BankVertex {
    if i<1297920u {return understory(i-800256u,false);}
    if i<2846208u {
        let j=i-1297920u;
        if !wilderness() || j<NEAR_MOSS*252u {return understory(j,true);}
        let distant=j-NEAR_MOSS*252u;
        if distant<SLOPE_FERNS*SHORT_CROWN {return slope_fern(distant);}
        return palms(distant-SLOPE_FERNS*SHORT_CROWN);
    }
    if i>=4475904u {return fibres(i-4475904u);}
    if !outdoors() || Controls[0].w<2.5 {return gone();}
    if i<3343872u {return leaf_vertex(i-2846208u);}
    if i<3468288u {return twig_vertex(i-3343872u);}
    if i<3517440u {return branch_vertex(i-3468288u);}
    if Controls[0].w<3.5 {return gone();}
    if i<4180992u {return canopy_vertex(i-3517440u);}
    return vine(i-4180992u,7208u);
}
@compute @workgroup_size(64) fn rocks(@builtin(global_invocation_id) g:vec3u){
    if Controls[6].x==0. {return;}
    if g.x<ROCK_END {OutMesh[g.x]=pack_vertex(terrain_vertex(g.x));}
    else if wilderness() {
        OutMesh[RIDGE_START+(g.x-ROCK_END)]=pack_vertex(cliff_vertex(g.x-ROCK_END));
    }
}
@compute @workgroup_size(128) fn surface_mesh(@builtin(global_invocation_id) g:vec3u){
    if Controls[6].x==0. {return;}
    let i=ROCK_END+g.x;
    // The wide shot trades half of the millimetre shoots for cliffs.
    // Roots were planted on those triangles in the preceding pass.
    if wilderness() && i>=RIDGE_START && i<RIDGE_START+RIDGE_LENGTH {return;}
    OutMesh[i]=pack_vertex(plant_vertex(800256u+g.x));
}

fn canopy_site(index:u32,k:u32)->Root {
    if wilderness() {return ledge_plants(index,k);}
    let uv=vec2f(rand(k),rand(k+5u));
    var id=173u+index%8u;
    var size=.41+1.08*rand(k+114u);
    var face=select(1u,0u,uv.y>.89);
    var family=u32(rand(k+54u)*3.);
    if index<72u {
        id=2u+index%8u;
        face=select(0u,1u,index%3u==2u);
        size=.139+.461*rand(k+43u);
        family=select(0u,1u,index%5u<2u);
    }
    if index<8u {
        id=1u;face=0u;size=.114+.248*rand(k+4u);
    }
    var r=rock_site(id,face,uv);
    if r.pos.y<level()+.028 || r.axis.y<-.36 {return empty_root();}
    r.pos.w=size;
    r.axis.w=f32(family);
    return r;
}
fn canopy_vertex(i:u32)->BankVertex {
    let index=i/3456u+7016u;
    let r=Sites[index];
    if r.pos.w==0. {return gone();}
    let a=epiphyte_vertex(i%3456u,u32(r.axis.w),tuft_key(index),r.pos.xyz,r.axis.xyz,r.pos.w,clock_s());
    return point(a.p,a.n,a.uv,plant_code(u32(a.kind),a.age,a.tone));
}
fn fine_trailer(index:u32)->bool {
    let ledge=index>=7213u && index<7244u && index%2u==1u;
    let fringe=index>=7288u && index<7324u && bend().x>0.;
    return wilderness() && (ledge || fringe);
}
fn vine_site(index:u32,k:u32)->Root {
    if wilderness() && index>=80u && index<116u && bend().x>0. {
        return curtain(index-80u,k);
    }
    if fine_trailer(index+7208u) {
        var r=wet_ledge((index-5u)/4u,(vec2f(rand(k+9u),rand(k+13u))-.5)*vec2f(.371,.162));
        if r.pos.y<level()+.137 {return empty_root();}
        r.pos.w=min(.58+1.476*rand(k+31u),r.pos.y-level()-.074);
        return r;
    }
    if wilderness() && index<80u {return hanging(index,k);}
    if index<32u {
        let id=2u+index%8u;
        var r=rock_site(id,1u,vec2f(rand(k+9u),.57+.41*rand(k+10u)));
        if r.pos.y<level()+.13 {return empty_root();}
        r.pos.w=min(.094+.59*rand(k),r.pos.y-level()+.01);
        return r;
    }
    let b=limb(u32(rand(k+4u)*112.));
    let p=branch_at(b,.12+.88*rand(k+13u));
    return Root(vec4f(p,min(1.86*rand(k+61u)+.48,max(.08,p.y-level()))),vec4f(0,0,1,rand(k)));
}
fn vine_node(r:Root,k:u32,t:f32)->vec3f {
    let yaw=rand(k+42u)*TURN;
    let strength=select(.038+rand(k+26u)*.073,.014+rand(k+26u)*.063,wilderness());
    let a=polar(yaw);
    let b=vec2f(a.y,-a.x);
    let sway=.038*sin(1.52*clock_s()+dot(r.pos.xz,a)+t*1.6);
    let v=strength*sin(yaw+7.5*t)*t*(2.-t)*a+t*t*b*(sway+.038*sin(yaw+11.*t));
    let off=.14*r.axis.xyz*(1.-exp(-12.*t));
    return r.pos.xyz+r.pos.w*(horizontal(v,-t)+off);
}
// One 2,304-vertex vine also fits four fine trailers. Each uses
// 20 triangular spans and three small folded leaves. The leaves grow
// from actual nodes, so they cannot detach as the strand sways.
fn trailer(i:u32,r:Root,k:u32)->BankVertex {
    let j=i%576u;
    let seed=k+191u*(i/576u);
    let angle=TURN*rand(seed+5u);
    let length_m=r.pos.w*(.239+.739*rand(seed+8u));
    let plant=Root(vec4f(r.pos.xyz,length_m),r.axis);
    if j<360u {
        let uv=quad(j);
        let t=(f32(j/18u)+uv.y)*.05;
        let radial=horizontal(polar(angle+TURN*(f32(j/6u%3u)+uv.x)/3.),0.);
        let radius=(.0021+.0027*rand(seed+55u))*(1.-.81*t);
        return point(vine_node(plant,seed,t)+radius*radial,radial,vec2f(uv.x,t),TIMBER);
    }
    let leaf=(j-360u)/72u;
    let key=seed+leaf*47u;
    if rand(key+12u)<.234 {return gone();}
    let node=2u+leaf*4u+u32(3.*rand(key+35u));
    let origin=vine_node(plant,seed,f32(node)*.05);
    let dir=horizontal(polar(angle+2.4*f32(leaf)),0.);
    let across=cross(UP,dir);
    let piece=j%72u/6u;
    let uv=(vec2f(f32(piece%2u),f32(piece/2u))+quad(j))/vec2f(2.,6.);
    let t=uv.y;
    let x=uv.x*2.-1.;
    let width=.314*pow(saturate(4.*t*(1.-t)),.69);
    let span=(.042+.072*rand(key+41u))*(1.-.18*f32(leaf));
    let p=origin+span*(dir*t+UP*(.21*t-.89*t*t-.23*abs(x)*width)+width*x*across);
    let n=safe_unit(UP+dir*(1.78*t-.21)+.23*x*across);
    return point(p,n,uv,plant_code(4u,.44+.51*rand(key+33u),rand(seed+61u)));
}
fn vine(i:u32,first:u32)->BankVertex {
    // 28 three-sided spans and 25 folded, alternate leaves.
    let index=i/2304u+first;
    let k=tuft_key(index);
    let r=Sites[index];
    if r.pos.w==0. {return gone();}
    let j=i%2304u;
    if fine_trailer(index) {return trailer(j,r,k);}
    let angle=rand(k+17u)*TURN;
    if j<504u {
        let node=j/18u;
        let uv=quad(j);
        let t=(f32(node)+uv.y)/28.;
        let normal=horizontal(polar(angle+TURN*(uv.x+f32((j/6u)%3u))/3.),0.);
        let radius=(.00121+.00361*rand(k+80u))*(1.-.81*t)*select(1.,1.49,wilderness());
        return point(vine_node(r,k,t)+normal*radius,normal,vec2f(uv.x,t),TIMBER);
    }
    let which=(j-504u)/72u;
    let key=k+which*73u;
    if rand(key+3u)<.24+.59*rand(k+36u) {return gone();}
    let base_t=f32(which+1u)/28.;
    let p=vine_node(r,k,base_t);
    let side=polar(angle+2.61*f32(which)+.87*rand(key+24u));
    let dir=horizontal(side,0.);
    let x=cross(UP,dir);
    let piece=((j-504u)/6u)%12u;
    let uv=(vec2f(f32(piece%2u),f32(piece/2u))+quad(j))/vec2f(2,6);
    let a=2.*uv.x-1.;
    let s=uv.y;
    let span=r.pos.w*(.068+.053*rand(key+43u))*(1.05-.48*base_t)*select(1.,.642,wilderness());
    let w=pow(saturate(4.*s*(1.-s)),.69)*(.54-.3*s);
    let fall=.6+rand(key+13u)*.51;
    let q=s*dir+(.29*s-fall*s*s)*UP+w*(a*x-.29*abs(a)*UP);
    let n=safe_unit(UP+dir*(2.*fall*s-.29)+a*.29*x);
    // The occupancy test above also uses key+3. Reusing it for age
    // selected only bright yellow survivors on a sparse vine.
    let age=.12+.551*rand(key+57u)+.29*(1.-base_t)*rand(k+146u);
    return point(p+span*q,n,uv,plant_code(4u,select(rand(key+3u),age,wilderness()),rand(k+14u)));
}

// At colony margins one 2 cm shoot can fill a whole visible patch.
// Split the shorter pile from the rosettes so its edge can catch light.
fn fibre_site(i:u32,k:u32)->Root {
    let keep=Controls[7].w;
    if keep<=0. || Controls[0].w<.5 || Controls[0].z<2.5 || (!wilderness() && studio()>=2u) {return empty_root();}
    if wilderness() && i<24576u {return empty_root();}
    let id=select(1u,2u+(i%8u),i>=38528u);
    if studio()==1u && id!=1u {return empty_root();}
    let face=select(0u,select(1u,2u+i%3u,rand(k+102u)<.43),rand(k+44u)<.52);
    let uv=vec2f(rand(k+1u),rand(k+2u));
    var r=rock_site(id,face,uv);
    if wilderness() && i>=46080u {r=cliff_site(BRIDGE,vec2f(.08+.84*uv.x,fract(.84+.47*uv.y)));}
    let edge=sqrt(r.axis.w);
    if rand(k+4u)>=edge*keep {return empty_root();}
    let cluster=km_noise(34.*r.pos.xyz,seed_of_bank()+122u).x;
    let height=(.004+.011*rand(k+8u))*(.84+.49*cluster);
    r.pos.w=height*sqrt(edge);
    r.axis.w=saturate(.48+.53*cluster);
    return r;
}

fn fibres(i:u32)->BankVertex {
    let index=7360u+i/18u;
    let r=Sites[index];
    if r.pos.w<=0. {return gone();}
    let k=tuft_key(index);
    let j=i%18u/6u;
    let key=k+271u*j;
    let n=r.axis.xyz;
    let across=safe_unit(cross(n,select(UP,vec3f(0.,0.,1.),abs(n.y)>.8)));
    let ring=polar(TURN*rand(k)+f32(j)*2.14+rand(key+33u)*.41);
    let out=ring.x*across+ring.y*cross(n,across);
    let width=cross(n,out);
    let height=r.pos.w*(.61+.53*rand(key+37u));
    let pole=safe_unit(n+out*(.43+.83*rand(key+16u))+.24*UP);
    let axis=safe_unit(cross(pole,width));
    // Two triangles form a diamond. All three phyllids share the same base.
    let c=quad(i);
    let t=.5*(c.x+c.y);
    let x=c.y-c.x;
    let p=r.pos.xyz+height*(t*pole+.13*x*width+.72*t*(1.-t)*axis);
    let normal=safe_unit(axis+pole*(1.44*t-.72)+.39*x*width);
    let tone=.65*r.axis.w+.35*rand(key+53u);
    return point(p,normal,vec2f(.5+.5*x,t),plant_code(2u,.19+.56*rand(key+34u),tone));
}
