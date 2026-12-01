// An untextured light table. Both the lit specimens and the inspection strip
// consume the two production atlases. The presentation has no recipe shaders.
@group(1) @binding(0) var AtlasAlbedoAO: texture_2d<f32>;
@group(1) @binding(1) var AtlasNormalRT: texture_2d<f32>;
@vertex fn screen(@builtin(vertex_index) i:u32) -> @builtin(position) vec4f {
    return vec4f(array<vec2f,3>(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[i],0,1);
}
struct Sample { albedo_ao: vec4f, normal_rt: vec4f }
fn read_chart(id: u32,uv: vec2f) -> Sample {
    let n = i32(textureDimensions(AtlasAlbedoAO).x/2u);
    let origin = vec2i(i32(id%2u),i32(id/2u))*n;
    let p = fract(uv)*f32(n)-.5;
    let base = vec2i(floor(p))+n;
    let w = fract(p);
    var a = vec4f(0);
    var b = vec4f(0);
    for (var j=0; j<2; j++) { for (var i=0; i<2; i++) {
        let q = origin+(base+vec2i(i,j))%vec2i(n);
        let k = select(1.-w.x,w.x,i==1)*select(1.-w.y,w.y,j==1);
        a += k*textureLoad(AtlasAlbedoAO,q,0);
        b += k*textureLoad(AtlasNormalRT,q,0);
    }}
    return Sample(a,b);
}
fn normal_of(b: vec4f) -> vec3f {
    let xy = 2.*b.xy-1.;
    return vec3f(xy,sqrt(max(0.,1.-dot(xy,xy))));
}
fn specimen(id: u32,uv: vec2f,s: Sample) -> vec3f {
    let albedo = s.albedo_ao.rgb;
    let ao = s.albedo_ao.w;
    let rough = s.normal_rt.z;
    let thickness = s.normal_rt.w;
    let n = normal_of(s.normal_rt);
    let l = normalize(vec3f(-.91,-.31,.41));
    let key = max(0.,dot(n,l));
    let v = vec3f(0,0,1);
    let kicker = normalize(vec3f(.77-.72*uv.x,-.67+.32*uv.y,.22));
    let half_v = normalize(kicker+v);
    let nh = max(0.,dot(n,half_v));
    let nl = max(0.,dot(n,kicker));
    let alpha2 = pow(max(.12,rough),4.);
    let denom = 1.+nh*nh*(alpha2-1.);
    let ndf = alpha2/(3.14159*denom*denom);
    let spec = min(1.6,.042*ndf*nl/max(.16,2.*(max(.14,n.z)+nl)));
    let reflected = reflect(-v,n);
    let strip = smoothstep(.78-.28*rough,.99,dot(reflected,normalize(vec3f(-.51,-.58,.64))));
    let bounced = vec3f(.44,.52,.59)*(.53+.47*n.z)*ao;
    let lit = albedo*(bounced+vec3f(1.36,1.19,.97)*key*(.68+.32*ao)+.18*nl)
              +vec3f(.88,.93,1.)*(.95*spec+.065*strip*(1.-rough));
    if id==3u {
        let glass = vec3f(.76,.80,.70)*(.98-.085*dot(uv-.48,uv-.48));
        let mask = smoothstep(.0,.15,thickness);
        // Beer–Lambert transmission through the lamina. The rachis is the
        // thickest feature, so it extinguishes more of the rear panel.
        let tau = exp(-thickness*vec3f(7.8,4.6,12.0));
        return mix(glass,lit*.64+glass*tau*vec3f(.78,.96,.64),mask);
    }
    return lit;
}
fn display_channel(channel: u32,s: Sample) -> vec3f {
    switch channel {
        case 0u: {return s.albedo_ao.rgb;}
        case 1u: {return pow(.5+.5*normal_of(s.normal_rt),vec3f(2.2));}
        case 2u: {return vec3f(pow(s.normal_rt.z,2.2));}
        default: {return vec3f(pow(s.normal_rt.w,2.2));}
    }
}
// Engraved uppercase strokes. Each word contains two endpoints in an 8 by 12 grid.
const STROKE = array<u32,112>(
    0x04c0,0xc804,0x8781, // A
    0x00c0,0x0500,0x1705,0x3817,0x5738,0x6557,0x6065,0x7765,0x9877,0xb798,0xc5b7,0xc0c5, // B
    0x0628,0x0306,0x1103,0x4011,0x8040,0xb180,0xc3b1,0xc6c3,0xa8c6, // C
    0x0400,0x2704,0x5827,0x7858,0xa778,0xc4a7,0xc0c4,0x00c0, // D
    0x0008,0xc000,0xc8c0,0x6660, // E
    0x0008,0xc000,0x6660, // F
    0x0628,0x0306,0x1103,0x4011,0x8040,0xb180,0xc3b1,0xc6c3,0xa8c6,0x78a8,0x7578, // G
    0xc000,0xc808,0x6860, // H
    0xc404, // I
    0xc000,0x8008,0xc853, // K
    0xc000,0xc8c0, // L
    0x00c0,0x8400,0x0884,0xc808, // M
    0x00c0,0xc800,0x08c8, // N
    0x0503,0x1705,0x4817,0x8848,0xb788,0xc5b7,0xc3c5,0xb1c3,0x80b1,0x4080,0x1140,0x0311, // O
    0x00c0,0x0500,0x1705,0x3817,0x5738,0x6557,0x6065,0xc864, // R
    0x0628,0x0306,0x1103,0x3011,0x5130,0x7751,0x9877,0xb798,0xc5b7,0xc2c5,0xa0c2, // S
    0x0800,0xc404, // T
    0x8000,0xb180,0xc3b1,0xc5c3,0xb7c5,0x88b7,0x0888, // U
    0xc400,0x08c4, // V
    0xc200,0x54c2,0xc654,0x08c6, // W
);
const GLYPH = array(vec2u(0,0),vec2u(0,3),vec2u(3,12),vec2u(15,9),vec2u(24,8),vec2u(32,4),vec2u(36,3),vec2u(39,11),vec2u(50,3),vec2u(53,1),vec2u(54,3),vec2u(57,2),vec2u(59,4),vec2u(63,3),vec2u(66,12),vec2u(78,8),vec2u(86,11),vec2u(97,2),vec2u(99,7),vec2u(106,2),vec2u(108,4));
const LABEL_RANGE = array(vec2u(0,9),vec2u(9,11),vec2u(20,11),vec2u(31,10),vec2u(41,6),vec2u(47,6),vec2u(53,9),vec2u(62,9),vec2u(71,21));
const LETTER = array<u32,92>(15,5,4,0,3,5,4,1,15,20,5,17,0,7,15,1,13,9,17,5,19,5,11,19,5,17,0,12,14,16,16,16,20,14,15,4,0,6,5,15,13,1,11,2,5,4,14,13,14,15,12,1,11,15,14,18,7,8,13,5,16,16,17,8,9,3,10,13,5,16,16,6,14,15,5,16,17,0,12,1,17,5,15,9,1,11,0,1,17,11,1,16);
fn lettering(p: vec2f,label: u32,scale: f32) -> f32 {
    let r = LABEL_RANGE[label];
    let q = p/(scale*.57);
    if any(q<vec2f(0)) || q.y>15. || q.x>=f32(r.y)*12. {return 0.;}
    let g = GLYPH[LETTER[r.x+u32(q.x/12.)]];
    let a = vec2f(q.x%12.-1.5,q.y-1.5);
    var d = 16.;
    for (var i=0u;i<g.y;i++) {
        let bits=STROKE[g.x+i];
        let first=vec2f(f32(bits&15u),f32((bits>>4u)&15u));
        let last=vec2f(f32((bits>>8u)&15u),f32((bits>>12u)&15u));
        let line=last-first;
        d=min(d,length(a-first-line*clamp(dot(a-first,line)/dot(line,line),0.,1.)));
    }
    let aa=.62/scale;
    return 1.-smoothstep(.78-aa,.78+aa,d);
}
@fragment fn plate(@builtin(position) pixel: vec4f) -> @location(0) vec4f {
    let size=vec2f(frame.size.xy);
    let design=vec2f(1400,1030);
    let scale=min(size.x/design.x,size.y/design.y);
    let p=(pixel.xy-.5*(size-scale*design))/scale;
    let paper=vec3f(.035,.043,.039);
    let ink=vec3f(.80,.83,.74);
    let caption=vec3f(.49,.55,.49);
    var color=paper;
    color=mix(color,ink,lettering(p-vec2f(34,20),8u,3.));
    if p.y>=59. && p.y<60.5 && p.x>=34. && p.x<1366. {color=caption*.43;}
    let body=p-vec2f(34,76);
    let box=vec2f(677,474);
    if all(body>=vec2f(0)) && all(body<2.*box) {
        let cell=vec2u(body/box);
        let id=cell.x+2u*cell.y;
        let local=body-vec2f(cell)*box;
        color=mix(color,ink,lettering(local,id,2.5));
        let pos=local-vec2f(0,31);
        let view=vec2f(526,411);
        if all(pos>=vec2f(0)) && all(pos<view) {
            let screen_uv=pos/view;
            var uv=(screen_uv-.5)*vec2f(1.,view.y/view.x)+.5;
            if id==3u {uv=(screen_uv-.5)*vec2f(view.x/view.y,1.)+ .5;}
            // The fern sits within a single lightbox, with clear margins.
            if id==3u && (any(uv<vec2f(0)) || any(uv>vec2f(1))) {
                color=specimen(id,uv,Sample(vec4f(0,0,0,1),vec4f(.5,.5,1,0)));
            } else {color=specimen(id,uv,read_chart(id,uv));}
        }
        let strip=pos-vec2f(540,0);
        if strip.x>=0. && strip.x<114. && strip.y>=0. && strip.y<412. {
            let band=u32(strip.y/104.);
            let y=strip.y-104.*f32(band);
            if y<79. {
                let suv=vec2f(strip.x/114.,y/79.);
                let uv=(suv-.5)*vec2f(.90,.64)+.5;
                color=display_channel(band,read_chart(id,uv));
            } else {color=mix(color,caption,lettering(vec2f(strip.x,y-84.),4u+band,1.55));}
        }
    }
    return vec4f(color,1);
}
