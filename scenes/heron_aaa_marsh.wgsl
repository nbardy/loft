// Analytic Vis64 hits carry ray distance in their second word. Shaded custom
// draws already occupy ColorHdr; only the analytic surfaces need moon reception.
{{SHADOW_PCF}}
@group(2) @binding(0) var hdr_tex: texture_2d<f32>;
@group(2) @binding(1) var vis_tex: texture_2d<u32>;

@vertex fn vs_marsh(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
    let p=array<vec2f,3>(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3));
    return vec4f(p[i],0,1);
}
fn hash21(p:vec2f)->f32 {
    var h=fract(vec3f(p.xyx)*vec3f(.1031,.1093,.0973));
    h+=dot(h,h.yzx+33.33);
    return fract((h.x+h.y)*h.z);
}
fn mineral(p:vec2f)->f32 {
    let cell=floor(p);let f=fract(p);let u=f*f*(3.-2.*f);
    return mix(mix(hash21(cell),hash21(cell+vec2f(1,0)),u.x),
               mix(hash21(cell+vec2f(0,1)),hash21(cell+vec2f(1,1)),u.x),u.y);
}
fn sample_tangent(p:vec3f,id:u32,px:vec2i,stride:vec2i,limit:vec2i)->vec3f {
    let l=clamp(px-stride,vec2i(0),limit);let r=clamp(px+stride,vec2i(0),limit);
    let left=textureLoad(vis_tex,l,0).xy;let right=textureLoad(vis_tex,r,0).xy;
    let dl=p-(frame.eye.xyz+loft_ray(vec2f(l)+.5)*bitcast<f32>(left.y));
    let dr=frame.eye.xyz+loft_ray(vec2f(r)+.5)*bitcast<f32>(right.y)-p;
    let a=left.x==id && any(l!=px);let b=right.x==id && any(r!=px);
    if a && b {return select(dr,dl,dot(dl,dl)<dot(dr,dr));}
    if a { return dl; }
    return select(vec3f(0.),dr,b);
}
fn hit_normal(p:vec3f,eye:vec3f,id:u32,px:vec2i,limit:vec2i)->vec3f {
    let dx=sample_tangent(p,id,px,vec2i(1,0),limit);
    let dy=sample_tangent(p,id,px,vec2i(0,1),limit);
    let cr=cross(dx,dy);
    if dot(cr,cr)>1e-18 {return normalize(select(-cr,cr,dot(cr,eye)>0.));}
    // A thin shaft can have a one-pixel footprint across its width.
    let t=select(dy,dx,dot(dx,dx)>dot(dy,dy));
    return normalize(eye-t*(dot(eye,t)/max(dot(t,t),1e-12))+vec3f(1e-10));
}
fn is_feather(id:u32)->bool {
    return id>=0x77770240u && id<0x77770260u;
}
fn overlap_light(p:vec3f,rd:vec3f,px:vec2i,limit:vec2i,id:u32)->f32 {
    let n=hit_normal(p,-rd,id,px,limit);
    let xy=vec2f(px)+.5;
    let pixel_m=max(.0001,length(loft_ray(xy+vec2f(1.,0.))-rd)*length(p-frame.eye.xyz));
    // Two rings in world units keep contact penumbrae stable in the 4x crops.
    // Only a different foreground vane can shelter the receiving surface.
    var occluded=0.;
    for(var j=0u;j<12u;j++){
        let r=select(.035,.086,j>=6u);
        let ang=1.04719755*f32(j%6u)+select(.12,.65,j>=6u);
        let q=clamp(px+vec2i(round((r/pixel_m)*vec2f(cos(ang),sin(ang)))),vec2i(0),limit);
        let h=textureLoad(vis_tex,q,0).xy;
        if h.x!=id && is_feather(h.x) {
            let delta=frame.eye.xyz+loft_ray(vec2f(q)+.5)*bitcast<f32>(h.y)-p;
            let gap=-dot(delta,rd);
            let cosine=clamp(dot(n,delta)/max(length(delta),.001),0.,1.);
            occluded+=smoothstep(.001,.013,gap)*(1.-smoothstep(.075,.23,length(delta)))*(.38+.62*cosine);
        }
    }
    return 1.-.58*clamp(occluded/5.,0.,1.);
}
fn analytic(p:vec3f,n0:vec3f,eye:vec3f,pig:vec3f,kind:u32,px:vec2f,ctrl:vec4f)->vec3f {
    let lamp={{LAMP}}(frame.eye.w)-p;
    let l=normalize(lamp);let sun=normalize(frame.sun.xyz);
    var n=n0;var rough=.68;var metal=.04;var base=pig;
    // Analytic kinds are declared in order: regalia, flagstones, pier, arch, water.
    if kind==0u {
        let ochre=smoothstep(.13,.34,pig.r)*smoothstep(.04,.16,pig.r-pig.b);
        rough=mix(.53,.36,ochre);metal=.45+.31*ochre;
    }else if kind==1u {
        let top=smoothstep(.47,.89,n0.y);
        let breakup=mineral(p.xz*8.7);
        let moss=top*smoothstep(.45,.77,mineral(p.xz*2.8+.7*breakup))*(1.-smoothstep(.011,.065,abs(pig.g-pig.r)));
        base=mix(pig,vec3f(.049,.064,.038)*(.79+.37*breakup),moss*.58*ctrl.w);
        rough=mix(.44+.29*breakup,.88,moss);
        let tilt=vec3f(mineral(p.xz*88.+vec2f(3,1))-.5,0.,mineral(p.xz*88.)-.5);
        n=normalize(n0+ctrl.w*.13*tilt*top);
    }else if kind==4u {
        let w=p.xz;
        let rip=(sin(w.y*13.+2.2*sin(w.x*3.2))+.45*sin(17.*w.x+3.4*w.y+frame.eye.w*.35));
        n=normalize(vec3f(.022*rip,1.,.043*rip));rough=.37;metal=.21;
    }else{
        let strata=mineral(vec2f(p.x*7.+p.z*2.,p.y*21.));
        let salt=mineral(p.xy*34.+p.zy*16.);
        let tide=1.-smoothstep(-.14,.26,p.y+(strata-.5)*.11);
        let chip=smoothstep(.51,.86,n.y)*smoothstep(.34,.79,strata);
        base=mix(base,base*vec3f(.60,.76,.72),tide*.74)
            +vec3f(.016,.019,.019)*chip*(.48+.52*salt);
        rough=mix(.88,.62,tide);
    }
    let shadow=vol_shadow_map_pcf(p,n0,sun,0.,px,3.2);
    let mn=max(dot(n,sun),0.)*shadow;
    let aperture={{APERTURE}}(p,frame.eye.w);
    let an=max(dot(n,l),0.)*ctrl.x*aperture/(.25+dot(lamp,lamp));
    let bounce=vec3f(.49,.28,.17)*(1.-aperture)*ctrl.x*(.56+.44*max(n.z,0.))/(.73+dot(lamp,lamp));
    let sky=vec3f(.17,.225,.289)*(.46+.54*max(n.y,0.));
    let cold=vec3f(.77,1.13,1.54)*ctrl.y*mn;
    let warm=vec3f(1.62,.69,.185)*an;
    let exponent=mix(105.,9.,rough);
    let spec=vec3f(.38,.54,.71)*ctrl.y*mn*pow(max(.00001,dot(n,normalize(sun+eye))),exponent)
            +vec3f(.71,.37,.13)*an*pow(max(.00001,dot(n,normalize(l+eye))),exponent);
    return base*(sky+cold+warm+bounce)+mix(vec3f(.048),base+.11,metal)*spec;
}

// A broken reed bank crosses a few low sightlines several metres beyond the piers.
fn bank(eye:vec3f,ray:vec3f,end:f32,col:vec3f)->vec3f {
    if ray.z>-.10 {return col;}
    let dist=(-9.7-eye.z)/ray.z;
    if dist<=0. || dist>end {return col;}
    let at=eye+ray*dist;let x=at.x;
    let clump=smoothstep(.40,.75,mineral(vec2f(x*.47,2.8)));
    let stem=fract(x*8.7+.8*sin(x*2.6)+at.y*.28);
    let bed=-.14+.29*mineral(vec2f(x*.8,4.3))+.52*clump;
    let fringe=bed+clump*.24*(1.-abs(2.*stem-1.));
    let mask=1.-smoothstep(fringe-.025,fringe+.038,at.y);
    let foot=smoothstep(-.27,-.07,at.y);
    return mix(col,vec3f(.052,.076,.079),mask*foot*(.25+.29*clump));
}
fn tones(x:vec3f)->vec3f {
    return clamp(x*(2.51*x+.03)/(x*(2.43*x+.59)+.14),vec3f(0.),vec3f(1.));
}
@fragment fn fs_marsh(@builtin(position) xy:vec4f)->@location(0) vec4f {
    let px=vec2i(xy.xy);let dims=vec2i(textureDimensions(vis_tex));
    let hit=textureLoad(vis_tex,px,0).xy;
    let hdr=textureLoad(hdr_tex,px,0).rgb;
    if {{AOV_MODE}}u==1u {return vec4f(select(hdr,vec3f(0.),hit.x==0xffffffffu),1.);}
    let rd=loft_ray(xy.xy);let eye=frame.eye.xyz;
    let ctrl={{LOOK}}(frame.eye.w);
    let sky={{SKY}}(rd,normalize(frame.sun.xyz));
    var radiance=hdr;var dist=100.;
    if hit.x==0xffffffffu {radiance=sky;}
    else if (hit.x>>24u)<5u {
        dist=bitcast<f32>(hit.y);
        let p=eye+rd*dist;
        let n=hit_normal(p,-rd,hit.x,px,dims-1);
        radiance=analytic(p,n,-rd,hdr,hit.x>>24u,xy.xy,ctrl);
        let low_air=exp(-1.7*max(p.y+.14,0.))*smoothstep(5.9,10.5,dist);
        let veil=1.-exp(-ctrl.z*(.020*dist+.15*max(dist-6.5,0.)+.29*low_air));
        let scatter=mix(vec3f(.072,.099,.106),sky,smoothstep(6.,20.,dist));
        radiance=mix(radiance,scatter,veil);
        let kind=hit.x>>24u;
        if kind==2u || kind==3u {
            // The curtain of spray hangs around the outer abbey, beyond the landing.
            let outer=smoothstep(1.25,3.38,length(p.xz));
            let column={{HAZE}}(frame.eye.w)*(.24+.65*outer)*(.65+.39*smoothstep(4.0,10.0,dist));
            let mist=mix(vec3f(.068,.088,.097),sky,smoothstep(-.17,.012,rd.y));
            radiance=mix(radiance,mist,1.-exp(-column));
        }
    }else{
        // The garment pass publishes its camera distance. The sculpt and stock
        // lock precision buffers reserve word two; they screen the distant bank.
        dist=select(5.6,bitcast<f32>(hit.y),hit.y!=0u);
        let panel=hit.x>=0x77770200u && hit.x<=0x77770206u;
        if (panel || is_feather(hit.x)) && {{VIZ}}(frame.eye.w)<1. {
            radiance*=overlap_light(eye+rd*dist,rd,px,dims-1,hit.x);
        }
        radiance=mix(radiance,vec3f(.060,.081,.092),1.-exp(-.006*ctrl.z*dist));
    }
    radiance=bank(eye,rd,dist,radiance);
    let flame={{LAMP}}(frame.eye.w);
    let along=dot(flame-eye,rd);
    let transverse=length((flame-eye)-rd*along);
    let reach=smoothstep(along-.12,along+.09,dist);
    let halo=reach*(.15*exp(-transverse/.065)+.065*exp(-transverse/.18));
    radiance+=ctrl.x*halo*vec3f(1.0,.36,.08);
    let uv=xy.xy/vec2f(dims);
    let vignette=.81+.19*pow(max(16.*uv.x*uv.y*(1.-uv.x)*(1.-uv.y),.0001),.35);
    return vec4f(tones(radiance*vignette),1.);
}
