// Large plants have the same attachment rule as an individual fern.
// The drop from eight longitudinal intervals to four is fixed by the
// particular plant. Moving the camera never changes the mesh.
const NEAR_MOSS=1536u;
const FROND_ROWS=3024u;
const SLOPE_FERNS=36u;
const SHORT_CROWN=FROND_ROWS*8u;
fn river_fern(i:u32)->Root {
    let ids=array<u32,8>(1u,1u,1u,2u,3u,5u,6u,8u);
    let uv=array<vec2f,8>(vec2f(.381,.451),vec2f(.756,.281),vec2f(.913,.117),
        vec2f(.89,.432),vec2f(.71,.613),vec2f(.185,.86),vec2f(.459,.51),vec2f(.833,.625));
    let sizes=array<f32,8>(.568,.464,.361,.72,.552,1.118,.338,.872);
    var r=rock_site(ids[i],0u,uv[i]);
    r.pos.w=sizes[i]*(1.-select(0.,.257,i==5u)*bend().x);
    return r;
}
// U on side walls increases in the downstream direction, V with height.
fn bank_site(side:u32,z:f32,h:f32)->Root {
    return cliff_site(181u+side,(vec2f(z,h)+vec2f(13.64,1.53))/vec2f(18.64,11.67));
}
fn hillside(i:u32,k:u32)->Root {
    if i>=SLOPE_FERNS || Controls[0].w<1.5 {return empty_root();}
    let a=rand(k+413u);
    let b=rand(k+161u);
    var size=.327+.841*rand(k+914u);
    var r:Root;
    if i<3u {
        // Two staggered skirts of feather ferns hide the bamboo heels.
        let p=vec2f(3.162+.293*f32(i),-1.434+.454*f32(i));
        r=streambed_site(p);
        size=.747+.494*a;
    } else if i<6u {
        r=shelf_site(132u+2u*(i-3u),0u,vec2f(.215+.547*a,.713));
        size=.43+.476*b;
    } else if i<8u {
        let uv=select(vec2f(.958,.166),vec2f(.71,.375),i==7u);
        r=rock_site(179u,4u,uv);
        size=select(1.081,.837,i==7u);
    } else if i<18u {
        let side=i%2u;
        let z=1.23-10.42*(f32(i/2u)+a)/9.;
        let y=.49+4.87*b;
        r=bank_site(side,z,y);
    } else if i<26u {
        let id=173u+(i-18u);
        r=rock_site(id,select(2u,4u,id>=177u),vec2f(a,.338+.576*b));
        size*=1.28;
    } else if i<32u {
        r=cliff_site(BRIDGE,vec2f(.185+.637*a,fract(.94+.286*b)));
        size*=.58;
    } else {
        let id=select(3u,5u,i>=34u);
        r=rock_site(id,0u,vec2f(a,b));
        size*=.74;
    }
    // The leeward ledges carry two overlapping sizes of fern. Put the
    // rhizomes on the outer shelves, clear of the cliff behind them.
    if bend().x>0. && (i==11u || i==15u || i==23u || i==25u) {
        let pocket=array<u32,4>(22u,43u,31u,34u);
        let j=select(select(0u,1u,i==15u),select(2u,3u,i==25u),i>=23u);
        r=shelf_site(pocket[j],0u,vec2f(.69+.21*a,.42+.31*b));
        size=(.44+.38*b)*bend().x;
    }
    // Opposed clumps extend behind the narrowest part of the opening,
    // leaving a winding strip of sand in the light between them.
    if bend().x>0. && (i==16u || i==21u || i==28u) {
        let pocket=select(vec2f(2.128,-7.694),vec2f(2.913,-7.446),i==21u);
        let xz=select(pocket,vec2f(2.167,-6.224),i==28u);
        r=streambed_site(xz);
        size=select(.527+.223*b,.306,i==28u)*bend().x;
    }
    if r.axis.y<-.51 || r.pos.y<level() {return empty_root();}
    r.pos.w=size;
    return r;
}
fn slope_fern(i:u32)->BankVertex {
    return short_fern(i,8u+NEAR_MOSS+i/SHORT_CROWN);
}
fn short_fern(i:u32,index:u32)->BankVertex {
    let r=Sites[index];
    if r.pos.w==0. {return gone();}
    let rank=u32(1.5*(.35+f32((i/FROND_ROWS)%8u)));
    let j=i%FROND_ROWS;
    var src=j;
    if j>=672u {
        if j>=672u+47u*48u {return gone();}
        let pin=(j-672u)/48u;
        let within=j%48u;
        // Select every other station but preserve the two sides of
        // each folded leaf and the winding used by us_pinna.
        let band=2u*(within/12u)+u32(us_corner(5u-within%6u).y);
        src=672u+pin*96u+band*12u+within%12u;
    }
    let v=fern_vertex(rank*5184u+src,tuft_key(index),r.pos.xyz,r.axis.xyz,r.pos.w,clock_s());
    return point(v.p,v.n,v.uv,plant_code(u32(v.kind),v.age,v.tone));
}
fn palms(i:u32)->BankVertex {
    if Controls[0].w<2.5 {return gone();}
    let index=i/48384u;
    let xz=array<vec2f,6>(vec2f(3.772,-1.592),vec2f(3.686,-1.897),vec2f(3.832,-3.154),
        vec2f(-2.263,-2.193),vec2f(2.987,-6.243),vec2f(-2.841,-7.18));
    let h=array<f32,6>(1.964,3.243,3.905,3.077,4.647,4.738);
    let drift=array<vec2f,6>(vec2f(-1.012,.821),vec2f(-.716,-.545),vec2f(-.964,-.756),
        vec2f(.113,.497),vec2f(-.13,.73),vec2f(.003,-.581));
    let p=xz[index];
    let foot=horizontal(p,max(-.417,shore(p)-.133));
    let crown=array<f32,6>(.973,.693,.639,.739,.653,.766);
    let key=tuft_key(56791u+index);
    let local=i%48384u;
    let frond=max(4704u,local)-4704u;
    let weather=bend().x;
    let span=crown[index]*(1.-weather*select(.103,.163,index==0u));
    var v:PalmVertex;
    if weather>0. && frond%4368u>=768u {
        // Each leaflet still meets the original rachis. The ring uses
        // neither age nor opening, so storm damage can vary along a row
        // without moving the socket or changing the shadow mesh.
        let tree=fp_tree(key,foot,drift[index],h[index],clock_s());
        var f=fp_frond(tree,frond/4368u);
        f.span*=span;
        let leaf=frond%4368u-768u;
        let pin=leaf/72u;
        let gust=fp_random(f.key+2791u+53u*(pin/5u));
        let split=fp_random(f.key+3331u+191u*pin);
        let torn=smoothstep(.593,1.07,.51*gust+.71*split);
        f.opening*=1.-weather*(.101+.486*torn);
        f.age=saturate(f.age+weather*(.215*torn+.227*(gust-.56)));
        f.tone=saturate(f.tone+weather*.361*(split-.5));
        v=fp_pinna(f,leaf);
    } else {
        v=palm_vertex(local,key,foot,drift[index],h[index],span,clock_s());
    }
    if v.kind<0. {
        let code=trunk_code(h[index]*(.024+.0092*fp_random(tuft_key(56791u+index)+87u)),h[index]);
        return point(v.p,v.n,v.uv,code);
    }
    // The oldest open fronds of the outside palm dry from the tips
    // down. Colour follows a whole frond, including its attachment.
    let senescent=select(0.,smoothstep(.591,.82,v.age),index==0u);
    let age=mix(v.age,.986,senescent);
    let tone=mix(v.tone,.798,senescent);
    return point(v.p,v.n,v.uv,plant_code(u32(v.kind),age,tone));
}

fn riparian_tree(id:u32,k:u32,side:f32)->Branch {
    // A root on each bank leans across the upstream clearing. Closer
    // boughs cantilever in from the side, above the camera.
    let reach=rand(k+3u);
    let x=(2.261+.897*rand(k))*side+select(0.,1.22,id==0u);
    let z=.868-11.43*(f32(id/2u)+.661*rand(k+1u))/8.;
    let start=vec2f(x,z)+select(vec2f(0.),vec2f(.498,-.297),id==2u);
    let y=clamp(shore(start)-.42,-.73,.31);
    let tilt=vec2f(-side*(.339+1.246*reach),1.69*(rand(k+608u)-.5));
    if id==3u {
        // Leaves of the near tree cross the opening above the pool.
        return Branch(vec3f(-2.486,.413,-.926),vec3f(2.569,5.713,-.729),
            vec3f(-2.231,1.268,-.923),.155);
    }
    if id==7u {
        return Branch(vec3f(-2.037,1.492,-3.478),vec3f(3.257,4.362,-1.776),
            vec3f(-1.734,1.336,-1.917),.207);
    }
    if id==13u {
        // A second, oblique crown catches light above the cataract.
        return Branch(vec3f(-2.283,1.493,-9.98),vec3f(1.597,4.315,-.846),
            vec3f(-1.051,.298,-1.322),.094);
    }
    if id==6u {
        return Branch(vec3f(3.081,-.13,-3.622),vec3f(-1.739,7.586,.536),
            vec3f(.778,.841,1.126),.149);
    }
    if id==10u {
        // Seat this trunk below the bar. Preserve its upper limbs by
        // making the correction vanish at half height and at the tip.
        let foot=vec2f(2.461,-7.414);
        let delta=horizontal(foot,on_bar(foot)-.218)-vec3f(2.064,.751,-7.42);
        return Branch(vec3f(2.064,.751,-7.42)+delta,vec3f(-1.677,4.449,1.111)-delta,
            vec3f(.864,-1.494,1.091)-2.*delta,.181);
    }
    let height=4.816+3.952*rand(k+7u)-y;
    return Branch(horizontal(start,y),horizontal(tilt,height),
        horizontal(polar(rand(k+4u)*TURN)*1.79,.179),.052+.119*rand(k+8u));
}
// Keep the established crown positions when stepping the eastern roots
// back. The tree by the shoal also keeps the midpoint of its first fork.
fn move_root(id:u32,tree:Branch,t:f32)->Branch {
    if id==10u {
        let foot=tree.base.xz+t*vec2f(.895,.262);
        let delta=horizontal(foot,on_bar(foot)-.218)-tree.base;
        return Branch(tree.base+delta,tree.chord-delta,tree.bend-2.*delta,tree.radius);
    }
    let foot=tree.base.xz+vec2f(t*select(.634,1.119,id>=12u),0.);
    let y=select(clamp(shore(foot)-.42,-.73,.31),tree.base.y,id==6u);
    let delta=horizontal(foot,y)-tree.base;
    return Branch(tree.base+delta,tree.chord-delta,tree.bend,tree.radius);
}
fn stream_shoot(i:u32,k:u32)->Root {
    let cluster=i/16u;
    let ids=array<u32,5>(1u,3u,2u,6u,5u);
    let pos=array<vec2f,5>(vec2f(.812,.455),vec2f(.75,.36),vec2f(.84,.718),vec2f(.44,.71),vec2f(.24,.23));
    let a=.275*vec2f(rand(k+1u)-.5,rand(k+208u)-.5);
    var r=rock_site(ids[cluster],0u,pos[cluster]+a);
    r.pos.w=.102+.141*rand(k+8u);
    r.axis=vec4f(safe_unit(.56*UP+.61*r.axis.xyz),r.axis.w);
    return r;
}
fn ledge_plants(i:u32,k:u32)->Root {
    let a=rand(k+422u);
    let b=rand(k+7u);
    var family=select(0u,1u,rand(k+188u)<.361);
    var size=.348+.576*rand(k+243u);
    var r:Root;
    if i<76u {
        let side=i%2u;
        let z=1.32-12.34*(f32(i/2u)+a)/38.;
        r=bank_site(side,z,.21+5.768*b);
        if i%11u==0u {family=2u;}
    } else if i<116u {
        let id=173u+(i-76u)%8u;
        let normal=select(2u,4u,id>=177u);
        r=rock_site(id,select(normal,1u,b<.326),vec2f(a,.21+.79*b));
        size*=1.09;
    } else if i<139u {
        r=cliff_site(BRIDGE,vec2f(.056+.88*a,fract(.881+.437*b)));
        size*=.447;
    } else if i<179u {
        let id=2u+(i-139u)%8u;
        r=rock_site(id,select(0u,1u,b>.61),vec2f(a,b));
        // The exposed downstream block is a windward moss bed. The
        // large taro grows in its lee, with shorter plants on the crest.
        size*=select(.57,.303,id==9u)*(1.-select(0.,.442,id==6u)*bend().x);
    } else if i<184u {
        r=rock_site(1u,0u,vec2f(a,b));
        size*=.243;
    } else {
        r=cliff_site(183u,vec2f(.37+.194*a,.421+.313*b));
        size*=1.34;
    }
    if r.pos.z< -5. && r.pos.x> -2.14 && r.pos.x<.28 {size*=.53;}
    if r.pos.y<level()+.013 || r.axis.y<-.43 {return empty_root();}
    r.pos.w=size;
    r.axis.w=f32(family);
    return r;
}
// The same damp cracks feed upright plants and pendant roots.
fn eastern_seam(i:u32,a:f32,b:f32)->Root {
    let ridge=array<vec2f,3>(vec2f(.159,.186),vec2f(.424,.135),vec2f(.662,.24));
    let uv=ridge[i]+vec2f(.203,.094)*(vec2f(a,b)-.5);
    return rock_site(179u,1u,uv);
}
// Roots hang in tufts growing from actual boughs or the lower rim of
// the eastern cap. A few errant long strands drop through each tuft.
fn curtain(i:u32,k:u32)->Root {
    let group=i/6u;
    let a=rand(k+9u);
    let b=rand(k+10u);
    var r:Root;
    if group<3u {
        r=eastern_seam(group,a,b);
    } else {
        let id=select(7u,2u,group==3u);
        let station=array<f32,3>(.412,.187,.338);
        let f=station[group-3u]+.089*(a-.5);
        let p=branch_at(trunk(id),f);
        r=Root(vec4f(p,0.),vec4f(.41-b,-.12,.78,0.));
    }
    if r.pos.y<level()+.192 {return empty_root();}
    let length_m=.464+1.413*pow(rand(k),1.319);
    r.pos.w=bend().x*min(r.pos.y-level()-.129,length_m);
    return r;
}
fn hanging(i:u32,k:u32)->Root {
    let a=rand(k+9u);
    let b=rand(k+10u);
    var r:Root;
    if i<5u {
        r=rock_site(174u,2u,vec2f(.611+.082*(a-.5),.742+.154*b));
    } else if i<36u {
        r=bank_site(i%2u,.18-9.66*a,1.43+4.13*b);
    } else if i<56u {
        // Two wet fissures flank the gap. Begin just inside the front
        // lip so the stems actually fall clear of the exposed rock.
        let fissure=select(.293,.647,i%3u==1u);
        let uv=vec2f(.13+.731*a,.879+.28*b);
        let root_uv=vec2f(fissure+.13*(a-.5),.876+.081*b);
        let q=uv+bend().x*(root_uv-uv);
        r=cliff_site(BRIDGE,vec2f(q.x,fract(q.y)));
    } else {
        let id=173u+i%8u;
        r=rock_site(id,select(2u,4u,id>=177u),vec2f(a,.621+.326*b));
    }
    if r.pos.y<level()+.141 {return empty_root();}
    let length_m=.267+1.94*pow(rand(k),1.632);
    let arch=i>=36u && i<56u;
    r.pos.w=min(length_m*select(1.,.45-.124*bend().x,arch),r.pos.y-level()-.08);
    return r;
}
