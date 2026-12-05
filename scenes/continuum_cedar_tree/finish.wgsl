struct CedarSurface { color: vec3f, normal: vec3f, roughness: f32 }

fn bark_axis(site: StemSite) -> mat3x3f {
    let n = normalize(vec2f(1e-8,0)+site.xy);
    return site.frame*mat3x3f(vec3f(n.y,0,-n.x),vec3f(0,1,0),vec3f(n.x,0,n.y));
}

fn intact_fibre(site: StemSite,ng: vec3f,fp: MaterialFootprint,chart_uv: vec2f,
                seed: u32,depth: f32,y: f32) -> CedarSurface {
    let period = TURN*site.chart_radius;
    let turns = floor(chart_uv.x/period+.5);
    let centered = fma(-turns,period,chart_uv.x);
    // Align native float representations of u and u+C before entering
    // the fine donor stencil. Use an extra turn near the back branch.
    let anchor = select(1.,2.,centered<-.4375*period);
    let uv = vec2f(fma(anchor-turns,period,chart_uv.x)-anchor*period,chart_uv.y);
    let basis = bark_axis(site);
    let metric = mat2x2f(vec2f(site.chart_radius/max(.10,length(site.xy)),0),vec2f(0,1));
    let dx = metric*(transpose(basis)*fp.dx_m).xy;
    let dy = metric*(transpose(basis)*fp.dy_m).xy;
    let major = continuum_major_axis(dot(dx,dx),dot(dx,dy),dot(dy,dy));

    let history = bark_field(uv,period,vec2f(.21,.48),seed^0xad90177du).x;
    let weather = bark_field(uv,period,vec2f(.046,.15),seed^0x63d83595u).x;
    let exposure = 1.-smoothstep(.002,.021,depth);
    let shell = exposure*smoothstep(.29,.81,.67*history+.43*weather);
    // Keep the original fine cedar donor; the cut owns the macro slopes.
    // Pull back raw moments before folding only the unresolved donor variance.
    let grain = study_chart(uv,period,major,ContinuumStatus[0],false,.46*exposure);
    let m = continuum_reconstruct_moments(continuum_pullback(grain,.67*metric));
    let fibre = vec3f(.25)+grain.pigment_phase.rgb;
    let bast = fibre*vec3f(.74,.49,.38);
    let weathered = fibre*vec3f(.65,.65,.67)+vec3f(.027,.024,.025);
    let wet = mix(vec3f(.035,.018,.013),vec3f(.085,.041,.024),weather);
    let recession = smoothstep(.0025,.036,depth);
    // Slightly exposed lips catch the ochre of fresh bast. Recessed
    // walls keep more of the wetted brown that survives under the rind.
    let fray = smoothstep(.0015,.006,depth)*(1.-smoothstep(.009,.021,depth));
    let tint = mix(mix(mix(bast,weathered,shell),bast*1.19,.65*fray),wet,.74*recession);

    // Epiphytes follow two habitats: wet root pockets and dry exposed rind.
    let patches = bark_field(uv,period,vec2f(.074,.129),seed^0x17ab8f1u).x;
    let grain_break = bark_field(uv,period,vec2f(.019,.040),seed^0xc32e68bdu).x;
    let moss = (1.-smoothstep(.10,1.02,y))*smoothstep(.47,.83,patches+.14*grain_break)
        *(.12+.76*smoothstep(.004,.023,depth));
    let lichen = .38*smoothstep(.003,.013,depth)*(1.-smoothstep(.019,.036,depth))
        *smoothstep(.63,.87,patches+.17*grain_break)*smoothstep(.23,.63,history);
    let colonized = mix(mix(tint,vec3f(.19,.21,.182),lichen),
        mix(vec3f(.042,.060,.020),vec3f(.116,.145,.047),grain_break),moss);
    let slope_ws = basis*vec3f(m.mu,0.);
    let normal = normalize(ng-slope_ws+ng*dot(slope_ws,ng));
    return CedarSurface(colonized,normal,clamp(m.r_eff+.052-.093*recession,.58,.99));
}

fn end_grain(site: StemSite,ng: vec3f,fp: MaterialFootprint,id: u32) -> CedarSurface {
    let q = (site.xy+vec2f(.020,-.009))*vec2f(1.,1.14);
    let age = length(q);
    let bend = wood_noise(q/vec2f(.12,.096)+3.);
    // Age is measured from the pith in the cut plane. The growth clocks
    // modulate widths monotonically; annual bands stay nested around one pith.
    let phase = age/.0062+.36*sin(50.*age)+.28*sin(93.*age)+3.*age*bend;
    let latewood = smoothstep(.24,.86,.5+.5*cos(TURN*phase));
    let keep = 1.-smoothstep(.0015,.0042,fp.width_m);
    // Several wetter or drier years group into a wider growth band. The
    // weaker checks remain visible without competing with this chronology.
    let growth = cos(TURN*(age/.034+.18*sin(46.*age)));
    let sap = smoothstep(site.chart_radius*.61,site.chart_radius*.87,age+.009*bend);
    let red = mix(vec3f(.166,.082,.041),vec3f(.33,.182,.094),sap);
    let saw = wood_band((site.xy*vec2f(.46,1.)+vec2f(.42*site.xy.y,0))/.0021,fp.width_m/.0021);
    let rim = smoothstep(site.chart_radius*.92,site.chart_radius*1.26,length(site.xy));
    var color = red*(1.+.13*bend+.10*growth-.54*keep*(latewood-.36)+.065*saw);
    // A few drying rays split from the pith and die before the bark.
    let theta = atan2(q.x,q.y+1e-8);
    let rays = abs(sin(theta*4.+f32(id)*.71+.25*sin(age*34.)));
    let check = (1.-smoothstep(.008,.052,rays))*smoothstep(.025,.069,age)
        *(1.-smoothstep(.15,.258,age+.036*bend));
    color *= (1.-.36*check)*(1.-.29*rim);
    return CedarSurface(color,ng,.81);
}

fn duff(p: vec3f,ng: vec3f,fp: MaterialFootprint) -> CedarSurface {
    let q = p.xz;
    let shaded = smoothstep(-.38,.44,wood_noise(4.1*q+3.)+.32*wood_noise(14.7*q));
    let green = smoothstep(.36,.70,shaded)*smoothstep(.43,.87,ng.y);
    let clumps = wood_band(q*vec2f(114.,93.)-6.,fp.width_m*114.);
    let litter = wood_band(q*vec2f(91.,44.)+2.,fp.width_m*91.);
    let bed = mix(vec3f(.044,.027,.014),vec3f(.092,.061,.031),.5+.5*litter);
    let pigment = mix(vec3f(.046,.068,.021),vec3f(.109,.153,.039),.5+.5*clumps);
    return CedarSurface(mix(bed,pigment,green),ng,.94);
}

fn site_for(p: vec3f,id: u32) -> StemSite {
    if id==BOLE { return bole_site(p); }
    return limb_site(p,id);
}

fn wood_depth(site: StemSite,carve: bool) -> f32 {
    return select(0.,clamp(-site.side,0.,DEPTH_M),carve && site.top<site.side);
}

fn material(p: vec3f,ng: vec3f,id: u32,fp: MaterialFootprint,seed: u32,clay: bool,carve: bool) -> CedarSurface {
    if id==FLOOR { return CedarSurface(vec3f(.112,.126,.116),ng,.92); }
    if clay { return CedarSurface(vec3f(.30),ng,.83); }
    if id==SOIL { return duff(p,ng,fp); }
    let site = site_for(p,id);
    if id!=BOLE && site.top>=-.0007 && dot(ng,site.frame[1])>.62 {
        return end_grain(site,ng,fp,id);
    }
    return intact_fibre(site,ng,fp,stem_uv(site),seed+151u*(id-1u),wood_depth(site,carve),p.y);
}
