{{FOLIAGE}}

struct Blade {
    @builtin(position) clip: vec4f,
    @location(0) p: vec3f,
    @location(1) uv: vec2f,
    @location(2) @interpolate(flat) id: u32,
}

@vertex fn vs_frond(@builtin(vertex_index) vertex: u32) -> Blade {
    // Nine folded blades per clump, ten spans and two quads across each blade.
    let id = vertex / 120u;
    let i = f32(id % 9u);
    let quad = vertex % 120u / 6u;
    let corner = array<vec2u,6>(vec2u(0,0),vec2u(1,0),vec2u(1,1),
                                vec2u(0,0),vec2u(1,1),vec2u(0,1))[vertex % 6u];
    let uv = vec2f(vec2u(quad % 2u, quad / 2u) + corner) / vec2f(2,10);
    let t = uv.y;
    let a = i * 2.399963;
    let radial = vec3f(cos(a),0,sin(a));
    let tangent = vec3f(-sin(a),0,cos(a));
    let side = 2.0 * uv.x - 1.0;
    let width = 0.004*(1.0-t) + 0.030*sin(3.14159*t);
    let p = vec3f(select(-0.196,0.196,id >= 9u),-0.15,0)
          + radial * (0.019 + t*t*(0.068+0.011*i) + width*0.35*(1.0-abs(side)))
          + tangent * (width*side) + vec3f(0, t*(0.385-0.018*i)-0.064*t*t, 0);
    return Blade(frame.view_proj * vec4f(p,1), p, uv, id);
}

fn plastic_light(base: vec3f, n: vec3f, v: vec3f, l: vec3f) -> vec3f {
    let nl = max(dot(n,l),0.0);
    let h = (v+l)/max(length(v+l), 1e-6);
    let f = 0.04 + 0.96 * pow(1.0-clamp(dot(v,h),0.0,1.0),5.0);
    let spec = f * {{GGX_DV}}(clamp(dot(n,h),0.0,1.0), max(dot(n,v),0.0001), nl, 0.30);
    return (0.31831*base + vec3f(spec))*nl;
}

struct FrameSample { @location(0) color: vec4f, @location(1) vis: vec2u }
@fragment fn fs_frond(in: Blade,@builtin(front_facing) front:bool) -> FrameSample {
    let v = normalize(frame.eye.xyz-in.p);
    let px = dpdx(in.p); let py = dpdy(in.p);
    let ux = dpdx(in.uv); let uy = dpdy(in.uv);
    let handed = sign(ux.x*uy.y-ux.y*uy.x);
    let across = normalize((px*uy.y-py*ux.y)*handed);
    let along = normalize((py*ux.x-px*uy.x)*handed);
    let normal = normalize(cross(across,along));
    let n = select(-normal,normal,dot(normal,v) >= 0.0);
    let variation = fract((f32(in.id % 9u)+0.5)*0.618034);
    let s = frond_surface(in.uv, variation, mix(0.25,1.0,variation));
    let sky = vec3f(0.22,0.32,0.46);
    let sun = normalize(frame.sun.xyz);
    let key = vec3f(0.91,0.78,0.62);
    let lamp = {{LAMP}}()-in.p;
    let l = normalize(lamp);
    let warm = vec3f(0.035,0.014,0.0035)/(0.003+dot(lamp,lamp));
    let half_width=(0.004*(1.0-in.uv.y)+0.030*sin(3.14159*in.uv.y))/(0.385-0.018*f32(in.id%9u));
    let blade=leaf_blade(in.uv,half_width,fwidth(leaf_vein_phase(in.uv,half_width)));
    var color: vec3f;
    if in.id < 9u {
        color = s.albedo*sky + plastic_light(s.albedo,n,v,sun)*key + plastic_light(s.albedo,n,v,l)*warm;
    } else {
        let shell=normalize(in.p-vec3f(0.196,-0.155,0));
        let leaf={{SURFACE}}({{MATERIAL}}(),normal,across,along,select(-shell,shell,dot(shell,normal)>0.0),front,blade,2.0*variation-1.0,v);
        let ao=mix(0.43,1.0,smoothstep(0.0,0.56,in.uv.y));
        color={{IBL}}(leaf,sky,sky*vec3f(0.48,0.73,0.49),ao)
             +{{DIRECT}}(leaf,v,sun,key)+{{DIRECT}}(leaf,v,l,warm);
    }
    return FrameSample(vec4f(color,1), vec2u(in.id,bitcast<u32>(distance(in.p,frame.eye.xyz))));
}
