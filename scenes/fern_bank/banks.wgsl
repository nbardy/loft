// Small colonised ledges are generated once, between terrain and planting.
// A root can attach to either generation of triangles. Both also serve the
// virtual camera, solar depth and the area deposited in the light grid.
@group(1) @binding(3) var<storage,read> Ledges:array<vec4u>;
@group(2) @binding(2) var<storage,read_write> OutBanks:array<vec4u>;
const SHELF=185u;
const FIRST_FAN=56512u;
const FIRST_STRAP=56608u;
const FIRST_PILE=56784u;
const FIRST_THREAD=148944u;
const CLIFF_ROCK=746496u;
const WALL_FAN=1631232u;
const WALL_STRAP=2239488u;
const WALL_PILE=3345408u;
const CROWN_END=4340736u;
const FIRST_ORCHID=149016u;
const ORCHIDS=4506624u;
const FIRST_STAR=149248u;
const STARS=4672512u;

fn shelf_face(id:u32)->u32 {
    if id<80u {return 2u;}
    if id<120u {return 4u;}
    return 1u;
}
// A seep breaks through a vertical seam. Its colonies share the actual
// inward-facing rock triangles rather than the main wall behind the slab.
fn seep(j:u32,offset:vec2f)->Root {
    let centres=array<vec2f,5>(vec2f(.244,.399),vec2f(.631,.278),vec2f(.846,.569),
        vec2f(.278,.701),vec2f(.651,.434));
    let hosts=array<u32,5>(174u,174u,174u,8u,173u);
    return rock_site(hosts[j],2u,centres[j]+offset);
}
fn shoulder(id:u32,k:u32)->Root {
    let a=rand(k+3u);
    let b=rand(k+5u);
    if id<10u {
        let sign=select(-1.,1.,id%2u==0u);
        return seep(id/2u,vec2f(sign*(.082+.13*a),-.091+.088*b));
    }
    if id<80u {
        let z=mix(1.33,-6.74,(f32(id%10u)+.21+.58*a)*.1);
        let h=-.12+.657*(f32(id/10u)+b)+.177*z;
        if id%7u==3u {
            let stone_id=select(8u,2u,h<.94);
            return rock_site(stone_id,2u,vec2f(a,b));
        }
        return bank_site(0u,z,h);
    }
    if id<120u {
        let z=mix(1.38,-5.04,(f32(id%8u)+a)*.125);
        let h=.263+.884*(f32((id-80u)/8u)+b);
        return bank_site(1u,z,h);
    }
    if id>=120u && id<128u {
        let uv=array<vec2f,8>(vec2f(.281,.173),vec2f(.372,.085),
            vec2f(.424,.134),vec2f(.461,.032),vec2f(.517,.184),vec2f(.589,.051),
            vec2f(.653,.129),vec2f(.749,.071));
        return cliff_site(BRIDGE,uv[id-120u]+vec2f(.056,.038)*(vec2f(a,b)-.5));
    }
    if id<132u {
        let u=select(.192+.146*a,.651+.177*a,id%2u==0u);
        // A seam on the inside corner steps down into the talus. Give
        // the undercut right side a broken outline even in silhouette.
        let chips=array<vec2f,4>(vec2f(.829,.885),vec2f(.221,.906),
            vec2f(.714,.862),vec2f(.648,.938));
        let uv=vec2f(u,.927+.216*b);
        let q=uv+bend().x*(chips[id-128u]+.046*(vec2f(a,b)-.5)-uv);
        return cliff_site(BRIDGE,vec2f(q.x,fract(q.y)));
    }
    if id<140u && bend().x>0. {
        // Broken banks of the source channel straddle the falling jet.
        let side=select(-1.,1.,id%2u==0u);
        let edge=LIP.xy+vec2f(side*(.393+.145*a),-.17+.234*(f32(id-132u)*.5+b));
        let far=vec2f(LIP.x-side*(.293+1.357*a),1.02+5.54*b);
        return cliff_site(183u,(mix(far,edge,bend().x)+vec2f(7.2,1.51))/vec2f(14.4,12.72));
    }
    let x=LIP.x+select(1.,-1.,id%2u==0u)*(.293+1.357*a);
    return cliff_site(183u,(vec2f(x,1.02+5.54*b)+vec2f(7.2,1.51))/vec2f(14.4,12.72));
}
fn small_shelf(i:u32)->BankVertex {
    let id=i/5184u;
    let k=tuft_key(152216u+id);
    let r=shoulder(id,k);
    let s=select(.51+.739*rand(k+12u),.218+.418*rand(k+11u),id>=120u && id<132u);
    var axes=vec3f(.268+.219*rand(k+18u),.114+.228*pow(rand(k+7u),2.),.387+.348*rand(k+6u))*s;
    if id<10u {axes*=vec3f(.731,.576,.717);}
    if id>=120u {axes=axes.zyx;}
    if id>=120u && id<128u {
        axes=vec3f(.143+.228*rand(k+2u),.125+.254*rand(k+8u),.241+.147*rand(k+18u));
    }
    // The lowest pair rises out of the splash zone. Project one
    // shoulder forward, leaving a narrower lip between unequal banks.
    if id>=132u && id<140u {
        axes+=bend().x*vec3f(select(.12,.059,id%2u==0u),.113,.273);
    }
    if id>=128u && id<132u {axes+=bend().x*vec3f(.054,.093,.129);}
    // Blocks on the inner bend break along steep joints. Give the
    // fallen blocks tall exposed ends and recess the horizontal shelves.
    if id<80u && bend().x>0. {
        let broken=smoothstep(.148,.699,rand(k+427u));
        axes*=mix(vec3f(1.),mix(vec3f(.73,.62,.81),vec3f(.71,1.73,.57),broken),bend().x);
    }
    let yaw=.873*(rand(k+9u)-.5);
    let p=bedrock_vertex(i%5184u,12u,axes,k,Controls[0].y);
    var offset=yaw_matrix(yaw);
    if id<80u && bend().x>0. {
        // Fractures break the west wall into packets. Slabs in one
        // packet tilt together, then settle by a few degrees each.
        let packet=select(5u+id/20u,id/2u,id<10u);
        let dip=array<vec2f,9>(vec2f(-.416,.176),vec2f(-.184,-.262),
            vec2f(.19,.318),vec2f(-.47,.137),vec2f(.211,-.19),
            vec2f(-.289,.247),vec2f(.203,.163),vec2f(-.433,-.251),vec2f(-.156,.441));
        let jitter=vec2f(rand(k+317u),rand(k+381u))-.5;
        let slope=bend().x*(1.625*dip[packet]+.619*jitter);
        let x=normalize(vec3f(1.,slope.x,0.));
        let y=normalize(vec3f(-slope.x,1.,-slope.y));
        offset=mat3x3f(x,y,cross(x,y))*offset;
    }
    let contact=select(-.081*s,.061,id>=120u && id<128u);
    let centre=r.pos.xyz+r.axis.xyz*contact;
    let v=BedrockVertex(centre+offset*p.p,offset*p.n);
    return living_rock(v,SHELF,stone(SHELF),84u);
}
@compute @workgroup_size(128) fn ledges(@builtin(global_invocation_id) g:vec3u){
    if Controls[6].x==0. || !wilderness() {return;}
    OutBanks[g.x]=pack_bank(small_shelf(g.x));
}
fn shelf_site(id:u32,face:u32,uv:vec2f)->Root {
    let q=12.*saturate(uv);
    let ij=min(vec2u(q),vec2u(11));
    let d=q-vec2f(ij);
    let k=id*5184u+face*864u+6u*(ij.x+12u*ij.y);
    return on_triangle(unpack_bank(Ledges[k]),unpack_bank(Ledges[k+select(1u,5u,d.y>d.x)]),
        unpack_bank(Ledges[k+2u]),d);
}
// On each wet shelf the shoots, upright fern and hanging roots share
// a small crack. Use its own face chart, including on the underside.
fn wet_ledge(j:u32,spread:vec2f)->Root {
    let ledge=array<u32,8>(40u,1u,41u,30u,32u,21u,43u,0u);
    let face=array<u32,8>(2u,1u,2u,2u,1u,2u,2u,2u);
    let uv=array<vec2f,8>(vec2f(.397,.621),vec2f(.679,.655),
        vec2f(.511,.347),vec2f(.621,.311),vec2f(.597,.626),
        vec2f(.579,.882),vec2f(.781,.523),vec2f(.33,.624));
    return shelf_site(ledge[j],face[j],uv[j]+spread);
}
fn orchid_site(j:u32,k:u32)->Root {
    if Controls[0].w<3.5 || j>=24u {return empty_root();}
    let raw=vec2f(rand(k+7u),rand(k+3u));
    var anchor_point:Root;
    var span=.208+.157*rand(k+22u);
    switch j {
        case 0u: {anchor_point=rock_site(1u,0u,vec2f(.968,.292));span=.246;}
        case 1u: {anchor_point=rock_site(174u,2u,vec2f(.431,.121));span=.524;}
        case 2u: {anchor_point=rock_site(173u,2u,vec2f(.639,.409));span=.403;}
        case 3u: {anchor_point=rock_site(8u,1u,vec2f(.543,.57));span=.385;}
        case 4u: {anchor_point=rock_site(4u,2u,vec2f(.663,.471));span=.31;}
        case 5u: {anchor_point=rock_site(179u,4u,vec2f(.366,.393));}
        case 6u: {anchor_point=wet_ledge(3u,vec2f(.051,-.043));span=.318;}
        case 7u: {anchor_point=wet_ledge(6u,vec2f(.134,.025));span=.257;}
        default: {
            let face=j%2u;
            let z=2.28-12.38*(f32((j-6u)/2u)+raw.x)/9.;
            anchor_point=bank_site(face,z,.57+3.46*raw.y);
        }
    }
    // The orchid at the lip leans out past its host. Two younger
    // colonies follow a seam on the damp west bank above the ferns.
    if j==0u {span*=1.+.23*bend().x;}
    if bend().x>0. && (j==14u || j==18u) {
        let seat=select(33u,42u,j==18u);
        anchor_point=shelf_site(seat,2u,vec2f(.51,.72));
        span=bend().x*select(.344,.288,j==18u);
    }
    if anchor_point.axis.y<-.689 || anchor_point.pos.y<level()+.08 {return empty_root();}
    anchor_point.pos.w=span;
    return anchor_point;
}
fn star_site(i:u32,k:u32)->Root {
    if i>=3840u || Controls[0].w<.5 || Controls[0].z<2.5 || Controls[7].w<=0. {return empty_root();}
    let tile=vec2f(f32(i%64u),f32(i/64u));
    let uv=vec2f(.683,.115)+(tile+vec2f(rand(k+31u),rand(k+2u)))*vec2f(.317/64.,.476/60.);
    var r=rock_site(1u,0u,uv);
    let habitat=sqrt(r.axis.w)*Controls[7].w;
    if rand(k+16u)>habitat {return empty_root();}
    let clump=km_noise(r.pos.xyz*32.91,seed_of_bank()+277u).x;
    let rise=clamp(.82+.53*clump,.51,1.28)*(.0063+.011*rand(k));
    r.pos.w=rise*sqrt(habitat);
    r.axis.w=saturate(.43+.71*clump+.47*(rand(k+21u)-.5));
    return r;
}
fn slope_site(i:u32,k:u32)->Root {
    if i>=FIRST_RIM {return rim_site(i-FIRST_RIM,k);}
    if i>=FIRST_LITTER {return litter_site(i-FIRST_LITTER,k);}
    if i>=FIRST_GRASS {return reed_site(i-FIRST_GRASS,k);}
    if i>=FIRST_STAR {return star_site(i-FIRST_STAR,k);}
    if i>=FIRST_ORCHID {return orchid_site(i-FIRST_ORCHID,k);}
    let a=rand(k+21u);
    let b=rand(k+55u);
    let c=rand(k+8u);
    if i>=FIRST_THREAD {
        if i>=FIRST_THREAD+72u || Controls[0].w<3.5 {return empty_root();}
        let id=(i-FIRST_THREAD)*2u;
        var r=shelf_site(id,shelf_face(id),vec2f(a,.568+.409*b));
        if r.pos.y<level()+.175 {return empty_root();}
        r.pos.w=min(.42+1.857*c,r.pos.y-level()+.061);
        if id>=120u && id<132u {
            // Keep the hanging canopy scalloped above the channel.
            r.pos.w*=1.-bend().x*select(.607,.317,id==120u || id==128u);
        }
        return r;
    }
    if i>=FIRST_PILE {
        if Controls[0].w<.5 || Controls[0].z<2.5 || Controls[7].w<=0. {return empty_root();}
        let j=i-FIRST_PILE;
        let id=j%144u;
        let uv=vec2f(a,b);
        var r:Root;
        if j<12096u {
            // The windward block carries narrow shoots across its upper
            // edge. Keep their roots on the same exposed crown as the taro.
            r=rock_site(9u,0u,vec2f(.431+.54*a,.136+.576*b));
        } else if j<22272u {
            r=wet_ledge(j%8u,vec2f(.53*(a-.5),.82*(b-.5)));
        } else if j<41472u {r=shelf_site(id,select(0u,shelf_face(id),c<.39),uv);}
        else if j<69120u {
            // Half the sites follow the exposed crest. The other half
            // still cover the whole block from the return viewpoint.
            if j<55296u {r=rock_site(1u,0u,vec2f(.641+.359*a,.087+.537*b));}
            else {r=rock_site(1u,select(0u,2u,c<.18),uv);}
        }
        else if j<78336u {
            let uv0=vec2f(.149+.73*a,.92+.459*b);
            let rim=vec2f(.134+.72*a,.866+.239*b);
            let q=uv0+bend().x*(rim-uv0);
            r=cliff_site(BRIDGE,vec2f(q.x,fract(q.y)));
        }
        else {
            let base=2u+(j%8u);
            r=rock_site(base,select(0u,1u,c<.381),uv);
        }
        let h=sqrt(r.axis.w);
        if rand(k+44u)>=h*Controls[7].w {return empty_root();}
        let colony=km_noise(18.77*r.pos.xyz,seed_of_bank()+133u).x;
        let size=mix(.011,.037,saturate(.32+.43*colony+.49*rand(k+23u)));
        // The old paired leaves could exceed a centimetre in width. Keep
        // individual tips below the scale of the neighbouring rosettes.
        let scale=select(.617,.44,j<12096u || (j>=41472u && j<69120u));
        r.pos.w=size*sqrt(h)*scale;
        r.axis.w=saturate(.46+.62*colony);
        return r;
    }
    if Controls[0].w<1.5 {return empty_root();}
    let broad=i>=FIRST_STRAP;
    let which=i-select(FIRST_FAN,FIRST_STRAP,broad);
    if bend().x>0. && broad && which>=72u && which<128u {
        // Colonies track short sections of a common joint. A mix of
        // erect and trailing shoots cuts the edges of the large slabs.
        let outcrop=array<u32,8>(21u,22u,31u,33u,34u,42u,43u,52u);
        let host=outcrop[(which-72u)/7u];
        var mat=shelf_site(host,2u,vec2f(.168+.68*a,.44+.528*b));
        mat.pos.w=bend().x*(.248+.597*c);
        mat.axis=vec4f(safe_unit(mat.axis.xyz+.37*UP),f32(c<.317));
        return mat;
    }
    if bend().x>0. && broad && which>=152u && which<172u {
        // A small colony at each end of the lit sand tongue gives the
        // opening a scale. Leave the central run bare down to the water.
        let clump=select(vec2f(1.957,-7.226),vec2f(2.834,-7.018),which%3u!=0u);
        let xz=clump+(vec2f(a,b)-.5)*vec2f(.432,1.149);
        var sprout=streambed_site(xz);
        if sprout.pos.y<level()+.024 {return empty_root();}
        sprout.pos.w=bend().x*(.147+.287*c);
        sprout.axis.w=f32(which%4u==0u);
        return sprout;
    }
    if bend().x>0. && !broad && which>=54u && which<66u {
        var fan=eastern_seam(which%3u,a,b);
        fan.pos.w=bend().x*(.214+.367*c);
        fan.axis=vec4f(safe_unit(fan.axis.xyz+.276*UP),0.);
        return fan;
    }
    if bend().x>0. && !broad && which>=66u && which<90u {
        // Four rosettes per crack. Anchor to the exposed front edge,
        // where leaves can grow out beyond the dry underside.
        let hosts=array<u32,6>(13u,23u,32u,35u,44u,53u);
        var fan=shelf_site(hosts[(which-66u)/4u],2u,vec2f(.39+.36*a,.6+.37*b));
        if fan.pos.y<level()+.115 {return empty_root();}
        fan.pos.w=bend().x*(.264+.691*c);
        fan.axis=vec4f(safe_unit(fan.axis.xyz+.32*UP),0.);
        return fan;
    }
    if bend().x>0. && broad && which>=40u && which<64u {
        let host=132u+(which-40u)/3u;
        var tuft=shelf_site(host,1u,vec2f(.227+.48*a,.462+.471*b));
        tuft.axis=vec4f(safe_unit(tuft.axis.xyz+.671*UP),f32(b>.67));
        tuft.pos.w=bend().x*(.203+.325*c);
        return tuft;
    }
    let id=(which*59u+select(23u,16u,broad))%144u;
    var r=shelf_site(id,select(0u,shelf_face(id),c<.35),vec2f(.151+.738*a,.169+.744*b));
    if broad && which>=144u {
        let j=which-144u;
        r=rock_site(2u+(j%8u),select(0u,1u,j%5u==0u),vec2f(a,b));
    }
    let seep_count=select(18u,7u,broad);
    if which<seep_count {
        let j=which%5u;
        let offset=vec2f(a-.5,b-.5)*vec2f(.317,.104);
        r=seep(j,offset);
        let span=select(.292+.256*c,.315+.228*c,broad);
        r.pos.w=span;
        if broad {r.axis.w=select(0.,1.,which==3u || which==6u);}
        return r;
    }
    if which>=seep_count && which<seep_count+select(8u,16u,broad) {
        let j=(which-seep_count)%8u;
        r=wet_ledge(j,vec2f(.407,.326)*(vec2f(a,b)-.5));
        if r.pos.y<level()+.018 {return empty_root();}
        r.pos.w=select(.267+.327*c,.142+.247*c,broad);
        r.axis=vec4f(safe_unit(r.axis.xyz+.391*UP),f32(broad && a<.38));
        return r;
    }
    if r.axis.y<-.39 || r.pos.y<level()+.012 {return empty_root();}
    let span=select(.341+.561*rand(k+301u),.12+.371*rand(k+45u),broad);
    r.pos.w=span*select(1.,.637,id>=120u && id<132u);
    if broad {r.axis.w=select(0.,1.,rand(k+2u)<.31);}
    return r;
}

fn wall_flora(i:u32)->BankVertex {
    let broad=i>=WALL_FAN;
    let index=select(FIRST_FAN,FIRST_STRAP,broad)+(i-select(CLIFF_ROCK,WALL_FAN,broad))/select(9216u,3456u,broad);
    let r=Sites[index];
    if r.pos.w<=0. {return gone();}
    let k=tuft_key(index);
    if broad {
        let v=epiphyte_vertex((i-WALL_FAN)%3456u,u32(r.axis.w),k,r.pos.xyz,r.axis.xyz,r.pos.w,clock_s());
        return point(v.p,v.n,v.uv,plant_code(u32(v.kind),v.age,v.tone));
    }
    // Keep a shared root and tilt each entire frond so its leaflets
    // and stems still agree at every attachment.
    var axis=r.axis.xyz;
    var size=r.pos.w;
    if bend().x>0. && r.pos.x<-.34 {
        let key=k+481u*(((i-CLIFF_ROCK)%9216u)/1152u);
        let side=horizontal(polar(TURN*rand(key+124u)),1.52*rand(key+79u)-.76);
        let tangent=side-axis*dot(axis,side);
        axis=safe_unit(axis+.761*bend().x*tangent);
        size*=1.-bend().x*(.246+.274*rand(key+69u));
    }
    let v=maidenhair_vertex((i-CLIFF_ROCK)%9216u,k,r.pos.xyz,axis,size,clock_s());
    return point(v.p,v.n,v.uv,plant_code(u32(v.kind),v.age,v.tone));
}
// A glancing view sees the edge of a cushion as a cloud of paired,
// asymmetric shoots. The projection still narrows to a real point.
fn wall_tip(i:u32)->BankVertex {
    let index=FIRST_PILE+i/12u;
    let r=Sites[index];
    if r.pos.w==0. {return gone();}
    let k=tuft_key(index)+(i%12u/6u)*43u;
    let n=r.axis.xyz;
    let base=safe_unit(cross(n,select(UP,vec3f(0,0,1),abs(n.y)>.82)));
    let q=polar(TURN*rand(k+7u));
    let out=base*q.x+cross(n,base)*q.y;
    let across=cross(n,out);
    let chord=n*(.738+.388*rand(k+2u))+out*.871+.177*UP;
    let c=quad(i);
    let t=.5*(c.x+c.y);
    let u=c.y-c.x;
    let h=r.pos.w*(.7+.631*rand(k+53u));
    let arc=t*chord+.134*u*across+1.04*t*(1.-t)*n;
    let normal=safe_unit(cross(chord+(1.04-2.08*t)*n,across)+.372*u*across);
    let age=.19+.714*rand(k+5u);
    let tone=.617*r.axis.w+.383*rand(k+9u);
    return point(r.pos.xyz+h*arc,normal,vec2f(.5+.5*u,t),plant_code(2u,age,tone));
}

// Each outer twig bears three alternating whorls. Each stalk starts
// on the piecewise linear branch and ends at the foot of a leaf.
fn crown_leaf(i:u32)->BankVertex {
    let branch_id=(i/54u)/24u;
    let leaf_i=(i/54u)%24u;
    let parent=6232u+branch_id;
    let r=Sites[parent];
    if r.pos.w==0. {return gone();}
    let shoot=twig(80u+branch_id,r,tuft_key(parent));
    let k=tuft_key(163967u+branch_id*24u+leaf_i);
    let tier=leaf_i/8u;
    let base_t=.418+.481*(f32(leaf_i%8u)+rand(k))/8.;
    let root=branch_at(shoot,base_t);
    let phase=2.39996323*f32(leaf_i)+.66*rand(k+17u);
    let axis=horizontal(polar(phase),0.);
    let along=safe_unit(shoot.chord+.732*axis+UP*(rand(k+1u)-.61));
    let right=safe_unit(cross(UP,along));
    let roll=.783*(rand(k+71u)-.5);
    let across=right*cos(roll)+cross(along,right)*sin(roll);
    let n=cross(along,across);
    let overhead=branch_id/7u==14u;
    let high=smoothstep(3.14,4.631,root.y);
    let outer=high*smoothstep(2.13,6.18,-root.z);
    let growth=high*(.66+.34*rand(parent+9u))*(1.-smoothstep(1.89,3.117,-root.z));
    let span=(.137+.231*rand(k+15u))*(.8+.16*f32(tier))*
        (1.+.419*outer+.781*growth+.634*f32(overhead));
    let j=i%54u;
    if j<18u {
        let q=quad(j);
        let d=polar(TURN*(f32(j/6u)+q.x)/3.);
        let radial=across*d.x+n*d.y;
        return point(root+span*(along*.51*q.y+radial*.008),radial,q,TIMBER);
    }
    let cell=(j-18u)/6u;
    let uv=(vec2f(f32(cell%2u),f32(cell/2u))+quad(i))/vec2f(2.,3.);
    let u=2.*uv.x-1.;
    let t=uv.y;
    let s=.326+.124*rand(k+31u);
    let w=s*t*(1.-t);
    let breeze=.18*sin(1.82*clock_s()+.38*r.pos.y+root.x+1.72*root.z);
    let pos=root+span*((.51+.49*t)*along+w*across*u+n*(.37*t*(1.-t)+breeze*t*t-w*abs(u)*.4));
    let normal=safe_unit(n+across*u*.38-along*(.75*(1.-2.*t)+4.08*breeze*t));
    // A flush of young leaves belongs to the end of a shoot. The
    // sheltered whorls below it retain their darker, mature pigment.
    let flush=outer*(.517+.441*rand(parent+5u))*smoothstep(.41,.726,base_t);
    let young=mix(rand(k+3u),.63*rand(k+3u),growth);
    return point(pos,normal,uv,plant_code(4u,mix(young,.916,flush),rand(parent)));
}
fn star(i:u32)->BankVertex {
    let j=FIRST_STAR+i/US_STAR_VERTICES;
    let r=Sites[j];
    if r.pos.w==0. {return gone();}
    let v=star_moss_vertex(i%US_STAR_VERTICES,tuft_key(j),r.pos.xyz,r.axis.xyz,r.pos.w,r.axis.w);
    return point(v.p,v.n,v.uv,plant_code(u32(v.kind),v.age,v.tone));
}
fn bank_vertex(i:u32)->BankVertex {
    if i>=6963840u {return stone_corner(i-6963840u,5u,GRAVEL);}
    if i>=FISH_START {return dace(i-FISH_START);}
    if i>=RIM_FANS {return rim_plant(i-RIM_FANS);}
    if i>=LITTER {return litter(i-LITTER);}
    if i>=REEDS {return reeds(i-REEDS);}
    if i>=BAMBOO {return bamboo(i-BAMBOO);}
    if i>=STARS {return star(i-STARS);}
    if i<WALL_STRAP {return wall_flora(i);}
    if i<WALL_PILE {return wall_tip(i-WALL_STRAP);}
    if Controls[0].w<2.5 {return gone();}
    if i<CROWN_END {return crown_leaf(i-WALL_PILE);}
    if i<ORCHIDS {return vine(i-CROWN_END,FIRST_THREAD);}
    let index=FIRST_ORCHID+(i-ORCHIDS)/SO_VERTICES;
    let r=Sites[index];
    if r.pos.w<=0. {return gone();}
    let v=stream_orchid_vertex((i-ORCHIDS)%SO_VERTICES,tuft_key(index),r.pos.xyz,r.axis.xyz,r.pos.w,clock_s());
    return point(v.p,v.n,v.uv,plant_code(u32(v.kind),v.age,v.tone));
}
@compute @workgroup_size(128) fn bank_flora(@builtin(global_invocation_id) g:vec3u){
    if Controls[6].x==0. || !wilderness() {return;}
    let i=CLIFF_ROCK+g.x;
    OutBanks[i]=pack_bank(bank_vertex(i));
}
