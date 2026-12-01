{{LATTICE_SRC}}
{{GRAD}}
{{WARP}}
{{FLOW}}
{{SPECTRA}}
{{CELLS}}
{{TILE}}

@vertex fn screen(@builtin(vertex_index) i:u32) -> @builtin(position) vec4f {
    return vec4f(array(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[i],0,1);
}
fn alpine(uv: vec2f, foot: f32) -> vec3f {
    let p = vec2f(3.2*uv.x,2.7*uv.y)+vec2f(4.1,7.2);
    let h = {{EROSION}}(p,8u,0.95,3.2*foot);
    let n = normalize(vec3f(-h.y,0.48,-h.z));
    let slope = 1.0-n.y;
    let snow = smoothstep(0.22,0.52,h.x+0.18*n.z-0.14*slope);
    let soil = mix(vec3f(0.026,0.048,0.046),vec3f(0.24,0.21,0.17),slope);
    let albedo = mix(soil,vec3f(0.86,0.91,0.96),snow);
    let sun = max(0.0,dot(n,normalize(vec3f(-0.65,0.55,-0.4))));
    return albedo*(vec3f(0.14,0.22,0.31)+sun*vec3f(0.98,0.88,0.72));
}
fn pigment(uv: vec2f) -> vec3f {
    let w = {{DISTORT}}(uv*1.65+vec2f(3.4,6.2),1.1);
    let s = smoothstep(-0.45,0.52,w.value);
    var mineral = mix(vec3f(0.012,0.040,0.053),vec3f(0.10,0.42,0.40),s);
    mineral = mix(mineral,vec3f(0.76,0.39,0.105),smoothstep(0.03,0.30,w.q.y-0.26*w.value));
    return mineral*(0.53+0.52*s+0.4*w.r.y)+vec3f(0.31,0.21,0.085)*exp(-15.0*abs(w.value-0.10));
}
fn island_flow(p: vec2f) -> vec2f {
    let n = noised2(p*1.6+vec2f(3.5,1.2));
    let psi = vec3f(0.72*p.y+0.54+0.22*(n.x-0.5),vec2f(0,0.72)+0.352*n.yz);
    return {{DEFLECT}}(psi,length(p)-0.285,p/max(length(p),1e-5),0.65);
}
fn filaments(uv: vec2f) -> vec3f {
    let p = (uv-vec2f(0.47,0.50))*vec2f(3.7,2.5);
    var sum = 0.0;
    var q = p;
    // Short line integral convolution in the actual boundary-constrained field.
    for (var i=0; i<26; i++) {
        let v = island_flow(q);
        let a = {{PHASES}}(q,v,frame.eye.w+0.17,0.12);
        sum += mix(noised2(68.0*a.uv0).x,noised2(68.0*a.uv1).x,a.blend);
        q -= 0.012*v;
    }
    let ink = smoothstep(0.34,0.66,sum/26.0);
    let water = mix(vec3f(0.012,0.053,0.074),vec3f(0.32,0.79,0.77),ink);
    return mix(vec3f(0.02,0.032,0.037),water,smoothstep(0.282,0.289,length(p)));
}
fn crust(uv: vec2f, foot: f32) -> vec3f {
    let p = uv*3.6+vec2f(7.1,12.2);
    let h = {{RIDGED}}(p,7u,0.8,2.0,1.0,foot*3.6);
    let grain = {{GRIT}}(p*20.0,foot*72.0);
    let n = normalize(vec3f(-dpdx(h)/(3.6*foot),1.4,-dpdy(h)/(3.6*foot)));
    let light = max(0.0,dot(n,normalize(vec3f(-.65,.55,-.5))));
    let mineral = mix(vec3f(.038,.020,.014),vec3f(.47,.22,.093),smoothstep(.44,1.38,h));
    return mineral*(.22+light)*max(0.1,1.0+0.7*grain.x+0.9*grain.y);
}
fn cells(uv: vec2f, foot: f32) -> vec3f {
    let p = uv*vec2f(9,6)+vec2f(2.2,7.3);
    let edge = {{EDGE}}(p);
    let soft = {{ORGANIC}}(p,6.0);
    let stain = {{SITES}}(p,0.9,0.35);
    let base = mix(vec3f(.045,.11,.105),vec3f(.27,.52,.44),stain);
    let seam = 1.0-smoothstep(.025,.025+9.0*foot,edge);
    let hard = mix(base*(.65+.5*edge),vec3f(.82,.72,.41),seam);
    let n = normalize(vec3f(-dpdx(soft)/(foot*9.0),.8,-dpdy(soft)/(foot*6.0)));
    let organic = base*(.24+max(0.0,dot(n,normalize(vec3f(-.6,.6,-.62)))));
    return select(hard,organic,uv.x>.5);
}
// A single periodic, standard-normal exemplar. Independent Gaussian lattice
// samples are Box–Muller transformed and variance-corrected when interpolated.
fn tile_gauss(p: vec2f, count: i32) -> f32 {
    let x = fract(p)*f32(count);
    let ij = vec2i(floor(x));
    var z = vec4f(0);
    for (var i=0u; i<4u; i++) {
        let cell = (ij+vec2i(vec2u(i&1u,i>>1u)))%vec2i(count);
        let u = max(0.00000006,lattice(vec3i(cell,count)));
        z[i] = sqrt(-2.0*log(u))*cos(6.2831853*lattice(vec3i(cell,count+1)));
    }
    return {{BLEND_Z}}(z,{{WEIGHTS}}(x));
}
fn exemplar(p: vec2f) -> f32 {
    return .8*tile_gauss(p,4)+.6*tile_gauss(p,13);
}
fn untiled(uv: vec2f) -> vec3f {
    let p = uv*vec2f(5.6,3.8);
    var z = vec4f(0);
    for (var i=0u; i<4u; i++) {
        let cell = vec2i(floor(p))+vec2i(vec2u(i&1u,i>>1u));
        z[i] = exemplar(p+untile_offset(cell));
    }
    let v = select({{BLEND_Z}}(z,{{WEIGHTS}}(p)),exemplar(p),uv.x<0.31);
    let clay = mix(vec3f(.032,.049,.071),vec3f(.53,.43,.29),smoothstep(-.9,1.2,v));
    return clay+vec3f(.19,.17,.14)*exp(-10.0*abs(v-.57));
}
// Five columns per glyph, low bit at the top. Labels stay in the render at any size.
fn glyph_column(c: u32, col: u32) -> u32 {
    switch c {
        case 65u: { return array<u32,5>(126u,9u,9u,9u,126u)[col]; } // A
        case 66u: { return array<u32,5>(127u,73u,73u,73u,54u)[col]; } // B
        case 67u: { return array<u32,5>(62u,65u,65u,65u,34u)[col]; } // C
        case 68u: { return array<u32,5>(127u,65u,65u,65u,62u)[col]; } // D
        case 69u: { return array<u32,5>(127u,73u,73u,73u,65u)[col]; } // E
        case 70u: { return array<u32,5>(127u,9u,9u,9u,1u)[col]; } // F
        case 71u: { return array<u32,5>(62u,65u,73u,73u,58u)[col]; } // G
        case 72u: { return array<u32,5>(127u,8u,8u,8u,127u)[col]; } // H
        case 73u: { return array<u32,5>(0u,65u,127u,65u,0u)[col]; } // I
        case 76u: { return array<u32,5>(127u,64u,64u,64u,64u)[col]; } // L
        case 77u: { return array<u32,5>(127u,2u,12u,2u,127u)[col]; } // M
        case 78u: { return array<u32,5>(127u,2u,4u,8u,127u)[col]; } // N
        case 79u: { return array<u32,5>(62u,65u,65u,65u,62u)[col]; } // O
        case 80u: { return array<u32,5>(127u,9u,9u,9u,6u)[col]; } // P
        case 82u: { return array<u32,5>(127u,9u,25u,41u,70u)[col]; } // R
        case 83u: { return array<u32,5>(70u,73u,73u,73u,49u)[col]; } // S
        case 84u: { return array<u32,5>(1u,1u,127u,1u,1u)[col]; } // T
        case 85u: { return array<u32,5>(63u,64u,64u,64u,63u)[col]; } // U
        case 86u: { return array<u32,5>(31u,32u,64u,32u,31u)[col]; } // V
        case 87u: { return array<u32,5>(63u,64u,56u,64u,63u)[col]; } // W
        case 88u: { return array<u32,5>(99u,20u,8u,20u,99u)[col]; } // X
        case 47u: { return array<u32,5>(64u,32u,16u,8u,4u)[col]; }
        case 49u: { return array<u32,5>(0u,66u,127u,64u,0u)[col]; }
        case 89u: { return array<u32,5>(3u,4u,120u,4u,3u)[col]; }
        default: { return 0u; }
    }
}
fn atlas_label(id: u32, pos: vec2f) -> bool {
    let px = vec2i(floor(pos));
    if any(px<vec2i(0)) || px.y>=7 || px.x%6==5 { return false; }
    let letter = u32(px.x)/6u;
    var c = 32u;
    switch id {
        case 0u: { if letter<14u { c=array<u32,14>(65u,76u,80u,73u,78u,69u,32u,69u,82u,79u,83u,73u,79u,78u)[letter]; } }
        case 1u: { if letter<19u { c=array<u32,19>(67u,79u,85u,80u,76u,69u,68u,32u,68u,79u,77u,65u,73u,78u,32u,87u,65u,82u,80u)[letter]; } }
        case 2u: { if letter<13u { c=array<u32,13>(66u,79u,85u,78u,68u,65u,82u,89u,32u,67u,85u,82u,76u)[letter]; } }
        case 3u: { if letter<19u { c=array<u32,19>(82u,73u,68u,71u,69u,68u,32u,77u,85u,76u,84u,73u,70u,82u,65u,67u,84u,65u,76u)[letter]; } }
        case 4u: { if letter<23u { c=array<u32,23>(86u,79u,82u,79u,78u,79u,73u,32u,69u,68u,71u,69u,83u,32u,47u,32u,83u,79u,70u,84u,32u,70u,49u)[letter]; } }
        case 5u: { if letter<19u { c=array<u32,19>(84u,73u,76u,73u,78u,71u,32u,47u,32u,83u,84u,79u,67u,72u,65u,83u,84u,73u,67u)[letter]; } }
        default: {}
    }
    return ((glyph_column(c,u32(px.x)%6u)>>u32(px.y))&1u)!=0u;
}
@fragment fn atlas(@builtin(position) px: vec4f) -> @location(0) vec4f {
    let size = vec2f(frame.size.xy);
    let tile_size = size/vec2f(3,2);
    let tile_id = vec2u(px.xy/tile_size);
    let id = tile_id.y*3u+tile_id.x;
    let local = px.xy-tile_size*vec2f(tile_id);
    let inset = tile_size.x*0.019;
    let lower = tile_size.y-tile_size.x*0.095;
    let span = vec2f(tile_size.x-2.0*inset,lower-inset);
    let uv = (local-inset)/span;
    let foot = 1.0/min(span.x,span.y);
    var color = vec3f(0.009,0.014,0.019);
    if all(uv>=vec2f(0)) && all(uv<=vec2f(1)) {
        switch id {
            case 0u: { color=alpine(uv,foot); }
            case 1u: { color=pigment(uv); }
            case 2u: { color=filaments(uv); }
            case 3u: { color=crust(uv,foot); }
            case 4u: { color=cells(uv,foot); }
            default: { color=untiled(uv); }
        }
    }
    let label = (local-vec2f(inset,lower+tile_size.x*0.033))/(tile_size.x*0.004);
    if atlas_label(id,label) { color=vec3f(.74,.78,.75); }
    return vec4f(color,1);
}
