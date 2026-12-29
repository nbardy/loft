{{CANOPY}}
{{WATER}}
{{SITE}}
{{GEOMETRY}}
{{TYPES}}
{{LAYERS}}
{{VOLUME}}
{{SURFACE}}
{{DFG}}
{{OPENPBR}}
{{MICRO}}
{{GLINT}}
@group(3) @binding(5) var DfgLut:texture_2d<f32>;
{{FLAME}}
@group(1) @binding(0) var<storage,read> Patches:array<Patch>;
@group(1) @binding(1) var<storage,read> Nodes:array<Node>;
@group(1) @binding(2) var<storage,read> Leaves:array<Patch>;
@group(1) @binding(3) var AtlasAlbedoAO:texture_2d<f32>;
@group(1) @binding(4) var AtlasNormalRT:texture_2d<f32>;
@group(3) @binding(4) var CreekSurface:texture_2d<f32>;
fn water_optics(p:vec3f)->vec3f {
    let size=vec2i(textureDimensions(CreekSurface));
    let pos=clamp(bed_chart(p.xz)*vec2f(size)-.5,vec2f(0),vec2f(size-1));
    let q=vec2i(floor(pos));let one=min(q+1,size-1);let f=fract(pos);
    let a=mix(textureLoad(CreekSurface,q,0),textureLoad(CreekSurface,vec2i(one.x,q.y),0),f.x);
    let b=mix(textureLoad(CreekSurface,vec2i(q.x,one.y),0),textureLoad(CreekSurface,one,0),f.x);
    let wave=mix(a,b,f.y);
    let phase=dot(p.xz,vec2f(161.,103.))+1.4*sin(16.*p.z)+frame.eye.w*2.;
    let ripple=.000073*cos(phase)*vec2f(161.,103.+22.4*cos(16.*p.z));
    let cell=p.xz*136.+.21*vec2f(sin(67.*p.z),sin(54.*p.x));
    let ring=1.-smoothstep(.044,.17,abs(length(fract(cell)-.5)-.34));
    return vec3f(wave.xy+ripple,wave.z*(.32+.68*ring));
}
{{RAYS}}
// Red is depleted first. Extinction applies to both the sun and the eye.
// Suspended particles scatter the diffuse sky into a camera segment. The
// constant-source integral vanishes at zero depth and saturates in deep water.
fn creek_transmittance(metres:f32)->vec3f {
    return exp(-max(0.,metres)*vec3f(1.08,.48,.59));
}
fn creek_scatter(tr:vec3f)->vec3f {
    return vec3f(.019,.111,.079)*(1.-tr);
}

// Project the solar disc, incoming sky directions and suspended droplets
// onto the same opening in the crown. Positions and radii are in metres.
const CROWN_HEIGHT=8.7;
const CLEARING_CENTER=vec2f(-3.32,-3.76);
const CLEARING_RADIUS=vec2f(1.53,1.94);
fn crown_gap(q:vec2f)->f32 {
    let r=length((q-CLEARING_CENTER)/CLEARING_RADIUS);
    // Hanging foliage interrupts only the rim. A clear core keeps the key on
    // the fern and the front of the plinth instead of mottling every surface.
    let edge=r+.38*(fb(q*1.37)-.5)*smoothstep(.22,.85,r);
    let core=1.-smoothstep(.18,1.12,edge);
    // A narrow torn edge of the crown admits broken light across the
    // cut bank. Project it through the very same aperture as the key.
    let notch=length((q-vec2f(-5.71,-2.77))/vec2f(1.28,1.85));
    let lace=smoothstep(.30,.64,fb(q*2.41));
    return max(core,.21*lace*(1.-smoothstep(.18,1.12,notch)));
}
fn clearing(p:vec3f)->f32 {
    let sun=sun_axis();
    return crown_gap(p.xz+sun.xz*((CROWN_HEIGHT-p.y)/sun.y));
}
fn sun_flux(gap:f32)->vec3f {return vec3f(10.6,8.37,4.65)*(.012+gap);}
fn foam_surface(n:vec3f)->SurfaceClosure {
    return surface_closure(n,vec3f(.77,.82,.80),.85,1.,0.,0.,0.);
}
fn sky_at(origin:vec3f,d:vec3f)->vec3f {
    // Above the modelled branches a second storey filters the broad skylight.
    // A miss at grazing elevation sees distant trees, even along a reflection.
    let horizon=smoothstep(-.09,.32,d.y);
    let distant=vec3f(.046,.089,.075);
    let canopy=fb(8.6*d.xz/(.64+max(0.,d.y))+.19*origin.xz);
    let leaf=smoothstep(.22,.79,canopy);
    let diffuse=vec3f(.56,.70,.78)*(.51+.57*leaf)*(.74+.37*max(0.,d.y));
    var L=mix(distant,diffuse,horizon);
    if d.y>.035 && origin.y<CROWN_HEIGHT {
        let q=origin.xz+d.xz*((CROWN_HEIGHT-origin.y)/d.y);
        // Give broken sky above the upstream water a longer, cooler reflection.
        let edge=(q.x-creek(q.y))*.29;
        let bend=exp(-edge*edge)*smoothstep(6.,13.,-q.y)*(1.-smoothstep(17.,27.,-q.y));
        L+=bend*vec3f(.40,.66,.72)*(.32+.68*leaf);
        L+=crown_gap(q)*vec3f(2.72,2.94,3.03);
    }
    return L;
}
// The air is clear close to the lens. Mist collects over the shaded upstream
// bend, separating overlapping trees without a grey veil over the near bank.
fn creek_air(origin:vec3f,d:vec3f,dist:f32)->vec4f {
    let ds=min(dist,38.)/12.;var tr=1.;var glow=vec3f(0);
    for(var i=0u;i<12u;i++){
        let p=origin+((f32(i)+.5)*ds)*d;
        let dx=p.x-creek(p.z);
        let low=exp(-.088*dx*dx)*(1.-smoothstep(1.4,6.8,p.y));
        let bend=smoothstep(2.3,9.5,-p.z);
        let damp=low*(.16+.84*bend);
        let fog=exp(-ds*(.004+.054*damp));
        let ambient=mix(vec3f(.037,.064,.068),vec3f(.149,.255,.232),damp);
        let shaft=vec3f(.63,.48,.25)*clearing(p);
        glow+=tr*(1.-fog)*(ambient+shaft);tr*=fog;
    }
    return vec4f(glow,tr);
}
// The length of screen-Y's world-space row is cot(vertical FOV / 2).
// Use full film height even when tracing a native crop of that film.
fn pixel_angle(height:f32)->f32 {
    let vp=frame.view_proj;
    return 2./(height*length(vec3f(vp[0].y,vp[1].y,vp[2].y)));
}
// Packed levels are independent periodic 256 mm patches. Both moments must use the
// same coverage weights or the recovered subpixel slope variance can become negative.
struct Texel { pigment_sky:vec4f, slope_moment_height:vec4f }
fn mip_sample(tile:u32,chart:vec2f,level:u32)->Texel {
    let side=512u>>level;
    let pos=fract(chart/.256)*f32(side)-.5;
    let base=vec2i(floor(pos));let f=fract(pos);
    let origin=vec2i(vec2u(1024u-2u*side,512u*tile));
    var t:Texel;
    for(var j=0u;j<4u;j++){
        let corner=vec2i(vec2u(j&1u,j>>1u));
        let xy=origin+((base+corner)&vec2i(i32(side)-1));
        let w=select(1.-f,f,corner!=vec2i(0));
        t.pigment_sky+=w.x*w.y*textureLoad(AtlasAlbedoAO,xy,0);
        t.slope_moment_height+=w.x*w.y*textureLoad(AtlasNormalRT,xy,0);
    }
    return t;
}
struct MaterialMap { color:vec3f, tilt:vec3f, width4:f32, sky:f32 }
fn chart_map(tile:u32,chart:vec2f,x:vec3f,y:vec3f,n:vec3f,v:vec3f,fp:f32)->MaterialMap {
    let lod=clamp(log2(max(fp,.0005)/.0005),0.,9.);
    let level=u32(lod);let side=512u>>level;
    let address=vec2i(vec2u(1024u-2u*side,512u*tile))+vec2i(fract(chart/.256)*f32(side));
    // Single-step relief parallax, faded as the ray footprint exceeds the relief.
    let h=.001*textureLoad(AtlasNormalRT,address,0).w;
    let uv=chart+h*(1.-smoothstep(.003,.015,fp))*vec2f(dot(x,v),dot(y,v))/max(.32,dot(n,v));
    let a=mip_sample(tile,uv,level);let b=mip_sample(tile,uv,min(9u,level+1u));
    let c=mix(a.pigment_sky,b.pigment_sky,fract(lod));
    let g=mix(a.slope_moment_height,b.slope_moment_height,fract(lod));
    return MaterialMap(c.rgb,x*g.x+y*g.y,max(.0001,g.z-.5*dot(g.xy,g.xy)),c.a);
}
fn rock_plane(tile:u32,p:vec3f,n:vec3f,v:vec3f,fp:f32,k:u32)->MaterialMap {
    let axes=array<vec3f,3>(vec3f(1,0,0),vec3f(0,1,0),vec3f(0,0,1));
    let x=axes[(k+1u)%3u];let y=axes[(k+2u)%3u];
    return chart_map(tile,vec2f(dot(p,x),dot(p,y))+.071*f32(k),x,y,n,v,fp);
}
fn box_map(tile:u32,p:vec3f,n:vec3f,v:vec3f,fp:f32)->MaterialMap {
    let a=abs(n);let major=select(select(0u,1u,a.y>a.x),2u,a.z>max(a.x,a.y));
    let k=(major+1u)%3u;let j=(major+2u)%3u;
    let minor=select(k,j,a[j]>a[k]);
    let w=.5*smoothstep(.62,1.,a[minor]/max(a[major],.001));
    let first=rock_plane(tile,p,n,v,fp,major);
    if w==0. {return first;}
    let second=rock_plane(tile,p,n,v,fp,minor);
    return MaterialMap(mix(first.color,second.color,w),mix(first.tilt,second.tilt,w),
        mix(first.width4,second.width4,w),mix(first.sky,second.sky,w));
}
// At a silhouette a resolved microfacet can turn away from the viewer.
// Keep it on the visible side of the tangent plane; flipping the entire
// perturbed normal would send lighting and secondary rays into solid rock.
fn relief_normal(raw:vec3f,tilt:vec3f,v:vec3f)->vec3f {
    let perturbed=normalize(raw+tilt-raw*dot(raw,tilt));
    // Solid substrates retain their exterior even when interpolation turns
    // their coarse normal past the silhouette of the intersected triangle.
    return normalize(perturbed+v*max(0.,.015-dot(perturbed,v)));
}
{{COLONIES}}
struct ForestFinish {
    film:f32, film_n:vec3f, mica_uv:vec2f, footprint:f32,
    tissue_mm:f32, absorption:vec3f, scatter:f32, radius_mm:f32, velvet:f32
}
fn shade_material(id:u32,m:u32,p:vec3f,n0:vec3f,uv:vec2f,v:vec3f,fp:f32,finish:ptr<function,ForestFinish>)->SurfaceClosure {
    let organ=u32(Patches[id].n[0].w)/16u;
    let n=select(-n0,n0,dot(v,n0)>=0.);
    if m==WATER {return surface_closure(n,vec3f(.25,.19,.10),.055,1.,1.,0.,0.);}
    if m==BRONZE {var s=surface_closure(n,vec3f(.044,.028,.012),.37,1.,.61,0.,0.);s.f0=vec3f(.21,.098,.033);return s;}
    if m==BEARD {
        let tip=smoothstep(.22,.93,uv.y);
        return surface_closure(n,mix(vec3f(.034,.054,.013),vec3f(.119,.141,.046),tip),.84,.38,.06,.34,.16);
    }
    if m==TURF {
        // Small gas caps above the water use the same substrate ID in both integrators.
        if id>=WAKE {return surface_closure(n,vec3f(.59,.66,.65),.19,.65,.48,.14,0.);}
        let field=box_map(2u,p,n0,v,fp);
        let damp=smoothstep(.25,.73,grain3(p*5.4+.62*grain3(p*13.)));
        let pigment=field.color*mix(vec3f(.73,.84,.67),vec3f(1.16,1.06,.81),damp)
            *select(vec3f(.93,1.04,.89),vec3f(1.18,1.08,.71),uv.x>.5)*field.sky;
        let gn=relief_normal(n0,field.tilt,v);
        return surface_closure(gn,pigment,pow(min(1.,field.width4),.25),.55,.065,.09,.20);
    }
    if m==MOSS {
        let dry=uv.x>.5;let tip=smoothstep(.44,.95,uv.y);
        let col=select(mix(vec3f(.014,.039,.007),vec3f(.201,.300,.052),tip),
            mix(vec3f(.039,.055,.009),vec3f(.298,.285,.062),tip),dry);
        let moisture=grain3(p*6.3+.81*grain3(p*15.));
        let hue=mix(vec3f(.58,.72,.70),vec3f(1.28,1.10,.60),smoothstep(.30,.69,moisture));
        (*finish).velvet=.28+.38*tip;
        return surface_closure(n,col*hue*(.73+.42*rnd(organ)),.69,.29,.08,.43,.22);
    }
    if id>=MACRO {
        if m==HEART {
            let tone=rnd(organ+29u);let fibre=sin(31.*uv.x+1.8*sin(4.*uv.y));
            var col=mix(vec3f(.060,.027,.011),vec3f(.212,.100,.032),tone);
            if id>=TIMBER {col=mix(vec3f(.071,.032,.016),vec3f(.31,.218,.135),tone*.72+.25*uv.y);}
            return surface_closure(n,col*(.91+.09*fibre),.72,1.,.09,0.,0.);
        }
        if m==BARK {
            let stem=Patches[id];let axis=normalize(stem.p[3].xyz);
            let f=chart_map(0u,vec2f(.008*uv.x,dot(p-stem.p[0].xyz,axis)),stem.p[1].xyz/max(.001,length(stem.p[1].xyz)),axis,n,v,fp);
            return surface_closure(n,f.color*f.sky,pow(min(1.,f.width4),.25),.8,.09,0.,0.);
        }
        let tone=rnd(organ+31u);let spent=(7u*organ+12u)%25u<3u;
        var col=mix(vec3f(.017,.052,.012),vec3f(.126,.217,.032),tone);
        var rough=.33;var thick=.30;
        if m==FERN {
            col=mix(vec3f(.012,.045,.013),vec3f(.078,.180,.033),tone);
            rough=.24;thick=.37;
            col=mix(col,vec3f(.181,.080,.024),f32(spent));
        }
        if m==FAN {col=(.73+.53*tone)*vec3f(.027,.084,.047);rough=.54;thick=.41;}
        // Foliage-study v2 tissue on the actual blade chart. Fade fine
        // lateral veins into their area mean when the pixel covers a pinna.
        let span=select(.062,select(.022,.008,m==FAN),m==FERN || m==FAN);
        let blur=clamp(fp/span,.006,.5);
        let across=abs(uv.x-.5);
        let mid=(1.-smoothstep(.015,.04+blur,across))*min(1.,.065/blur);
        let phase=fract((uv.y-.52*across)*7.+.5)-.5;
        let side=(1.-smoothstep(.025,.15,abs(phase)))*(1.-smoothstep(.025,.14,blur));
        let rib=max(mid,.72*side);
        (*finish).tissue_mm=mix(.22+.08*tone,1.0+.60*mid,rib);
        (*finish).absorption=select(vec3f(.23,.54,.062),vec3f(.125,.445,.040),m==FERN || m==FAN);
        (*finish).radius_mm=select(.59,.71,m==FERN || m==FAN);
        (*finish).scatter=select(.62,.33,spent && m==FERN);
        let wax=select(.24,.39,m==FERN && !spent);
        var s=surface_closure(n,col*(.90+.16*uv.y)*(1.-.23*rib),rough,thick,wax,.64,0.);
        // The broad sky and the sampling proposal use a hemispherical approximation.
        // Direct rays below retain the true angle-dependent path through the blade.
        s.through=.32*(*finish).scatter*pow((*finish).absorption,vec3f((*finish).tissue_mm/(*finish).radius_mm));
        return s;
    }
    if m==BARK || m==CEDAR || m==HEART {
        var axis=UP;var across=safeunit(cross(n0,axis));var height=p.y;
        var circumference=TURN*stand_seed(organ).w;
        if id>=CHARTS[9].x && id<CHARTS[10].x {
            // Measure the section and stem axis from this branch's welded rings.
            let grid=CHARTS[9];let first=grid.x+((id-grid.x)/(grid.y*grid.z))*(grid.y*grid.z);
            let root=Patches[first];let crown=Patches[first+(grid.z-1u)*grid.y];
            let a=.5*(root.p[0].xyz+Patches[first+grid.y/2u].p[0].xyz);
            let b=.5*(crown.p[3].xyz+Patches[first+(grid.z-1u)*grid.y+grid.y/2u].p[3].xyz);
            axis=safeunit(b-a);across=safeunit(cross(axis,n0));height=dot(p-a,axis);
            circumference=TURN*distance(a,root.p[0].xyz);
        }
        if organ>=4096u {circumference=.048;}
        let sculpted=id>=CHARTS[5].x && id<CHARTS[8].x;
        // Close a whole number of 256 mm fibre tiles around the welded seam.
        if sculpted {circumference=.256*max(1.,round(circumference/.256));}
        let strip=grain3(p*vec3f(15,.92,15));
        let chart=vec2f(uv.x*circumference+.011*(strip-.5),height)+.256*vec2f(rnd(organ),rnd(organ+42u));
        let f=chart_map(0u,chart,across,axis,n,v,fp);
        let moss=(1.-smoothstep(.24,2.3,p.y-terrain(p.xz)))*smoothstep(.38,.67,grain3(p*vec3f(4,1.4,4))+.14*n0.y);
        let exposed=smoothstep(.31,.76,strip);
        // Scanned bark carries its own plate/fissure value range; keep the exposed-strip lift
        // and silver ridges as a light glaze so they do not paint vertical smears over it.
        var col=f.color*mix(vec3f(.92,.97,1.01),vec3f(1.13,1.17,1.19),exposed)*mix(.50,1.,f.sky);
        let ridge=smoothstep(.42,.80,.65*strip+.35*f.sky);
        let silver=vec3f(.28,.216,.157)*(.66+.44*f.sky);
        col=mix(col*(.74+.26*f.sky),silver,.30*ridge);
        if sculpted && m==CEDAR {
            let fissure=uv.y; // Barycentric cavity of the actual displaced vertices.
            let weathered=vec3f(.255,.194,.147)*(.61+.62*f.sky);
            let outer=mix(col*vec3f(1.11,1.015,.94),weathered,(.19+.28*exposed)*(1.-fissure));
            let cinnamon=mix(vec3f(.065,.030,.016),vec3f(.123,.061,.031),f.sky);
            col=mix(outer,cinnamon,.44*fissure)*mix(1.,.91,fissure);
        }
        if m==HEART {col*=vec3f(1.31,.87,.68);}
        col=mix(col,vec3f(.028,.054,.010)*(.62+.70*strip),moss*.86);
        let bn=relief_normal(n0,.94*f.tilt,v);
        return surface_closure(bn,col,pow(min(1.,f.width4),.25),1.,.11,0.,.06*moss);
    }
    let soil=m==SOIL;let lamp=m==CARVED;let peb=m==STONE && organ>=112u;
    let broad=grain3(p*4.2);let coord=p+vec3f(.024,.033,.029)*broad;
    let wet=smoothstep(.21,.78,grain3(p*select(vec3f(11.4),vec3f(20,2.7,20),lamp || soil)+.73*broad))*(.7+.3*(1.-max(0.,n0.y)));
    var cover=0.;
    if soil {cover=soil_cover(p,n0);}
    else if !peb {cover=stone_cover(p,n0,uv,organ,lamp);
        if organ==0u && !lamp {cover=max(cover,smoothstep(.01,.45,face_mat(uv)));}
    }
    var col=vec3f(0);var grad=vec3f(0);var width4=0.;
    if cover<1. {
        let scale=select(.256/1.8,1.,soil);
        let base=box_map(select(1u,3u,soil),coord*scale,n0,v,fp*scale);
        // The scanned rock already holds its mottling; a broad ±21 % swing plus a cool
        // wash read as camouflage blotches across the boulder faces.
        col=base.color*select(.91+.18*broad,.81+.42*broad,soil)*mix(.53,1.,base.sky);
        if !soil {
            // Preserve a quiet mineral fabric over the much larger chipped planes.
            let fabric=grain3(p*168.)-.5;
            col*=1.+.055*fabric*(1.-smoothstep(.001,.006,fp));
            let cool=vec3f(.224,.219,.197)*(.80+.30*broad);
            col=mix(col,cool,select(.06,.22,lamp));
            let lichen=smoothstep(.64,.79,grain3(p*26.)+.10*(broad-.5));
            col=mix(col,vec3f(.251,.268,.204),.25*lichen);
            if !peb && !lamp {
                // Contact shadow comes from the displaced geometry. Let moisture
                // follow the waterline instead of painting a ring through the rock.
                let damp=1.-smoothstep(.025,.34,p.y-creek_wave(p.xz).x+.05*(broad-.5));
                let grain=grain3(vec3f(p.x,3.*p.y+.47*p.x,p.z)*9.);
                col*=mix(vec3f(.95,.85,.72),vec3f(.61,.60,.51),damp)*(.81+.38*grain);
            }
            if peb {col*=mix(vec3f(.48,.55,.59),vec3f(1.13,1.08,.92),rnd(organ+88u));}
        }
        grad=base.tilt;width4=base.width4;
    }
    if cover>0. {
        let moss=box_map(2u,coord,n0,v,fp);
        let fresh=.69*grain3(p*4.8+.53*broad)+.31*grain3(p*16.);
        let velvet=moss.color*mix(vec3f(.49,.75,.71),vec3f(1.09,1.04,.66),smoothstep(.31,.69,fresh))*moss.sky;
        col=mix(col,velvet*select(.76,.93,lamp),cover);grad=mix(grad,moss.tilt,cover);width4=mix(width4,moss.width4,cover);
    }
    let bent=relief_normal(n0,grad,v);
    let polish=select(1.,.58,lamp && n0.y<-.35);
    var s=surface_closure(bent,col,polish*pow(min(1.,width4),.25),1.,mix(.20+.21*wet,.045,cover),0.,.17*cover);
    (*finish).velvet=.31*cover;
    if m==STONE && cover<1. {
        let bank=1.-smoothstep(.8,2.25,abs(p.x-creek(p.z)));
        let level=creek_wave(p.xz).x;
        let film=bank*(1.-cover)*(1.-smoothstep(.05,.47,p.y-level-.10*(broad-.5)));
        if film>.001 {
            var coat=openpbr_defaults();
            coat.base_color=s.body;coat.roughness_x=s.rough;coat.roughness_y=s.rough;
            coat.coat_weight=film;coat.coat_darkening=1.;coat.coat_ior=1.333;
            let basis=leaf_basis(bent);
            coat.coat_normal=transpose(basis)*relief_normal(n0,.08*grad,v);
            (*finish).film_n=basis*coat.coat_normal;(*finish).film=film;
            (*finish).mica_uv=vec2f(p.x+.37*p.z,p.y+.81*p.z);(*finish).footprint=fp;
            s.body*=op_coat_darkening(coat,DfgLut,saturate(dot((*finish).film_n,v)));
        }
    }
    s.f0=vec3f(mix(.042,.0204,wet));return s;
}
fn forest_eval(s:SurfaceClosure,finish:ForestFinish,v:vec3f,l:vec3f)->vec3f {
    if finish.tissue_mm>0. && dot(s.n,l)<0. {
        var tissue=micro_surface_default(s.body,s.n);
        tissue.thickness_mm=finish.tissue_mm;tissue.sss_color=finish.absorption;
        tissue.sss_weight=finish.scatter;tissue.sss_radius_mm=finish.radius_mm;
        return (1.-s.coat)*micro_thin_transmission(tissue,s.n,v,l);
    }
    if finish.film>0. {
        let basis=transpose(leaf_basis(finish.film_n));let wo=basis*v;let wi=basis*l;
        if wi.z>0. && wo.z>0. {
            let alpha=vec2f(.16*.16);
            let film=wi.z*eval_multiscatter_ggx(wo,wi,alpha,vec3f(.02037),vec3f(1));
            let mica=glint_eval(GlintParams(.36,19.,.09,vec3f(.12)),wo,wi,finish.mica_uv,finish.footprint);
            return (1.-.08*finish.film)*surface_eval(s,v,l)+finish.film*(film+.015*min(vec3f(.45),wi.z*mica));
        }
    }
    if finish.velvet>0. && dot(s.n,l)>0. {
        let basis=transpose(leaf_basis(s.n));var sheen:OpenPbrBsdf;
        sheen.v=basis*v;sheen.v.z=saturate(sheen.v.z);
        sheen.p.sheen_ltc=true;sheen.p.sheen_roughness=.54;
        sheen.sheen_scale=vec3f(.19,.18,.063)*finish.velvet*op_zeltner_albedo(sheen.v.z,.54);
        return (1.-sheen.sheen_scale)*surface_eval(s,v,l)+dot(s.n,l)*eval_sheen(sheen,basis*l);
    }
    if dot(s.n,l)<=0. || dot(s.through,s.through)<.00002 {return surface_eval(s,v,l);}
    let nl=clamp(dot(s.n,l),0.,1.);
    let basis=leaf_basis(s.n);let wo=transpose(basis)*v;let wi=transpose(basis)*l;
    let alpha=max(vec2f(.001),vec2f(s.rough*s.rough));
    // OpenPBR energy-preserving rough diffuse and dielectric GGX share the sheet's front budget.
    return nl*((1.-s.coat)*eval_eon_diffuse(wo,wi,s.body,.31)+s.coat*eval_multiscatter_ggx(wo,wi,alpha,s.f0,vec3f(1)));
}
fn lantern_nee(p:vec3f,s:SurfaceClosure,finish:ForestFinish,v:vec3f,xi:vec2f)->vec3f {
    let delta=firelight()-p;let rr=dot(delta,delta);if rr>4. {return vec3f(0);}
    let d=normalize(delta);let side=normalize(cross(d,select(UP,vec3f(1,0,0),abs(d.y)>.95)));
    let r=.033*sqrt(xi.x);let ray=delta+r*(side*cos(TURN*xi.y)+cross(d,side)*sin(TURN*xi.y));
    let l=normalize(ray);let value=forest_eval(s,finish,v,l);if dot(value,value)<1.e-9 {return vec3f(0);}
    if scene_hit(p+l*.0009,l,max(.001,length(ray)-.014),true).id!=EMPTY {return vec3f(0);}
    return value*vec3f(.376,.143,.025)/max(.008,rr);
}
