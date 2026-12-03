{{LATTICE_SRC}}
{{GRAD}}
{{SPECTRA}}
{{FILTER}}
{{ATOMS}}
{{DFG}}
{{PBR}}
{{SURFACE}}
{{GRANITE}}
{{MOSS}}
{{GLINT}}

@group(1) @binding(0) var DfgLut: texture_2d<f32>;
@group(2) @binding(0) var hdr_tex: texture_2d<f32>;
@group(2) @binding(1) var vis_tex: texture_2d<u32>;

@vertex fn screen(@builtin(vertex_index) i:u32) -> @builtin(position) vec4f {
    return vec4f(array(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[i],0,1);
}

@fragment fn stone(@builtin(position) px:vec4f) -> @location(0) vec4f {
    let ij = vec2i(px.xy);
    let original = textureLoad(hdr_tex,ij,0);
    let hit = textureLoad(vis_tex,ij,0).xy;
    if hit.x == LOFT_EMPTY || {{BEAUTY}}u == 0u { return original; }
    let v = -loft_ray(px.xy);
    let pos = frame.eye.xyz-v*bitcast<f32>(hit.y);
    // The vis depth is stepped near grazing hits. A wider symmetric
    // stencil keeps this quantization out of the smooth water-film normal.
    let dx = surface_delta(ij,vec2i(3,0),pos,hit.x);
    let dy = surface_delta(ij,vec2i(0,3),pos,hit.x);
    let ng = fd_normal(cross(dx,dy),v);
    // Keep the original emissive eye and fungus response. Both are amber.
    let amber = smoothstep(.055,.23,original.r-original.b);
    let body = (hit.x >> 24u) == 0u;
    let uv = vec2f(pos.x+.53*pos.z,pos.y+.71*pos.z)*select(.46,.72,body);
    let chart = vec3f(uv,0);
    let fp = clamp(mc_pitch(uv),.0001,.008);
    let rock = split_sierra_granite(chart,vec3f(0,0,1),fp);
    let cushion = moss_canopy(chart,vec3f(0,0,1),fp,0.);
    let cover = smoothstep(.32,.78,ng.y)*smoothstep(.35,.68,noised2(uv*8.+3.7).x);
    let basis = openpbr_frame(ng,vec3f(1,.03,.12));
    let relief = mix(rock.normal.xy*.30,cushion.normal.xy*.48,cover);
    let n = fd_normal(ng+basis*vec3f(relief,0),v);
    let local = transpose(openpbr_frame(n,basis[0]));
    let wo = local*v;
    var p = openpbr_defaults();
    p.base_color = mix(rock.base_color*select(vec3f(.32,.37,.39),vec3f(.55,.51,.45),body),cushion.base_color*vec3f(.45,.39,.35),cover);
    p.diffuse_roughness=.84;
    p.roughness_x=mix(.78,.90,cover); p.roughness_y=p.roughness_x;
    p.coat_weight=select(.10,.03,body)*(1.-cover); p.coat_darkening=.45; p.coat_ior=1.333;
    p.coat_roughness=.54; p.coat_normal=local*normalize(mix(n,ng,.25));
    p.specular_color=vec3f(.85,.88,.90);
    let s=openpbr_prepare(p,wo,DfgLut);
    let key=local*normalize(frame.sun.xyz);
    let rim=local*normalize(vec3f(-.48,.68,-.55));
    let bounce=local*normalize(vec3f(.42,-.62,.66));
    let mica=eval_glint_ggx(wo,key,uv,dpdx(uv),dpdy(uv),.46,18.,.08,vec3f(.09,.10,.10));
    // Use the same 4.1 mm host-grain chart as the Sierra specimen.
    let flakes=stone_fabric(1000.*uv,4.1,1000.*fp).mica;
    let glints=(1.-cover)*flakes*.20*max(key.z,0.)*mica;
    let color=p.base_color*.22+openpbr_eval(s,key)*max(key.z,0.)*vec3f(2.,2.75,3.)+
        openpbr_eval(s,rim)*max(rim.z,0.)*vec3f(1.8,3.,3.6)+
        openpbr_eval(s,bounce)*max(bounce.z,0.)*vec3f(2.5,1.35,.50)+glints;
    let visibility=smoothstep(.006,.12,dot(original.rgb,vec3f(.21,.72,.07)));
    let lit=mix(original.rgb,color,(1.-amber)*(.25+.50*visibility));
    // Keep the chromaticity of subpixel mica and wet highlights through ACES.
    let peak=max(lit.r,max(lit.g,lit.b));
    let shoulder=2.+1.5*(1.-exp(-max(0.,peak-2.)/1.5));
    return vec4f(lit*min(1.,shoulder/max(.0001,peak)),original.a);
}

fn fd_normal(x:vec3f,v:vec3f)->vec3f {
    let n=x*inverseSqrt(max(1e-20,dot(x,x)));
    return normalize(select(n,-n,dot(n,v)<0.)+.02*v);
}

fn surface_delta(px:vec2i, step:vec2i, p:vec3f, id:u32) -> vec3f {
    let limit=vec2i(textureDimensions(vis_tex))-1;
    let a=clamp(px-step,vec2i(0),limit);
    let b=clamp(px+step,vec2i(0),limit);
    let ha=textureLoad(vis_tex,a,0).xy;
    let hb=textureLoad(vis_tex,b,0).xy;
    let da=p-(frame.eye.xyz+loft_ray(vec2f(a)+.5)*bitcast<f32>(ha.y));
    let db=frame.eye.xyz+loft_ray(vec2f(b)+.5)*bitcast<f32>(hb.y)-p;
    let left=ha.x==id && length(da)<.045;
    let right=hb.x==id && length(db)<.045;
    return select(vec3f(0),da,left)+select(vec3f(0),db,right);
}
