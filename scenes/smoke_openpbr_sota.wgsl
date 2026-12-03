fn sota_sample(p: vec3f, n: vec3f, choice: f32, fp: f32) -> MicroSurface {
    if choice>=4.5 {
        // The ear's chart is centered at x=41 mm, y=-5.5 mm and z=-16.55 mm.
        var s=micro_surface_default(vec3f(.18),n);
        if p.x<.016 || p.z>0. { return s; }
        // Two leaflets, mounted with opposite sides facing the lens.
        let flipped=p.x>.041;
        let origin=select(vec2f(.031,-.003),vec2f(.052,-.010),flipped);
        let xy=(p.xy-origin)/vec2f(.010,.029);
        let edge=1.-abs(xy.y);
        let width=.94*max(0.,edge)*sqrt(max(0.,1.+abs(xy.y)));
        let notch=.10*pow(.5+.5*cos(62.*xy.y+1.2),4.);
        let hole=length((xy-vec2f(.26,.18))*vec2f(1.,1.9))<.104;
        let vein=exp(-25.*abs(xy.x));
        let top=mix(vec3f(.045,.22,.019),vec3f(.34,.43,.085),vein);
        let underside=mix(vec3f(.26,.095,.033),vec3f(.54,.27,.086),vein);
        s.base_color=select(top,underside,flipped);
        s.back_color=select(underside,top,flipped);
        s.sss_color=vec3f(.62,.79,.20);
        s.sss_weight=.68;
        s.sss_radius_mm=.72;
        s.thickness_mm=mix(.24,1.15,vein);
        s.subsurface_anisotropy=.74;
        s.opacity=select(1.,0.,abs(xy.x)>width-notch || hole);
        return s;
    }
    if choice>=2.5 {
        var s=micro_surface_default(vec3f(.66,.30,.13),n);
        s.metallic=1.;
        s.roughness=.24;
        if choice>=3.5 { s.specular_color=vec3f(.97,.68,.40); }
        return s;
    }
    let q=p.xy*vec2f(720.,990.)+p.z*vec2f(540.,-440.);
    let wave=sin(q);
    let visible=1.-smoothstep(.65,2.4,990.*fp);
    let h=.00022*visible;
    let ng=normalize(n-h*vec3f(720.*cos(q.x)*wave.y,990.*wave.x*cos(q.y),0));
    let mineral=.5+.5*wave.x*wave.y;
    var s=micro_surface_default(mix(vec3f(.13,.106,.088),vec3f(.36,.30,.26),mineral),ng);
    s.height_m=h*wave.x*wave.y;
    s.roughness=.67;
    if choice>=.5 {
        s.coat=1.;
        s.coat_rough=.12;
        s.coat_normal=n;
        s.coat_darkening=select(0.,1.,choice>=1.5);
    }
    return s;
}
