struct MeadowVertex { p:vec3f, across:vec3f, along:vec3f, shell:vec3f, uv:vec2f, form:u32, strip:u32 }
alias loft_type_MeadowVertex=MeadowVertex;
fn grass_rand(i:u32)->f32 {
    var x=i*747796405u+2891336453u;
    x=((x>>((x>>28u)+4u))^x)*277803737u;
    return f32(((x>>22u)^x)>>8u)/16777216.;
}
fn radial(a:f32)->vec3f {return vec3f(cos(a),0,sin(a));}
fn meadow_tuft(root:vec3f,seed:u32,size:f32,time:f32,vertex:u32)->MeadowVertex {
    let blade=vertex/30u; let tri=vertex%6u;
    let u=array<f32,6>(0,1,0,0,1,1)[tri];
    let t=(f32((vertex%30u)/6u)+array<f32,6>(0,0,1,1,0,1)[tri])*.2;
    let k=seed*211u+blade*7u;
    let r=grass_rand(k); let angle=6.2831853*grass_rand(k+1u);
    let dir=radial(angle); let up=vec3f(0,1,0);
    let phase=dot(root.xz,vec2f(1.8,.95))-time*1.6;
    let gust=.31+.22*sin(phase)+.13*sin(2.4*root.z-.8*time)+.065*sin(4.1*root.x-2.7*time);
    let wind=vec3f(gust,0,.21*gust);
    var h=.22+.26*r; var spread=.07+.24*grass_rand(k+2u);
    var w=.005+.007*grass_rand(k+3u);
    var form=0u;
    let accent=grass_rand(seed+511u)<.12 || seed==0u;
    if blade>=22u && blade<27u {form=1u;h*=.19;spread*=1.42;w*=.66;}
    let base=root+size*dir*(.015+.071*grass_rand(k+4u));
    let bend=(dir*spread+wind*h)*size;
    let lift=up*size*h;
    var p=base+lift*(t-.35*t*t)+bend*t*t;
    var along=normalize(lift*(1.-.7*t)+2.*bend*t);
    var across=normalize(cross(along,radial(angle+.4*sin(t*2.+angle))));
    p+=across*(2.*u-1.)*w*size*pow(max(.0001,1.-t),.68)*(.68+.36*sin(3.14*t));
    if blade>=27u && accent && grass_rand(seed+349u)>.54 {
        // Five overlapping pairs of awned spikelets along a bent flowering culm.
        let stalk=up*(.56+.29*grass_rand(seed+77u))*size;
        let lean=(wind*.28+radial(f32(seed%47u))*.16)*size;
        let axis=normalize(stalk+2.*lean);
        let lateral=normalize(cross(axis,radial(f32(seed%23u))));
        let member=blade-27u;
        if member==0u {
            p=root+stalk*t+lean*t*t+lateral*(u-.5)*.004*size;
        } else {
            let rank=f32(member-1u)*2.+f32((vertex%30u)/15u);
            // Five fan triangles describe a plump glume tapering to an awn.
            let local=vertex%15u;
            let rim=array<vec2f,6>(vec2f(0,0),vec2f(-.5,.23),vec2f(-.26,.55),
                vec2f(0,1),vec2f(.37,.42),vec2f(0,0));
            let profile=select(rim[local/3u+u32(local%3u==2u)],vec2f(0,.29),local%3u==0u);
            let part=profile.y;
            let at=.64+.045*rank;
            let outDir=lateral*select(-1.,1.,u32(rank)%2u==0u);
            p=root+stalk*at+lean*at*at+size*(part*(axis*.078+outDir*.034)
                +lateral*profile.x*.016);
        }
        along=axis;across=lateral;form=6u;
    } else if blade>=27u && accent {
        let stem=up*(.35+.29*grass_rand(seed+81u))*size;
        let drift=wind*.23*size;
        let head=root+stem+drift;
        if blade==27u {
            p=root+stem*t+drift*t*t+across*(u-.5)*.004*size;
            along=normalize(stem+drift*2.*t);form=2u;
        } else if blade<31u {
            let leafDir=radial(f32(blade-28u)*2.0944+f32(seed%16u));
            across=cross(up,leafDir); along=normalize(leafDir+(.08+.4*sin(f32(blade)))*up);
            let heart=pow(max(.00001,sin(3.14159*t)),.65)*(.40+.83*t);
            p=root+stem*.72+drift*.5184+size*(along*t*.11+across*(2.*u-1.)*heart*.049+up*(.016*sin(t*3.14)+.012*abs(2.*u-1.)*heart));
            form=3u;
        } else {
            // Triangle fan folded into five paired petals around the stem tip.
            let sector=(vertex%30u)/3u;
            let rim=f32(tri%3u!=0u);
            let corner=sector+u32(tri%3u==2u);
            let a=f32(corner)*.62831853;
            p=head+size*rim*(radial(a)*select(.035,.024,corner%2u==1u)+up*(.011+.012*sin(a+.8)+.006*cos(5.*a)));
            along=vec3f(0,0,1);across=vec3f(1,0,0);form=4u;
            return MeadowVertex(p,across,along,up,vec2f(0,rim),form,0u);
        }
    }
    return MeadowVertex(p,across,along,normalize(up*.72+dir*.65),vec2f(u,t),form,u32(grass_rand(k+5u)*8.));
}

// Include materials/layers.wgsl alongside this fragment for the thin-sheet BSDF.
fn meadow_light(v:MeadowVertex,ink:vec4f,surf:vec4f,eye:vec3f,key:vec3f,radiance:vec3f,sky_fill:vec3f,vis:f32)->vec3f {
    let along=normalize(v.along);let across=normalize(v.across);
    let raw=normalize(cross(across,along));let side=select(-1.,1.,dot(raw,eye)>0.);
    let n=normalize(raw*sqrt(max(.001,1.-dot(surf.xy,surf.xy)))+across*surf.x+along*surf.y)*side;
    let shell=normalize(v.shell);
    let proxy=normalize(n*.55+shell*.45);
    let t=v.uv.y;let ao=.12+.88*smoothstep(.03,.88,t);
    let shaft=.66+.34*sin(v.p.z*2.8+v.p.x*1.45+.6*sin(v.p.x*2.6));
    var color:vec3f;
    switch v.form {
      case 0u: {
        let dry=smoothstep(.51,.98,.52+.31*sin(v.p.x*2.6+v.p.z*.74)+.19*sin(v.p.z*1.74));
        let trans=mix(vec3f(.39,.66,.065),vec3f(.89,.54,.09),dry)*exp(-surf.w*vec3f(8.,3.4,15.));
        let leaf=SlabSurface(n,proxy,mix(ink.rgb,ink.rgb*vec3f(2.8,1.05,.75),dry),trans,surf.z,.08,1.-saturate(surf.w/.53),saturate(dot(n,eye)));
        let incident=radiance*shaft*(.14+.86*vis);
        color=slab_direct(leaf,eye,key,incident)*ao+
            slab_ibl(leaf,sky_fill,sky_fill*vec3f(.35,.29,.13),ao)*(.29+.71*ao);
        let forwardLobe=pow(saturate(dot(eye,-key)),9.);
        color+=incident*trans*(.12+.45*forwardLobe)*(.1+.9*t*t)*ao;
        // Resolved water reflects the bright horizon even between solar glints.
        let refl=reflect(-eye,n);
        let fresnel=.020+.98*pow(1.-saturate(dot(n,eye)),5.);
        let waterSky=mix(vec3f(.038,.07,.013),vec3f(.72,.84,.94),smoothstep(-.06,.10,refl.y));
        color=mix(color,color*.74+waterSky*fresnel+.11*pow(saturate(n.y),8.)*ink.rgb,ink.a);
        color+=ink.a*vis*(
            radiance*1.4*pow(saturate(dot(refl,key)),190.));
      }
      case 1u: {color=vec3f(.128,.069,.025)*(.5+.6*t+.5*abs(dot(raw,key)));}
      case 2u: {color=vec3f(.073,.19,.035)*(.5+t);}
      case 3u: {
        let badge=1.-smoothstep(.025,.10,abs(t-.55-.31*abs(v.uv.x-.5)));
        let ribs=pow(max(0.,cos(45.*t-9.*abs(2.*v.uv.x-1.))),12.);
        color=mix(vec3f(.025,.13,.039),vec3f(.23,.32,.11),badge*.63)*(.74+.42*t+.16*ribs);
        color*=1.+.23*(2.*v.uv.x-1.);
      }
      case 4u: {color=mix(vec3f(.91,.42,.046),vec3f(1.3,.98,.83),smoothstep(.16,.50,t));}
      case 6u: {color=mix(vec3f(.19,.108,.035),vec3f(.65,.45,.128),.27+.56*t);}
      default: {
        let site=v.p.xz*19.;let cell=vec2i(floor(site));let local=fract(site);
        color=vec3f(.031,.022,.012);
        for(var j=-1;j<=1;j++){for(var i=-1;i<=1;i++){
            let k=vec2u(cell+vec2i(i,j));let seed=k.x*7919u+k.y*5323u;
            let delta=local-vec2f(vec2i(i,j))-vec2f(grass_rand(seed),grass_rand(seed+1u));
            let dir=radial(6.283*grass_rand(seed+2u)).xz;
            let a=dot(dir,delta);let b=dot(vec2f(-dir.y,dir.x),delta)-.16*a*a;
            let width=.028*(1.-smoothstep(.0,.83,abs(a)));
            let straw=(1.-smoothstep(width,width+.018,abs(b)))*(1.-smoothstep(.75,.84,abs(a)));
            color=mix(color,vec3f(.103,.064,.028)*(.70+.60*grass_rand(seed+3u)),straw);
        }}
      }
    }
    if v.form!=0u {color*=.32+.68*vis;}
    return color;
}
