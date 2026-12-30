//@import "../../stdlib/core/frame_uniform.wgsl"
//@import "../../stdlib/lighting/directional_irradiance.wgsl"
//@import "../../stdlib/lighting/glossy_irradiance.wgsl"
//@import "../../stdlib/domains/bedded_rock.wgsl"
//@import "../../stdlib/noise/bcc_field.wgsl"
//@import "../../stdlib/materials/karst.wgsl"
//@import "../../stdlib/botany/understory.wgsl"
//@import "../../stdlib/botany/stream_orchid.wgsl"
//@import "../../stdlib/botany/epiphytes.wgsl"
//@import "../../stdlib/botany/cuticle.wgsl"
//@import "../../stdlib/botany/maidenhair.wgsl"
//@import "../../stdlib/botany/river_bamboo.wgsl"
//@import "../../stdlib/botany/ribbon_grass.wgsl"
//@import "../../stdlib/botany/washed_leaf.wgsl"
//@import "../../stdlib/materials/tree_bark.wgsl"
//@import "../../stdlib/fauna/river_dace.wgsl"
//@import "site.wgsl"
//@import "valley.wgsl"
//@import "view.wgsl"
//@import "field.wgsl"
//@import "cliffs.wgsl"
//@import "openings.wgsl"
//@import "shaft.wgsl"
//@import "../../stdlib/materials/stream_sand.wgsl"
//@import "../../stdlib/lighting/ripple_focus.wgsl"
//@import "../../stdlib/lighting/sphere_occlusion.wgsl"
@group(1) @binding(4) var<storage,read> Deposits:array<Root>;

const CULLED=vec4f(2,2,2,1);
@vertex fn next_vertex(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
    if !wilderness() || Controls[8].x<=0. {return CULLED;}
    let v=vertex_at(i);
    if v.tag==0u {return CULLED;}
    return key_projection(position(v));
}
@fragment fn depth_only(){}
@fragment fn after_first(@builtin(position) p:vec4f) {
    // At 36 m orthographic range this tolerance is 72 micrometres.
    if p.z<=textureLoad(SunDepth,vec2i(p.xy),0)+.000002 {discard;}
}

struct Hit {
    @builtin(position) position:vec4f,
    @location(0) p:vec3f,
    @location(1) n:vec3f,
    @location(2) uv:vec2f,
    @location(3) @interpolate(flat) tag:u32
}
fn image_vertex(v:Vertex,clip:vec4f)->Hit {
    return Hit(clip,position(v),normal_of(v),unpack2x16unorm(v.chart),v.tag);
}
@vertex fn sun_vertex(@builtin(vertex_index) i:u32)->Hit {
    let v=vertex_at(i);
    if v.tag==0u {return Hit(CULLED,vec3f(0),UP,vec2f(0),0u);}
    return image_vertex(v,key_projection(position(v)));
}
@fragment fn first_surface(v:Hit)->@location(0) vec4f {
    let f=patch_at(v);
    if !wilderness() || Controls[8].x<=0. || v.tag<BLADE || v.tag>=25u*BLADE {return vec4f(0.);}
    let n=visible_side(v,sunlight());
    let a=leaf(v.uv,n,v.tag,f,dot(n,v.n)<0.);
    return vec4f(a.transmission,1.);
}
@vertex fn eye_vertex(@builtin(vertex_index) i:u32)->Hit {
    let v=vertex_at(i);
    if v.tag==0u {return Hit(CULLED,vec3f(0),UP,vec2f(0),0u);}
    return image_vertex(v,sample_clip(position(v)));
}
// The near clipping plane is the water surface. An overhead branch
// cannot hide a submerged stone from this orthographic sample.
@vertex fn water_vertex(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
    if !wilderness() {return CULLED;}
    let v=vertex_at(i);
    if v.tag==0u {return CULLED;}
    let h=level()-v.y;
    let uv=bed_uv(vec2f(v.x,v.z)+refracted_slope()*h);
    return vec4f((uv-.5)*vec2f(2,-2),h*.25,1.);
}
@vertex fn bed_vertex(@builtin(vertex_index) i:u32)->Hit {
    if !wilderness() {return Hit(CULLED,vec3f(0),UP,vec2f(0),0u);}
    let v=vertex_at(i);
    if v.tag==0u {return Hit(CULLED,vec3f(0),UP,vec2f(0),0u);}
    if diving() {return image_vertex(v,half_sky(position(v)-apparent_eye()));}
    let uv=bed_uv(vec2f(v.x,v.z));
    let clip=vec4f((uv-.5)*vec2f(2,-2),(level()+.007-v.y)*.219,1.);
    return image_vertex(v,clip);
}
@vertex fn mirror_vertex(@builtin(vertex_index) i:u32)->Hit {
    let v=vertex_at(i);
    if v.tag==0u || !outdoors() {return Hit(CULLED,vec3f(0),UP,vec2f(0),0u);}
    let p=vec3f(v.x,2.*level()-v.y,v.z);
    return image_vertex(v,mirror_clip(p));
}

struct Tissue {
    body:vec3f, normal:vec3f, transmission:vec3f, rough:f32, cavity:f32, film:f32, green:f32,
    water_normal:vec3f, water_rough:f32, local_sun:f32
}
// Height is measured along the mesh normal. The ray solve takes place in
// its tangent plane so a glancing view can reveal the far wall of a pore.
struct Relief { q:vec3f, grad:vec3f, sun:f32, ambient:f32 }
fn trace_relief(base:vec3f,n:vec3f,v:vec3f,light:vec3f,key:u32,fp:f32,amount:f32)->Relief {
    let scale=amount*(1.-smoothstep(.006,.022,fp));
    if scale<=.0001 {return Relief(base,vec3f(0),1.,1.);}
    let nv=dot(n,v);
    let travel=smoothstep(.04,.30,nv)*(1.-smoothstep(.003,.012,fp));
    let span=(v-n*nv)*(travel*scale/max(.215,nv));
    var q=base;
    if dot(span,span)>.00026 {
        var upper=.015;
        var high_error=.015;
        var lower=-.015;
        // Keep the first crossing on the way in from the eye. The
        // secant is bracketed even when a subsequent ridge is taller.
        for(var i=0u;i<9u;i++){
            let h=.015-f32(i+1u)*(.03/9.);
            let e=h-karst_crust(base+span*h,key,fp).w;
            if e<=0. {
                lower=h;
                let u=clamp(-e/max(.000001,high_error-e),.05,.95);
                let trial=mix(h,upper,u);
                let error=trial-karst_crust(base+span*trial,key,fp).w;
                if error<0. {lower=trial;} else {upper=trial;}
                let u2=select(-e,-error,error<0.);
                let h2=select(error,high_error,error<0.);
                q=base+span*mix(lower,upper,saturate(u2/max(.000001,h2+u2)));
                break;
            }
            upper=h;
            high_error=e;
        }
    }
    let crust=karst_crust(q,key,fp);
    let grad=(crust.xyz-n*dot(n,crust.xyz))*scale;
    let cosine=dot(n,light);
    var shade=1.;
    var bowl=0.;
    if fp<.009 {
        if cosine>.025 && cosine<.92 {
            let d=light-cosine*n;
            for(var j=0u;j<4u;j++){
                let dist=.0039*exp2(f32(j));
                let x=karst_crust(q+d*dist,key,fp).w;
                let excess=(x-crust.w)*scale-dist*cosine;
                shade=min(shade,1.-smoothstep(.00035,.0013+.68*fp,excess));
            }
        }
        let across=safe_unit(cross(n,select(UP,vec3f(1,0,0),abs(n.y)>.82)));
        let along=cross(across,n);
        for(var j=0u;j<4u;j++){
            let offset=select(across,along,j>=2u)*select(.014,-.014,j%2u==0u);
            let diff=(karst_crust(q+offset,key,fp).w-crust.w)*scale;
            bowl+=saturate(diff/.014)*.25;
        }
    }
    let fade=1.-smoothstep(.005,.009,fp);
    return Relief(q,grad,mix(1.,shade,fade),1.-min(.57,bowl*.88)*fade);
}
fn clast_transmission(p:vec3f,n:vec3f,skip:u32,j:u32)->f32 {
    if clast_id(j)==skip {return 1.;}
    let a=Deposits[DEPOSITS+j];
    let x=a.pos.xyz-p;
    let q=dot(x,x);
    let axes=a.axis.xyz;
    let bound=max(axes.x,axes.z);
    let b2=bound*bound;
    if q>36.*b2 || q<.00000007 {return 1.;}
    let nd=dot(n,x);
    if nd<=-bound && q>b2 {return 1.;}
    let inv_dist=inverseSqrt(q);
    let dist=q*inv_dist;
    let d=x*inv_dist;
    let local=transpose(yaw_matrix(a.pos.w))*d;
    let axial=local/axes;
    let r=inverseSqrt(dot(axial,axial));
    let area=sqrt(axes.x*axes.y*axes.z/r);
    let radius=mix(r,area,smoothstep(1.,3.4,dist/r));
    let block=sphere_occlusion(clamp(nd*inv_dist,-1.,1.),min(1.,radius*inv_dist));
    return 1.-block*(1.-smoothstep(3.25,6.,dist/bound));
}
// Approximate each ellipsoid by its radial support at contact and
// projected-area radius at a distance. The cap integral itself is exact
// for a sphere. Multiplying transmissions assumes independent overlaps.
fn sand_visibility(p:vec3f,n:vec3f,skip:u32)->f32 {
    if p.z<-5.48 || p.z>3.376 || p.y<-1.947 || p.y>3.20 || p.x<-2.46 || p.x>5.92 {return 1.;}
    var visible=1.;
    if p.x>=1.50 && p.x<=4.29 && p.z>=-3.60 && p.z<=-.20 {
        for(var j=0u;j<5u;j++){visible*=clast_transmission(p,n,skip,j);}
    }
    if p.x>=1.33 && p.x<=5.42 && p.z>=-2.30 && p.z<=1.13 {
        for(var j=5u;j<14u;j++){visible*=clast_transmission(p,n,skip,j);}
    }
    if (p.x>=-.32 && p.x<=5.42 && p.z>=-5.48 && p.z<=1.22) ||
       (p.x>=-2.46 && p.x<=-.04 && p.z>=-3.61 && p.z<=3.46) {
        for(var j=14u;j<32u;j++){visible*=clast_transmission(p,n,skip,j);}
    }
    // Small clasts (j=32..159) partition into two disjoint banks:
    // left bank (j%5==3) vs right bar (j%5!=3).
    if p.x>=-1.85 && p.x<=-.65 && p.z>=-3.00 && p.z<=2.85 {
        for(var j=33u;j<160u;j+=5u){visible*=clast_transmission(p,n,skip,j);}
    } else if p.x>=.29 && p.x<=5.92 && p.z>=-4.87 && p.z<=.61 {
        for(var j=32u;j<160u;j++){
            if j%5u==3u {continue;}
            visible*=clast_transmission(p,n,skip,j);
        }
    }
    // Four sorted gravel lanes (j=160..191, 8 clasts per lane).
    let lanes=array<vec2f,4>(vec2f(1.462,-.479),vec2f(.902,-1.92),
        vec2f(.139,-2.462),vec2f(1.252,1.13));
    for(var lane=0u;lane<4u;lane++){
        let lc=lanes[lane];
        if abs(p.x-lc.x)<=2.10 && abs(p.z-lc.y)<=2.38 {
            let base=160u+lane*8u;
            for(var k=0u;k<8u;k++){visible*=clast_transmission(p,n,skip,base+k);}
        }
    }
    return visible;
}

fn limestone(p:vec3f,n:vec3f,id:u32,pixel:f32,view:vec3f,bed:f32)->Tissue {
    var axes=mat3x3f(vec3f(1,0,0),UP,vec3f(0,0,1));
    var xyz=p;
    var key=seed_of_bank();
    var size=HERO_RADIUS;
    if id!=SECTION {
        let s=stone(id);
        axes=yaw_matrix(s.yaw);
        key=s.key;
        size=s.size;
        xyz=transpose(axes)*(p-s.centre);
    }
    let local_n=transpose(axes)*n;
    let amount=saturate(Controls[0].z)*Controls[7].x*(1.-.84*bed)*smoothstep(.044,.211,size.y);
    let a=trace_relief(xyz,local_n,transpose(axes)*view,transpose(axes)*sunlight(),key,pixel,amount);
    var joint=vec4f(dot(a.q,normalize(vec3f(-.116,1.,.064))),1.,0.,.6);
    if id!=SECTION {joint=rock_joint(id,a.q,Stone(vec3f(0.),size,0.,key));}
    if Controls[1].w>=0. {joint.z=Controls[1].w;}
    let finish=select(Controls[0].z,min(Controls[0].z,2.),bed_load(id));
    let humidity=moisture(p,id);
    let response=select(0.,bend().w*saturate(finish),wilderness());
    // Hand the moss fraction over to the bank material. At full patina
    // karst returns the wet mineral beneath the colony, including veins
    // and pores. A second green coat over opaque moss hid that relief.
    let growth=response*saturate(finish-2.);
    let waterline=p.y-level()+a.q.y-xyz.y;
    let s=karst(a.q,local_n,key,joint,pixel,waterline,finish-growth,humidity);
    if bed_load(id) && finish>0. {
        // Recently tumbled faces have no established colony. Most of the
        // pale quartz survives the abrasion, through a wet film at the toe.
        let crushed=km_oblique(a.q,local_n,vec3f(69.,87.,103.),key+217u,pixel,km_cut);
        let quartz=km_band(a.q,local_n,vec3f(19.,32.,24.),key+131u,pixel);
        let speck=km_pocket(quartz,crushed,.286,.126,pixel);
        let family=rand(key+841u);
        let schist=mix(vec3f(.044,.05,.049),vec3f(.172,.165,.153),smoothstep(.061,.641,family));
        let body=mix(schist,vec3f(.246,.141,.059),smoothstep(.64,.892,family));
        let wet=saturate(finish-1.)*(1.-smoothstep(.004,.194,p.y-level()+.023*quartz.value));
        let abrasion=mix(body,vec3f(.425,.374,.282),speck.value)*(.96+.49*crushed.value);
        let grit=km_band(a.q,local_n,vec3f(297.,348.,427.),key+911u,pixel);
        let fleck=km_pocket(grit,crushed,.329,.079,pixel);
        let speckled=mix(1.+.639*grit.value,1.631,fleck.value);
        let diffuse=mix(mix(.931*s.albedo,abrasion*(1.-.389*wet),.714)*speckled,
            vec3f(.016,.013,.011),.68*km_pocket(crushed,grit,.511,.108,pixel).value);
        let deposit=Deposits[DEPOSITS+clast_index(id)];
        let foot=smoothstep(-.16,.331,(p.y-deposit.axis.w)/deposit.axis.y);
        let visible=mix(.226,.968,foot)*sand_visibility(p,n,id);
        let rough=mix(.629,.314,wet);
        let normal=normalize(mix(local_n,s.normal,.521)-.0018*crushed.grad-.00062*grit.grad);
        // The wash leaves a continuous skin on exposed polished facets.
        // Preserve the grit in the diffuse normal. The free surface
        // follows only the largest chips and disappears below the pool.
        let skin=wet*smoothstep(.0,.024,p.y-level())*smoothstep(.09,.78,n.y);
        let film=mix(s.coat,max(s.coat,skin),response);
        let facet=normalize(s.film_normal-.00084*crushed.grad);
        let polished=km_rough(.173,.00084*.00084*crushed.lost);
        let stone_rgb=diffuse*mix(vec3f(1.),vec3f(.826,.88,.954),response);
        return Tissue(stone_rgb,axes*normal,vec3f(0.),rough,visible,
            film,0.,axes*mix(s.film_normal,facet,response),mix(.218,polished,response),1.);
    }
    let slope=s.normal/max(.15,dot(local_n,s.normal))-a.grad;
    let film=normalize(s.film_normal-.12*a.grad);
    // Light emerging at a carpet of tips meets a dense layer of
    // green tissue again. Suppress the pale mineral between humid tufts.
    let pad=select(0.,s.moss*humidity,wilderness());
    let pigment=s.albedo*mix(vec3f(1.),vec3f(1.158,1.319,.563),pad);
    if response>0. {
        // Thin dark beds weather back from the chalk. Use one dip across
        // the intact formation, a local dip on the overturned blocks.
        // Colour and displaced normals follow the same filtered relief.
        let intact=id>=181u && id<=185u && id!=BRIDGE;
        let dip=normalize(select(vec3f(-.116,1.,.064),vec3f(.121,1.,-.168),intact));
        let along=normalize(vec3f(dip.y,-dip.x,0.));
        let chart=transpose(mat3x3f(along,dip,cross(along,dip)));
        let seam_key=select(key,seed_of_bank(),intact);
        let bedrock=km_oblique(a.q,local_n,vec3f(1.63,9.7,2.81),seam_key+603u,pixel,chart);
        let laminae=km_oblique(a.q,local_n,vec3f(5.4,28.1,6.3),seam_key+707u,pixel,chart);
        let slab=km_pocket(bedrock,laminae,.086,.236,pixel);
        let hollow=joint.y*(1.-joint.z)*(1.-smoothstep(.008,.086,abs(joint.x)));
        let seep=saturate(finish-1.)*smoothstep(.43,.982,humidity);
        let shade=(1.-.34*hollow)*(1.-.147*seep);
        let rock=mix(vec3f(.549,.704,.956),vec3f(.973,.983,1.081),slab.value);
        let strength=response*(1.-s.moss);
        let amount_m=.0082*strength;
        var color=pigment*mix(vec3f(1.),rock*shade,strength);
        var tilt=amount_m*slab.grad;
        var lost=amount_m*amount_m*slab.lost;
        var cover=0.;
        var cavity=s.cavity;
        // A chipped crust breaks through the bedding. The same holes
        // set the dark core, rim slope and unresolved slope variance.
        let clast=km_oblique(a.q,local_n,vec3f(15.,21.,18.),seam_key+453u,pixel,km_cut);
        let grit=km_oblique(a.q,local_n,vec3f(59.,86.,81.),seam_key+833u,pixel,km_cut);
        let pore=km_pocket(clast,grit,.304,.148,pixel);
        let chip=strength*(1.-.48*slab.value);
        let depth=.00546*chip;
        color*=1.+chip*(.263*grit.value-.518*pore.value);
        tilt-=depth*pore.grad;
        lost+=depth*depth*pore.lost;
        cavity*=1.-.31*chip*pore.value;
        if growth>0. {
            // Use the same footholds as the geometry. Along a moist bed
            // roots knit across a shelf, then break into thin strands on
            // vertical faces. Hard exposed ribs interrupt the mat.
            let roots=karst_habitat(a.q,local_n,key,joint,waterline,humidity);
            let shelf=smoothstep(-.16,.68,n.y);
            let runners=km_oblique(a.q,local_n,vec3f(17.3,6.6,22.7),key+243u,pixel,chart);
            let strands=km_oblique(a.q,local_n,vec3f(81.,32.,67.),key+447u,pixel,chart);
            let shoots=km_oblique(a.q,local_n,vec3f(176.,231.,194.),key+929u,pixel,km_cut);
            let tuft=km_pocket(strands,runners,.049,.249,pixel);
            let hold=.534+.238*shelf+.167*seep+.219*hollow-.312*slab.value
                +.287*runners.value+.158*laminae.value;
            let spread=smoothstep(.032,.724,roots*(1.+.193*strands.value));
            let bank=smoothstep(.21,.94,humidity)*smoothstep(-.43,.36,n.y);
            cover=growth*sqrt(spread)*clamp(hold+.221*tuft.value+.436*bank,.093,.981);
            // Restrict yellowing to dry tips. Most of the contrast comes
            // from relief, with subpixel fibres broadening the lobe.
            let tip=saturate(.493+.264*strands.value+.289*shoots.value+.164*shelf-.219*seep);
            let tuft_rgb=mix(vec3f(.017,.042,.008),vec3f(.136,.197,.027),tip);
            color=mix(color,tuft_rgb*(.976+.342*shoots.value),cover);
            cavity=mix(cavity,.642+.193*tuft.value+.081*tip,cover);
            tilt+=cover*(.0038*runners.grad+.00168*tuft.grad+.00063*shoots.grad);
            lost+=cover*cover*(.0038*.0038*runners.lost+.00168*.00168*tuft.lost+.00063*.00063*shoots.lost);
        }
        let grain=normalize(slope-tilt);
        let breadth=km_rough(mix(s.rough,.881,cover),lost);
        let dew=.237*seep*strength*smoothstep(.0,.13,p.y-level())*(1.-slab.value);
        let meniscus=normalize(film-.37*amount_m*slab.grad);
        return Tissue(color,axes*grain,vec3f(0.),breadth,cavity*a.ambient,
            max(s.coat,dew)*(1.-cover),mix(s.moss,1.,cover),axes*meniscus,s.film_rough,a.sun);
    }
    return Tissue(pigment,axes*normalize(slope),vec3f(0),s.rough,s.cavity*a.ambient,
        s.coat,s.moss,axes*film,s.film_rough,a.sun);
}
fn mineral_bed(p:vec3f,n:vec3f,pixel:f32)->Tissue {
    if wilderness() {
        let a=stream_sand(p,n,p.y-level(),pixel,seed_of_bank());
        let shadow=sand_visibility(p,n,BED);
        // Iron fines collect above the latest wash. Preserve the neutral
        // submerged gravel and the highlights reflected by the film.
        let dry=(1.-a.wet)*smoothstep(.0,.06,p.y-level());
        let stain=mix(vec3f(1.),vec3f(.899,.731,.582),dry*bend().w);
        return Tissue(a.albedo*stain,a.normal,vec3f(0.),a.rough,a.cavity*shadow,a.coat,0.,a.film_normal,a.film_rough,1.);
    }
    let ripple=km_band(p,n,vec3f(8.,2.,6.),42u,pixel);
    let coarse=km_band(p,n,vec3f(46.,29.,59.),27u,pixel);
    let sand=km_band(p,n,vec3f(425.,291.,561.),91u,pixel);
    let wet=1.-smoothstep(.005,.15,p.y-level()+.03*ripple.value);
    let shale=vec3f(.081,.064,.041);
    let sun=vec3f(.425,.287,.145);
    let pigment=mix(shale,sun,smoothstep(-.45,.57,ripple.value+.58*coarse.value));
    let body=pigment*(1.-.42*wet)*(1.+.42*sand.value);
    let slope=.0017*ripple.grad+.0013*coarse.grad+.000236*sand.grad;
    let film=wet*smoothstep(-.028,.015,p.y-level());
    return Tissue(body,normalize(n-slope),vec3f(0.),.81-.32*wet,1.,film,0.,normalize(n-.15*slope),.24,1.);
}
fn timber(p:vec3f,n:vec3f,pixel:f32)->Tissue {
    let warp=km_band(p,n,vec3f(6.,2.,6.),531u,pixel);
    let q=p+vec3f(.016,0.,.013)*warp.value;
    let split=km_band(q,n,vec3f(39.,5.4,38.),527u,pixel);
    let fibres=km_band(q,n,vec3f(138.,23.,147.),121u,pixel);
    let bark=mix(vec3f(.026,.017,.012),vec3f(.177,.112,.064),
        smoothstep(-.52,.73,.41*warp.value+.82*split.value+.48*fibres.value));
    let grad=.006*warp.grad+.0039*split.grad+.00081*fibres.grad;
    return Tissue(bark,normalize(n-grad),vec3f(0.),.84,.96,0.,0.,n,.5,1.);
}
// Measure the leaf's intrinsic directions in metres on the submitted
// surface. Keep this derivative call outside all material branches.
struct Patch { across:vec3f, along:vec3f, du:vec2f, pixel:f32 }
fn patch_at(v:Hit)->Patch {
    let x=dpdx(v.p);
    let y=dpdy(v.p);
    let u=dpdx(v.uv);
    let w=dpdy(v.uv);
    let hand=select(-1.,1.,u.x*w.y>=w.x*u.y);
    let s=safe_unit(x*w.y-y*u.y)*hand;
    let t=safe_unit(y*u.x-x*w.x)*hand;
    let major=max(length(x),length(y));
    // Preserve texture along foreshortened surfaces. Limit anisotropy to
    // 4:1 and retain the original footprint in the archived close studies.
    let area=max(.5*major,sqrt(length(cross(x,y))));
    return Patch(s,t,abs(u)+abs(w),select(major,area,wilderness()));
}
fn leaf(uv:vec2f,n:vec3f,code:u32,f:Patch,underside:bool)->Tissue {
    let kind=code/BLADE-1u;
    let age=f32((code>>8u)&255u)/255.;
    let tone=f32(code&255u)/255.;
    let fp=max(f.du.y,.22*f.du.x);
    if kind>=22u {
        let c=washed_leaf_skin(uv,age,tone,f.du,underside,f32(kind-22u));
        let a=c.tissue;
        let wet=safe_unit(n-f.across*c.slope.x-f.along*c.slope.y);
        return Tissue(a.albedo,wet,a.transmission,a.rough,1.,c.film,a.vein,wet,.217,1.);
    }
    if kind>=19u {
        let a=river_bamboo_leaf(uv,kind,age,tone,f.du,underside);
        let mature=select(0.,bend().w*smoothstep(.03,.79,age),wilderness());
        let sage=mix(vec3f(1.),vec3f(.629,.755,1.077),mature);
        return Tissue(a.albedo*sage,n,a.transmission*sage,a.rough,1.,0.,a.vein,n,.247,1.);
    }
    if kind>=17u {
        let a=ribbon_grass_leaf(uv,age,tone,f.du,underside,kind==18u);
        let size=vec2f(select(.024,.237,kind==18u),1.);
        let q=(uv-.5)*size;
        let du=f.du*size;
        let radius=max(du.x,du.y);
        let folds=cu_field(q,11.,radius,code+96u);
        let tissue=cu_field(q,76.,radius,code+194u);
        let network=cu_areoles(q,du,vec3f(.254*folds.x,2.794*folds.yz),code+232u);
        let relief=Controls[7].z*(.167*network.yz+.053*folds.yz+.079*tissue.yz);
        let slope=a.slope+relief;
        let leaf_n=safe_unit(n-f.across*slope.x-f.along*slope.y);
        let flecks=Controls[7].z*(.31*network.x+.218*folds.x+.278*tissue.x);
        let pigment=a.albedo*max(vec3f(.32),1.+vec3f(1.22,.78,1.)*flecks);
        return Tissue(pigment,leaf_n,a.transmission,a.rough,1.,0.,a.vein,n,.28,1.);
    }
    if kind>=12u {
        let a=stream_orchid_leaf(uv,kind,age,tone,f.du,underside);
        // Petal ribs are folds, with the opposite sense on the back.
        // Moisture beads perturb only the air-facing dielectric lobe.
        let scale=select(vec2f(.736,1.),vec2f(.232,1.),kind==12u);
        let q=scale*(uv-vec2f(.5,.244));
        let cell=scale*f.du;
        let width=max(cell.x,cell.y);
        let k=(code+173u)*571u;
        let streak=cu_field(q*vec2f(1.,.381),31.7,width,k);
        let fleck=cu_field(q,89.,width,k+3u);
        let bead=cu_bead(.61*q,width*.61,k+5u)*f32(!underside);
        let facing=select(1.,-1.,underside);
        let fold=vec2f(1.,.381)*.155*streak.yz+.113*fleck.yz;
        let tilt=f.across*fold.x+f.along*fold.y;
        let bent=normalize(n-(tilt-n*dot(n,tilt))*facing);
        let film=safe_unit(bent-f.across*bead.y-f.along*bead.z);
        let coat=saturate(.083*max(0.,1.-age)+bead.x);
        let variation=1.+vec3f(.151,.283,.212)*streak.x+.195*fleck.x;
        let pigment=a.albedo*variation*(1.-.154*coat);
        return Tissue(pigment,bent,a.transmission,a.rough,1.,coat,a.vein,film,.119,1.);
    }
    if kind==11u {
        let tip=select(0.,bend().w*smoothstep(.09,.94,uv.y)*(1.-.63*age),wilderness());
        let stalk=mix(vec3f(.018,.012,.008),vec3f(.057,.054,.016),tip);
        return Tissue(stalk,n,vec3f(0.),.39+.162*tip,1.,0.,0.,n,.39,1.);
    }
    if kind==10u {
        let fan=maidenhair_leaf(uv,age,tone,f.du,underside);
        let w=select(0.,bend().w,wilderness());
        if w==0. {return Tissue(fan.albedo,n,fan.transmission,fan.rough,1.,0.,fan.vein,n,.23,1.);}
        // The chart is polar. The dense petiole fans into a thin,
        // translucent margin. A fold points the other way on the back.
        let width=max(f.du.x,f.du.y);
        let folds=cu_field(uv*vec2f(1.,.47),3.24,width,code+1161u);
        let ribs=cu_field(uv*vec2f(1.,.54),13.7,width,code+631u);
        let spread=smoothstep(.082,.929,uv.y+.116*folds.x);
        let maturity=smoothstep(.101,.838,age+.27*tone+.095*folds.x);
        let pigment=mix(vec3f(.791,.836,.802),vec3f(.469,.616,.624),maturity);
        let face=select(vec3f(1.),vec3f(.91,.92,1.15),underside);
        let color=fan.albedo*pigment*face*(.611+.396*spread+.12*folds.x+.082*ribs.x);
        let attachment=(1.-smoothstep(.031,.289,uv.y))*(1.-smoothstep(.034,.179,abs(uv.x-.5)));
        let body=mix(color,vec3f(.039,.04,.01),attachment);
        // Use the same thickness on both sides, including the shadow
        // pass. The underside's spore cases already shade the base leaf.
        let thin=(.173+.684*spread)*(1.-.317*maturity)*(1.-.76*attachment);
        let flux=fan.transmission*thin*(1.+.142*folds.x+.093*ribs.x);
        let slope=(.107*folds.yz+.061*ribs.yz)*vec2f(1.,.48)*spread*select(1.,-1.,underside);
        let tilt=f.across*slope.x+f.along*slope.y;
        let bent=safe_unit(n-w*(tilt-n*dot(n,tilt)));
        let rough=fan.rough+w*(.064*maturity+.115*f32(underside));
        return Tissue(mix(fan.albedo,body,w),bent,mix(fan.transmission,flux,w),
            rough,mix(1.,.526+.474*spread,w),0.,fan.vein,bent,.23,1.);
    }
    if kind<4u || kind>=6u {
        var base:UnderstoryLeaf;
        if kind<4u {base=understory_leaf(uv,f32(kind),age,tone,fp,underside);}
        else {base=epiphyte_leaf(uv,f32(kind),age,tone,fp);}
        if kind==2u && wilderness() {
            // At the toe of a shoot, light has crossed neighbouring tips.
            // The folded crown still takes direct sun at its full area.
            let opening=smoothstep(.041,.984,uv.y);
            let occlusion=mix(.261,1.,opening)*(.746+.254*tone);
            let shift=mix(vec3f(.713,.51,.31),vec3f(1.06,.855,.48),tone);
            let width=max(f.du.x*.31,f.du.y);
            let blaze=cu_field(uv*vec2f(.31,1.),13.,width,code+141u);
            let cells=cu_field(uv*vec2f(.31,1.),42.,width,code+53u);
            let split=smoothstep(.13,.36,age+.33*blaze.x-.23*tone);
            let vein=base.vein*(1.-smoothstep(.38,.65,width));
            let fleck=.45*blaze.x+.32*cells.x;
            let ripe=smoothstep(.53,.94,age+.134*blaze.x-.221*tone);
            let warm=mix(vec3f(.062,.028,.008),vec3f(.196,.109,.024),opening);
            let lift=.439+.542*opening+.204*vein;
            let green=mix(base.albedo*shift*lift,warm,.74*ripe)*(1.+fleck);
            let slope=.21*blaze.yz+.123*cells.yz;
            let bent=safe_unit(n-f.across*slope.x-f.along*slope.y);
            let bud=mix(vec3f(.601,.779,.722),vec3f(1.017,1.163,.936),opening);
            let blade=green*mix(vec3f(1.),bud,bend().w);
            let dew=.191*opening*mix(1.,.25+.61*split,bend().w);
            return Tissue(blade,bent,base.transmission*(.371+.612*opening),
                .493+.226*split,occlusion,dew,base.vein,bent,.262,1.);
        }
        let c=cuticle(base,uv,kind,age,tone,f.du,underside);
        let w=Controls[7].z;
        let a=c.tissue;
        let color=mix(base.albedo,a.albedo,w);
        let pigment=select(color,vec3f(.019,.027,.011)+.81*color,underside && kind!=3u);
        if kind==8u && bend().w>0. {
            let q=uv*vec2f(.134,1.);
            let width=max(.134*f.du.x,f.du.y);
            let spine=cu_field(q*vec2f(1.,.336),26.,width,code+22u);
            let blot=cu_field(q,13.,width,code+308u);
            let wear=bend().w*smoothstep(.284,1.14,uv.y+.171*spine.x+.253*blot.x+.287*age);
            let stain=mix(vec3f(.693,.817,.742),vec3f(1.04,.904,.649),wear);
            let speck=1.+.188*spine.x+.197*blot.x;
            let fold=.173*(f.across*spine.y+f.along*.336*spine.z);
            let tilt=w*(f.across*c.slope.x+f.along*c.slope.y)+bend().w*fold;
            let leaf_n=safe_unit(n-tilt+n*dot(n,tilt));
            let wet=w*c.film*(1.-.74*wear);
            let light=mix(base.transmission,a.transmission,w);
            return Tissue(pigment*stain*speck,leaf_n,light*stain,
                min(1.,a.rough+.08+.129*wear),1.,wet,a.vein,leaf_n,.248,1.);
        }
        let flux=mix(base.transmission,a.transmission,w);
        let tilt=w*(f.across*c.slope.x+f.along*c.slope.y);
        let rough=mix(base.rough,a.rough,w);
        let slope=tilt-n*dot(n,tilt);
        let film=normalize(n-.69*slope);
        return Tissue(pigment,normalize(n-slope),flux,rough,1.,c.film*w,a.vein,film,.133+.26*rough,1.);
    }
    let h=abs(uv.x-.5)*2.;
    let mid=us_stripe(uv.x-.5,.031,fp/.22);
    let lateral=us_stripe((uv.y-.37*h+.082*h*h)*(8.+6.*tone),.093,24.*fp);
    let vein=mid+.72*lateral*(1.-mid);
    let clear=mix(vec3f(.018,.058,.013),vec3f(.081,.175,.022),age);
    let base=mix(clear,vec3f(.104,.183,.062),tone*.48);
    let young=smoothstep(.578,.892,age)*f32(wilderness());
    let sap=mix(base,vec3f(.162,.283,.012),young);
    let leaf_rgb=mix(sap,vec3f(.218,.266,.094),.56*vein)*(.81+.32*uv.y);
    let petal=mix(vec3f(.634,.085,.106),vec3f(.907,.442,.422),uv.y+.08*vein);
    let flux=select(mix(vec3f(.067,.146,.028),vec3f(.194,.336,.021),young),vec3f(.283,.092,.077),kind==5u);
    if wilderness() && kind==4u {
        let q=(uv-.5)*vec2f(.482,1.);
        let du=f.du*vec2f(.482,1.);
        let radius=max(du.x,du.y);
        let a=cu_field(q,7.8,radius,code+432u);
        let b=cu_field(q,38.,radius,code+527u);
        let c=cu_areoles(q,du,vec3f(a.x*.138,a.yz*1.0764),code+6u);
        let marks=.529*a.x+.382*b.x+.238*c.x;
        let tip=uv.y+h*.411;
        let mottled=age+.284*marks+.157*tip;
        let rich=smoothstep(.475,.991,mottled);
        let rust=smoothstep(1.3,1.465,mottled);
        let shade=mix(vec3f(.547,.723,.431),vec3f(1.241,1.053,.594),rich);
        let lit=mix(shade,vec3f(.847,.357,.183),rust);
        let pigment=leaf_rgb*lit*max(.397,1.+.7*marks);
        let edge=us_stripe(h-.914,.019,du.x*4.14);
        let vein_rgb=mix(pigment,vec3f(.23,.244,.036),.23*edge);
        let slope=Controls[7].z*(.125*a.yz+.086*b.yz+.204*c.yz);
        let bent=safe_unit(n-f.across*slope.x-f.along*slope.y);
        let amber=mix(vec3f(.63,.83,.39),vec3f(1.281,.946,.42),rich);
        // Older tissue absorbs more of the incident beam before the
        // diffuse return. Leave the dielectric glint on the cuticle.
        let transmission=flux*(1.-.716*vein)*amber*max(.361,1.+.581*marks)*(.514+.468*rich);
        let sap_green=mix(vec3f(1.),vec3f(.747,.882,1.233),bend().w*(1.-rust));
        return Tissue(vein_rgb*sap_green,bent,transmission*sap_green,.498-.096*rich,1.,0.,vein,bent,.42,1.);
    }
    return Tissue(select(leaf_rgb,petal,kind==5u),n,flux*(1.-.53*vein),.45,1.,0.,vein,n,.45,1.);
}
fn tissue(v:Hit,n:vec3f,f:Patch,view:vec3f)->Tissue {
    let pixel=f.pixel;
    if sample_mode()==CLAY {return Tissue(vec3f(.245),n,vec3f(0.),.76,1.,0.,0.,n,.76,1.);}
    if v.tag>=25u*BLADE {
        let age=f32((v.tag>>8u)&255u)/255.;
        let tone=f32(v.tag&255u)/255.;
        let a=river_dace_surface(v.uv,v.tag/BLADE-2u,age,tone,f.du,abs(dot(n,view)));
        let scale_n=safe_unit(n-f.across*a.slope.x-f.along*a.slope.y);
        return Tissue(a.albedo,scale_n,a.transmission,a.rough,1.,0.,0.,scale_n,.17,1.);
    }
    if v.tag>=BLADE {return leaf(v.uv,n,v.tag,f,dot(n,v.n)<0.);}
    if v.tag==TIMBER {return timber(v.p,n,pixel);}
    if v.tag>=BARK {
        let radius=f32((v.tag>>8u)&127u)/400.;
        let span=f32(v.tag&255u)/25.5;
        var b:TreeBark;
        if bend().w>.5 {b=fibrous_bark(v.p-level()*UP,n,f.along,v.uv,radius,span,pixel,seed_of_bank()+v.tag,true);}
        else {b=tree_bark(v.p-level()*UP,n,f.along,v.uv,radius,span,pixel,seed_of_bank()+v.tag);}
        return Tissue(b.albedo,b.normal,vec3f(0.),b.rough,b.cavity,0.,b.moss,b.normal,.33,1.);
    }
    if v.tag==BED {return mineral_bed(v.p,n,pixel);}
    return limestone(v.p,n,v.tag,pixel,view,v.uv.x);
}

fn fifth(x:f32)->f32 {let q=x*x;return q*q*x;}
// Trowbridge-Reitz with separable axis widths and correlated Smith
// masking. Widen the cuticle across the vein while keeping αx·αy fixed.
// aspect=1 recovers the rotationally symmetric expression.
fn ggx(n:vec3f,d:vec3f,v:vec3f,r:f32,f0:f32,axis:vec3f,aspect:f32)->f32 {
    let nl=saturate(dot(n,d));
    let nv=max(.011,dot(n,v));
    if nl<=0. {return 0.;}
    let h=safe_unit(d+v);
    let nh=saturate(dot(n,h));
    let vh=saturate(dot(v,h));
    let a2=r*r*r*r;
    var d_pi=0.;
    var vis=0.;
    let tangent=axis-n*dot(axis,n);
    if aspect>1. && dot(tangent,tangent)>.01 {
        let u=normalize(tangent);
        let axes=transpose(mat2x3f(u,cross(n,u)));
        let scale=r*r*vec2f(aspect,1./aspect);
        let stretched=(axes*h)/scale;
        let term=dot(stretched,stretched)+nh*nh;
        d_pi=1./max(.000001,a2*term*term);
        let vs=axes*v*scale;
        let ds=axes*d*scale;
        vis=nl*sqrt(nv*nv+dot(vs,vs))+nv*sqrt(nl*nl+dot(ds,ds));
    } else {
        let term=(a2-1.)*nh*nh+1.;
        d_pi=a2/(term*term);
        vis=nl*sqrt(nv*nv*(1.-a2)+a2)+nv*sqrt(nl*nl*(1.-a2)+a2);
    }
    let f=f0+(1.-f0)*fifth(1.-vh);
    return f*nl*d_pi*.5/max(.00001,vis);
}
fn angular(sh:DiffuseSH,n:vec3f,p:vec3f,weight:f32)->vec3f {
    let c=mix(sh.mean,diffuse_irradiance(sh,n),Controls[4].w);
    let avg=sky_cosine(p,vec3f(1.,0.,0.));
    let ext=mix(avg,sky_cosine(p,n),Controls[4].w);
    return mix(ext,c,weight);
}
// The stored SH has already been cosine filtered. Reconstruct the first
// two bands of radiance, then blur them by the width of the glossy lobe.
// A small nonnegative floor limits ringing from a single bright opening.
fn glossy(sh:DiffuseSH,r:vec3f,p:vec3f,w:f32,rough:f32)->vec3f {
    let directional=max(.072*sh.mean,glossy_radiance(sh,r,rough));
    let b=mix(sh.mean,directional,Controls[4].w);
    let ext=mix(sky_cosine(p,vec3f(1,0,0)),outside(p,r),Controls[4].w);
    return mix(ext,b,w);
}
fn hue(code:u32)->vec3f {
    if code>=BLADE {
        let pal=array<vec3f,27>(vec3f(.043,.34,.105),vec3f(.54,.49,.26),vec3f(.39,.64,.051),
            vec3f(.93,.37,.032),vec3f(.048,.317,.174),vec3f(.91,.071,.346),
            vec3f(.095,.732,.143),vec3f(.04,.56,.41),vec3f(.231,.59,.085),vec3f(.394,.209,.059),
            vec3f(.831,.946,.142),vec3f(.131,.084,.056),vec3f(.12,.423,.194),
            vec3f(.98,.04,.381),vec3f(.581,.01,.012),vec3f(1.,.59,.034),vec3f(.75,.141,.346),
            vec3f(.052,.452,.871),vec3f(.094,.641,.498),vec3f(.738,.718,.234),
            vec3f(.318,.916,.289),vec3f(.798,.433,.184),vec3f(.882,.256,.053),vec3f(.462,.076,.032),
            vec3f(.056,.691,.936),vec3f(.316,.891,.933),vec3f(1.,.318,.212));
        return pal[code/BLADE-1u];
    }
    if woody(code) {return vec3f(.29,.096,.027);}
    if code==BED {return vec3f(.49,.31,.132);}
    return vec3f(.32,.325,.348);
}
struct Illumination { key:vec3f, fill:vec3f, solar:f32, gaps:vec3f, transmitted:vec3f, underwater:vec3f }
// A Lambertian sees sky through a circular cone with sin(theta)=1/n.
// The integral of cosine over that cone is the same projected cap
// previously used to shadow the contact around a piece of gravel.
struct SubmergedFill { sky:vec3f, bed:vec3f }
fn below_plane(p:vec3f,depth:f32,d:vec3f)->SubmergedFill {
    let top=p+UP*(depth+.139);
    let exterior=incident_probe(top);
    let sky=angular(exterior,UP,top,probe_mix(top));
    let clearance=max(0.,p.y-valley_floor(p.xz));
    let below=p-UP*clearance;
    let c=below+d*((depth+clearance)/max(.03,d.y));
    let entry=beam_transmission(on_shadow_map(c));
    // Use the diffuse family of the wet sand as a finite floor.
    // The upward leg attenuates over its own distance. The caller
    // already accounts for depth from the interface to the receiver.
    let sand=mix(vec3f(.312,.239,.144),vec3f(.093,.081,.057),smoothstep(.14,.89,depth+clearance));
    let beam=key_rgb()*max(0.,sunlight().y)*entry;
    let down=exp(-clearance*(DOWNWELLING+EXTINCTION));
    let bed=Controls[5].y*down*sand*(.962*beam+sky);
    return SubmergedFill(.937*sky*(WATER_IOR*WATER_IOR),bed);
}
fn window_fill(l:SubmergedFill,n:vec3f)->vec3f {
    let cone=sphere_occlusion(clamp(n.y,-1.,1.),1./WATER_IOR);
    let k=mix(.289,cone,Controls[4].w);
    return mix(l.bed,l.sky,k);
}
fn illuminate(p:vec3f,n:vec3f,m:Tissue,v:vec3f,f:Patch,tag:u32,quality:u32)->Illumination {
    let thin=tag>=BLADE;
    let animal=tag>=25u*BLADE;
    let pixel=f.pixel;
    let separation=select(select(.052,cell_width()*.726,wilderness()),.016,animal);
    let sh=incident_probe(p+n*separation);
    let w=probe_mix(p);
    var d=sunlight();
    let is_wet=wilderness() && p.y<level() && sample_mode()!=CLAY;
    let wet=select(0.,smoothstep(0.,.012,level()-p.y),is_wet);
    var sun=0.;
    var tint=vec3f(0.);
    if wet<1. {
        let solar=sun_path(p,n,pixel,quality)*m.local_sun;
        sun=solar.w;
        tint=solar.rgb;
    }
    var beam=key_rgb();
    var indirect_tint=vec3f(1.);
    var underwater=vec3f(0.);
    if is_wet {
        let depth=level()-p.y;
        let refraction=ripple_focus(p,d,depth,pixel,clock_s());
        let flat=-refract(-d,UP,1./WATER_IOR);
        let refracted=normalize(mix(flat,refraction.light,Controls[8].y));
        let path=depth/max(.05,refracted.y);
        let entry=sun_path(p+path*refracted,UP,pixel,quality);
        let flux=(1.-dielectric_fresnel(d.y,1./WATER_IOR))*mix(1.,refraction.gain,Controls[8].y);
        let local=wet_shadow(p,n,refracted,min(quality,12u));
        tint=mix(tint,entry.rgb*m.local_sun*local,wet);
        sun=mix(sun,entry.w*m.local_sun*local,wet);
        underwater=vec3f(entry.w,local,flux*.25);
        d=normalize(mix(d,refracted,wet));
        beam*=mix(vec3f(1.),flux*exp(-path*DOWNWELLING),wet);
        indirect_tint=exp(-depth*DOWNWELLING);
    }
    let nl=dot(m.normal,d);
    let nd_mesh=dot(n,d);
    let front=max(0.,nl)*smoothstep(-.14,.08,nd_mesh);
    let back=max(0.,-nl);
    let key=m.body*front+m.transmission*back;
    let diffuse=angular(sh,m.normal,p,w)*m.body;
    var through=vec3f(0.);
    if thin && any(m.transmission>vec3f(0.)) {
        // Against a cliff the two sides of a leaf see different spaces.
        let back_light=incident_probe(p-n*separation);
        through=m.transmission*angular(back_light,-m.normal,p,w);
    }
    let film_nv=saturate(dot(m.water_normal,v));
    let sheen=.021+.979*fifth(1.-film_nv);
    let mirror_n=safe_unit(mix(m.normal,m.water_normal,m.film));
    let rough=mix(m.rough,m.water_rough,m.film);
    let reflected=glossy(sh,reflect(-v,mirror_n),p,w,rough);
    let f0=select(.034,.027,thin);
    var finish=0.;
    let spec_vis=smoothstep(-.05,.115,nd_mesh);
    if sun>0. && spec_vis>0. {
        let aspect=select(1.,1.+.51*Controls[7].z,thin);
        var spec=0.;
        if m.film<1. {spec=ggx(m.normal,d,v,max(.21,m.rough),f0,f.across,aspect);}
        var coat=0.;
        if m.film>0. {coat=ggx(m.water_normal,d,v,max(.145,m.water_rough),.021,f.across,mix(1.,aspect,.32));}
        finish=mix(spec,coat,m.film)*spec_vis;
    }
    let edge=fifth(1.-saturate(dot(m.normal,v)));
    let air_side=(f0+max(0.,1.-m.rough-f0)*edge)*(1.-.62*m.rough*m.rough);
    // The solar and aperture lobes already include Smith masking. For
    // the reflected probe, apply the view leg too. Unmasked ridges at
    // grazing angles otherwise go silver even inside a moss cushion.
    let nv=saturate(dot(mirror_n,v));
    let alpha2=rough*rough*rough*rough;
    let visible=2.*nv/max(.0001,nv+sqrt(nv*nv*(1.-alpha2)+alpha2));
    let mask=mix(1.,visible*m.cavity,select(0.,bend().w,wilderness()));
    let ambient_spec=mix(air_side,sheen,m.film)*reflected*mask;
    let energy=1.-mix(f0,mix(.022,sheen,.72),m.film);
    let direct=beam*sun*(key*energy+finish);
    var indirect=m.cavity*(diffuse+through)*energy+ambient_spec;
    // Keep the probe gather coherent across a leaf straddling the surface.
    // Diverging here on interpolated height lost positions and flat tags
    // on the dry side in Metal. Keep a 0.5 m buffer above level() so
    // straddling leaves remain coherent while dry upper canopy skips it.
    if wilderness() && thin && sample_mode()!=CLAY && p.y<level()+.5 {
        let h=max(0.,level()-p.y);
        let li=below_plane(p,h,d);
        let mat=window_fill(li,m.normal)*m.body+window_fill(li,-m.normal)*m.transmission;
        indirect=mix(indirect,m.cavity*mat*energy+ambient_spec,smoothstep(.002,.062,h)*.846);
        if tag/BLADE==25u && h>0. {
            // The silver platelets form a broad lobe. Dark pigment
            // attenuates the glint on the lateral stripe and dorsal bars.
            let x=reflect(-v,m.normal);
            let window=smoothstep(.18,.919,x.y);
            let bounce=mix(li.bed,li.sky,window);
            let bright=smoothstep(.047,.31,m.body.g);
            let sheen_rgb=vec3f(.848,.953,1.23)*bright;
            indirect+=sheen_rgb*bounce*.193;
        }
    }
    let gaps=indirect_tint*opening_light(p,n,m,v,quality);
    // Forward scatter in a leaf broadens the source. This term can
    // illuminate diffuse tissue but never makes a solar glint.
    let transmitted=beam*tint*key*(energy*m.cavity);
    return Illumination(direct+transmitted,indirect_tint*indirect+gaps,sun,gaps,transmitted,underwater);
}
fn visible_side(v:Hit,view:vec3f)->vec3f {
    let n=safe_unit(v.n);
    return select(n,-n,dot(view,n)<0. && v.tag>=BLADE);
}
@fragment fn bed_pixel(v:Hit)->@location(0) vec4f {
    var f=patch_at(v);
    f.pixel=max(f.pixel,1./120.);
    let depth=level()-v.p.y;
    var view=UP;
    var range_m=depth+.012;
    if diving() {
        if depth>.001 {discard;}
        let axis=apparent_eye()-v.p;
        view=safe_unit(axis);
        range_m=length(axis);
    }
    let n=visible_side(v,view);
    let m=tissue(v,n,f,view);
    let l=illuminate(v.p,n,m,view,f,v.tag,8u);
    return vec4f(l.key+l.fill,range_m);
}
@fragment fn mirror_pixel(v:Hit)->@location(0) vec4f {
    var f=patch_at(v);
    f.du=max(f.du,vec2f(.061));
    f.pixel=max(f.pixel,.008);
    if (v.p.y-level())*select(1.,-1.,diving())< -.002 {discard;}
    let e=eye();
    let axis=vec3f(e.x,2.*level()-e.y,e.z)-v.p;
    let view=safe_unit(axis);
    let n=visible_side(v,view);
    let m=tissue(v,n,f,view);
    let l=illuminate(v.p,n,m,view,f,v.tag,4u);
    return vec4f(l.key+l.fill,select(1.,length(axis),diving()));
}

struct Photo { @location(0) light:vec4f, @location(1) face:vec4f }
@fragment fn shade(v:Hit)->Photo {
    // Only the eye rays subdivide a pixel. Projected solar visibility and
    // reflection maps have their own pixel grids and get one sample each.
    var f=patch_at(v);
    f.pixel*=Controls[6].z;
    f.du*=Controls[6].z;
    let view=normalize(focused_origin()-v.p);
    let n=visible_side(v,view);
    let m=tissue(v,n,f,view);
    let l=illuminate(v.p,n,m,view,f,v.tag,16u);
    let total=l.key+l.fill;
    var shade_rgb=total;
    var ambient=l.fill;
    switch sample_mode() {
        case 1u: {shade_rgb=vec3f(1.);}
        case 3u: {shade_rgb=m.body;}
        case 4u: {shade_rgb=.5+.5*m.normal;}
        case 5u: {shade_rgb=vec3f(m.rough);}
        case 6u: {shade_rgb=l.key;ambient=vec3f(0.);}
        case 7u: {shade_rgb=l.fill;}
        case 9u: {shade_rgb=hue(v.tag);}
        case 10u: {shade_rgb=vec3f(m.film,m.green,1.-m.cavity);}
        case 11u: {shade_rgb=.5+.5*n;}
        case 12u: {shade_rgb=vec3f(l.solar);}
        case 15u: {shade_rgb=l.gaps;ambient=l.gaps;}
        case 21u: {shade_rgb=l.underwater;ambient=vec3f(0.);}
        case 18u: {shade_rgb=l.transmitted;ambient=vec3f(0.);}
        case 16u: {
            // Keep the high byte separate so no 16-bit integer has to
            // survive the mantissa of the half-float exposure buffer.
            let distance=u32(clamp(round(2048.*length(focused_origin()-v.p)),0.,65535.));
            let group=select(select(v.tag,172u,woody(v.tag)),191u+v.tag/BLADE,v.tag>=BLADE);
            shade_rgb=vec3f(f32(group),f32(distance>>8u),f32(distance&255u))/255.;
        }
        case 13u: {shade_rgb=select(vec3f(1.,0.,.35),vec3f(.01,.061,.014),all(abs(total)<vec3f(65000)));}
        default: {}
    }
    // Keep the three bands of indirect light. Contact cannot remove
    // the direct sunlight in the same pixel, even if it is another hue.
    let xy=oct(n);
    return Photo(vec4f(shade_rgb,xy.x),vec4f(ambient,xy.y));
}
