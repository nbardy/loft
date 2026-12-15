// Resolve both exposures in linear light. Keep the means at full
// precision until the combined result is written to RGBA16F.
@group(1) @binding(0) var PlateA:texture_multisampled_2d<f32>;
@group(1) @binding(1) var PlateB:texture_multisampled_2d<f32>;

@vertex fn screen(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
    return vec4f(f32(i&1u)*4.-1.,f32(i&2u)*2.-1.,0.,1.);
}

fn mean4(plate:texture_multisampled_2d<f32>,p:vec2i)->vec3f {
    let a=textureLoad(plate,p,0)+textureLoad(plate,p,1);
    let b=textureLoad(plate,p,2)+textureLoad(plate,p,3);
    return .25*(a+b).rgb;
}

@fragment fn resolve(@builtin(position) pos:vec4f)->@location(0) vec4f {
    let p=vec2i(pos.xy);
    let a=mean4(PlateA,p);
    let b=mean4(PlateB,p);
    // A single invalid HDR sample would poison a whole glare footprint.
    // Reject non-finite exposures before filtering and renormalize coverage.
    let va=all((bitcast<vec3u>(a)&vec3u(0x7f800000u))!=vec3u(0x7f800000u));
    let vb=all((bitcast<vec3u>(b)&vec3u(0x7f800000u))!=vec3u(0x7f800000u));
    let sum=select(vec3f(0.),a,va)+select(vec3f(0.),b,vb);
    return vec4f(sum*select(1.,.5,va && vb),1.);
}

@group(1) @binding(0) var<storage,read> Lens:array<vec4f>;
@group(1) @binding(1) var SceneDepth:texture_depth_2d;
@group(1) @binding(2) var Film0:texture_2d<f32>;
@group(1) @binding(3) var Film1:texture_2d<f32>;
@group(1) @binding(4) var Film2:texture_2d<f32>;
@group(1) @binding(5) var Film3:texture_2d<f32>;
@group(1) @binding(6) var Film4:texture_2d<f32>;
@group(1) @binding(7) var Film5:texture_2d<f32>;
@group(1) @binding(8) var Film6:texture_2d<f32>;
@group(1) @binding(9) var Film7:texture_2d<f32>;
@group(1) @binding(10) var Film8:texture_2d<f32>;

fn bilinear(tex:texture_2d<f32>,st:vec2f,dims:vec2i)->vec3f {
    let p=vec2i(floor(st));
    let f=fract(st);
    let lo=clamp(p,vec2i(0),dims-1);
    let hi=clamp(p+1,vec2i(0),dims-1);
    let a=mix(textureLoad(tex,lo,0),textureLoad(tex,vec2i(hi.x,lo.y),0),f.x);
    let b=mix(textureLoad(tex,vec2i(lo.x,hi.y),0),textureLoad(tex,hi,0),f.x);
    return mix(a,b,f.y).rgb;
}

fn filmLevel(uv:vec2f,level:u32)->vec3f {
    let dims=vec2i(max(vec2u(1),textureDimensions(Film0)>>vec2u(level)));
    let st=uv*vec2f(dims)-.5;
    switch level {
        case 0u: {return bilinear(Film0,st,dims);}
        case 1u: {return bilinear(Film1,st,dims);}
        case 2u: {return bilinear(Film2,st,dims);}
        case 3u: {return bilinear(Film3,st,dims);}
        case 4u: {return bilinear(Film4,st,dims);}
        case 5u: {return bilinear(Film5,st,dims);}
        case 6u: {return bilinear(Film6,st,dims);}
        case 7u: {return bilinear(Film7,st,dims);}
        default: {return bilinear(Film8,st,dims);}
    }
}

fn filmSample(uv:vec2f,lod:f32)->vec3f {
    let level=u32(lod);
    let a=filmLevel(uv,level);
    if fract(lod)==0. {return a;}
    return mix(a,filmLevel(uv,level+1u),fract(lod));
}

fn radius(uv:vec2f,coc:vec2f,limit:f32)->f32 {
    let dims=vec2i(textureDimensions(SceneDepth));
    let p=clamp(vec2i(uv*vec2f(dims)),vec2i(0),dims-1);
    let r=coc.x+coc.y*textureLoad(SceneDepth,p,0);
    return abs(r)*inverseSqrt(1.+r*r/(limit*limit));
}

// The same aperture disks as aperture.glsl. Depth is point sampled and
// the colour prefilter represents the area of one of the 32 radial taps.
fn lensColor(uv:vec2f,center:vec3f,coc:vec2f,dims:vec2f)->vec3f {
    if coc.y==0. {return center;}
    let limit=.022*dims.y;
    let span=radius(uv,coc,limit);
    if span<.52 {return center;}
    let lod=clamp(log2(span*.273),0.,8.);
    var sum=filmSample(uv,lod);
    var weight=1.;
    var axis=vec2f(1.,0.);
    for(var i=1;i<=32;i++){
        let d=span*sqrt(f32(i)/32.);
        let pos=uv+axis*d/dims;
        let other=radius(pos,coc,limit);
        let w=smoothstep(d-.7,d+.7,other)*clamp(span*span/max(.25,other*other),1.,3.);
        sum+=filmSample(pos,lod)*w;
        weight+=w;
        // Top-down attachment coordinates reverse the spiral's handedness.
        axis=mat2x2f(-.73736888,-.67549029,.67549029,-.73736888)*axis;
    }
    return mix(center,sum/weight,smoothstep(.52,1.68,span));
}

fn spread(uv:vec2f,dims:vec2f,level:f32)->vec3f {
    let r=exp2(level)*.5/dims;
    let s=vec2f(-r.x,r.y);
    return .25*(filmSample(uv+r,level)+filmSample(uv-r,level)
               +filmSample(uv+s,level)+filmSample(uv-s,level));
}

fn display(c:vec3f)->vec3f {
    return select(12.92*c,1.055*pow(max(c,vec3f(0)),vec3f(1./2.4))-.055,c>=vec3f(.0031308));
}

@fragment fn develop(@builtin(position) pos:vec4f)->@location(0) vec4f {
    let lens=Lens[0];
    let center=textureLoad(Film0,vec2i(pos.xy),0).rgb;
    if lens.y!=0. {return vec4f(select(center,display(center),lens.y==1.),1.);}
    let dims=vec2f(textureDimensions(Film0));
    let uv=pos.xy/dims;
    let sharp=lensColor(uv,center,lens.zw,dims);
    let scale=clamp(log2(dims.y/900.),-1.,1.4);
    // Unit DC gain. The three glare lobes draw from the original linear
    // pyramid, independent of the signed circle of confusion.
    let c=lens.x*(.881*sharp+.048*spread(uv,dims,2.+scale)
                  +.041*spread(uv,dims,4.+scale)+.030*spread(uv,dims,6.+scale));
    let film=(c*(2.51*c+.03))/(c*(2.43*c+.59)+.14);
    let xy=vec2f(pos.x,dims.y-pos.y);
    let d=fract(52.982*fract(dot(xy,vec2f(.06711056,.00583715))))-.5;
    return vec4f(display(saturate(film))+d/255.,1.);
}
