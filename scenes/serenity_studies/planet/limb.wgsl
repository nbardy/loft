// Unit distance to the planet center. All radiances are scene linear.

// Avalanche integer lattice addresses before converting to f32. A dot
// product with small strides repeats planes in the finer octaves.
fn lsHash(seed: vec4u) -> vec4f {
    var v = seed;
    v^=v>>vec4u(16u);
    v*=0x7feb352du;
    v^=v>>vec4u(15u);
    v*=0x846ca68bu;
    v^=v>>vec4u(16u);
    return vec4f(v>>vec4u(8u))*(1./16777216.);
}
fn lsNoise(p: vec3f) -> f32 {
    var f: vec3f = fract(p);
    f=f*f*(3.-2.*f);
    let i = vec3u(vec3i(floor(p)));
    let y = 0x9e3779b9u;
    let z = 0x85ebca6bu;
    let v = i.x+i.y*y+i.z*z+vec4u(0u,1u,y,y+1u);
    let s = mix(lsHash(v),lsHash(v+z),f.z);
    return mix(mix(s.x,s.y,f.x),mix(s.z,s.w,f.x),f.y);
}

// Each point stays within a padded cell, including across longitude zero.
// Its angular area is conserved as the image footprint widens.
fn lsStars(uv: vec2f,latitude: f32,cells: f32,density: f32,radius: f32,pixel: f32) -> vec3f {
    let p = uv*cells;
    var id: vec2f = floor(p);
    id.x=id.x-cells*floor(id.x/cells);
    let seed = u32(id.x)+u32(id.y)*u32(cells)+u32(cells)*0x9e3779b9u;
    let rnd = lsHash(seed+vec4u(0u,0x74ba26a3u,0xe290db69u,0x50b7162du));
    let chance = density*latitude;
    if(rnd.z>=chance) { return vec3f(0.); }
    let peak = 1.-rnd.z/chance;
    let q = (fract(p)-(.19+.62*rnd.xy))*vec2f(latitude,1.);
    let d2 = dot(q,q);
    let r = radius*(.56+.44*peak);
    let fp = pixel*cells*.159155;
    let variance = r*r+fp*fp;
    let disc = exp2(-d2/variance)+.05*exp2(-d2/(variance*5.));
    let edge = 1.-smoothstep(.135,.19,length(q)/latitude);
    let tint = mix(vec3f(1.,.58,.27),vec3f(.54,.81,1.),rnd.w);
    return tint*(edge*disc*(r*r/variance)*(.08+.92*peak*peak*peak));
}

fn lsDeep(ray: vec3f,pixel: f32) -> vec3f {
    // A broad inclined dust layer. Independent rotated samples break up
    // the filaments without feeding their intensity back into position.
    let p = vec3f(dot(ray,vec3f(-.7682,0.,.6402)),
                dot(ray,vec3f(-.1809,.9593,-.2170)),
                dot(ray,vec3f(.6141,.2825,.7369)));
    let altitude = dot(ray,planetAxis);
    let lane = altitude+.14*dot(ray,vec3f(-.61,-.15,-.78))-.419;
    let column = exp2(-38.*lane*lane);
    let q = vec3f(p.x,2.*lane,p.z);
    let a = lsNoise(q*5.4+13.);
    let b = lsNoise(q.zxy*11.9+3.7);
    let c = lsNoise(p*38.3-5.1);
    let d = lsNoise(q.yzx*48.5+9.7);
    let e = lsNoise(p*181.7);
    let gas = .34*a+.26*b+.19*c+.13*d+.08*e;
    let mist = smoothstep(.32,.81,gas);
    let clumps = smoothstep(.53,.77,.55*gas+.28*d+.17*e);
    var sky: vec3f = vec3f(.0038,.0077,.0091)+vec3f(.0028,.0058,.0062)*a;
    sky+=vec3f(.008,.013,.013)*mist*(.47+2.8*column);
    sky+=vec3f(.008,.0047,.0018)*clumps*(.55+column);

    let latitude = length(p.xz);
    if(latitude>.025){
        let uv = vec2f(atan2(p.x,p.z),asin(clamp(p.y,-1.,1.)))*.159154943+.5;
        // Modulate the faint population's number density, not the positions
        // of the nearer stars. Keep clear gaps between the associations.
        let cluster = clumps*(.39+.61*mist);
        sky+=vec3f(.24,.137,.065)*lsStars(uv,latitude,2711.,.012+.69*cluster,.071,pixel);
        sky+=.28*lsStars(uv,latitude,1301.,.054+.28*cluster,.044,pixel);
        sky+=.60*lsStars(uv,latitude,463.,.079,.030,pixel);
    }
    return sky;
}

// Group lit buildings around shared streets, with dark lots between them.
// Keep the grid in the planet frame. Broaden unresolved windows toward
// their mean area before they become single-pixel flashes.
fn district(p: vec2f,fp: f32) -> vec3f {
    let block = vec2u(vec2i(floor(p)));
    let plan = lsHash((block.x+block.y*0x9e3779b9u)+vec4u(0u,31u,113u,417u));
    let lots = p*vec2f(5.,4.);
    let id = vec2u(vec2i(floor(lots)));
    let seed = lsHash((id.x+id.y*0x85ebca6bu)+vec4u(47u,101u,233u,319u));
    let u = fract(lots)-.5;
    let d = u-.34*(seed.yz-.5);
    let r = vec2f(.045,.062)+vec2f(.116,.094)*seed.zy;
    let w = sqrt(r*r+vec2f(25.,16.)*fp*fp);
    let area = r.x*r.y/(w.x*w.y);
    let building = exp2(-dot(d/w,d/w))*area;
    let halo = .099*exp2(-9.*dot(d,d));
    let lit = smoothstep(.68,.98,seed.x+.37*plan.x);
    let brightness = lit*(.055+2.3*pow(seed.w,6.))*(.16+.84*plan.x);
    let tint = mix(vec3f(1.,.53,.23),vec3f(.52,.79,1.),smoothstep(.33,.73,.68*plan.y+.32*seed.z));
    let road = abs(fract(p)-.5)-.444;
    let kerb = min(abs(road.x),abs(road.y));
    let line = sqrt(.000032+fp*fp);
    let street = .00056/line*exp2(-kerb*kerb/(line*line));
    return tint*((building+halo)*brightness+street*plan.z*plan.z*(.25+.75*seed.y));
}

// Only the camera needs derivatives. Reflected rays can occur after
// a material branch and already have a nonzero cone width.
fn orbitSky(ray: vec3f,rough: f32) -> vec3f {
    return orbitRadiance(ray,rough,select(0.,.39*length(fwidth(ray)),rough==0.));
}

// Study fork: the visible globe (rough==0) goes through the variant dispatcher in
// planet-study.wgsl. Reflections (rough>0) keep the original body below verbatim.
fn orbitRadiance(ray: vec3f,rough: f32,pixel: f32) -> vec3f {
    if(rough==0.) { return studyPlanet(ray,pixel); }
    return orbitOriginal(ray,rough,pixel);
}

fn orbitOriginal(ray: vec3f,rough: f32,pixel: f32) -> vec3f {
    let mu = dot(ray,planetAxis);
    let radius = sqrt(max(1.e-5,1.-planetCos*planetCos));
    let limb = (mu-planetCos)/radius;
    // The metal and the camera see the same sunlit tangent. Convolve each
    // atmospheric layer with the reflected cone at constant line energy.
    let width = sqrt(.00135*.00135+pixel*pixel+.44*rough*rough*rough*rough);
    let t = mu-sqrt(max(0.,(mu-planetCos)*(mu+planetCos)));
    let n = (t*ray-planetAxis)/radius;
    let day = .18+.82*smoothstep(-.36,.64,dot(n,sunDir));
    let forward = pow(max(0.,dot(ray,sunDir)),8.);
    var space: vec3f = vec3f(.006,.012,.014);
    if(rough==0. && limb<width) { space=lsDeep(ray,pixel); }
    var ground: vec3f = vec3f(.029,.046,.052);
    var cloud: f32 = 0.;
    if(limb>0. && rough==0.){
        // Foreshortening comes from the sphere hit. Fade the smallest
        // cloud scales into their mean as the view approaches tangency.
        let q = n*vec3f(23.,54.,23.);
        let a = lsNoise(q);
        let b = lsNoise(2.7*q.yzx+8.1);
        let c = lsNoise(6.1*q.zxy-3.4);
        let d = lsNoise(n*417.);
        let cloudDetail = smoothstep(.0,.038,limb);
        cloud=smoothstep(.34,.76,.33*a+.31*b+mix(.18,.22*c+.14*d,cloudDetail));
        ground=mix(vec3f(.009,.022,.029),vec3f(.094,.115,.119),cloud*cloud);
    }
    var terrain: vec3f = ground*day;
    if(cityLights && limb>0.){
        // Use the ray/sphere intersection in a fixed frame. The camera
        // and metal see the same globe. A rough lobe sees the city mean.
        terrain*=vec3f(.55,.62,.68);
        let grazing = max(.001,mu-t);
        let pitch = t*pixel/grazing;
        if(rough==0. && pitch<.0016){
            let x = vec2f(dot(n,vec3f(.909,.416,0.)),dot(n,vec3f(.094,-.205,.974)));
            let q = mat2x2f(.81,.586,-.586,.81)*x*165.;
            let zone = lsNoise(n*61.)*.54+lsNoise(n*139.+13.)*.32+lsNoise(n*428.)*.14;
            let window = smoothstep(.429,.648,zone)*(1.-.88*cloud)*(1.-smoothstep(.00044,.0016,pitch));
            let town = district(q,165.*pitch)+.62*district(mat2x2f(.962,-.273,.273,.962)*q*2.2,363.*pitch);
            terrain+=window*(town+vec3f(.013,.012,.011));
        }else { terrain+=vec3f(.009,.008,.006); }
    }
    var base: vec3f = mix(space,terrain,smoothstep(-width,width,limb));
    let haze = .037+width;
    let halo = .006+width;
    let sunlight = day*(.84+1.13*forward);
    let h = abs(limb);
    base+=vec3f(.048,.083,.096)*(.037/haze)*sunlight*exp2(-h*(select(2.2,.95,limb>0.))/haze);
    base+=vec3f(.20,.28,.29)*(.006/halo)*sunlight*exp2(-h/halo);
    return base+vec3f(1.68,1.91,1.98)*sunlight*(.00135/width)*exp2(-limb*limb/(width*width));
}

// Compress and advect the side jets in hull coordinates. Use the same camera
// ray as the planet so the two tracks maintain registration in a bank.
fn plume(ray: vec3f,x: f32) -> vec3f {
    let delta = vec2f(x,-.033)-eye.xy;
    let z = dot(delta,ray.xy)/max(.0001,dot(ray.xy,ray.xy));
    let d = -.445-eye.z-ray.z*z;
    if(d<0. || z<0.) { return vec3f(0.); }
    let radial = delta-ray.xy*z;
    let radius = .054+.039*d;
    if(dot(radial,radial)>radius*radius*16.) { return vec3f(0.); }
    let cell = cos(29.*log(1.+d)-.7*instant)*exp(-.91*d);
    let flow = lsNoise(vec3f(radial*24.,7.*(d-1.25*instant)+x));
    let spread = radius*(.91+.11*cell+.34*(flow-.5));
    let r2 = dot(radial,radial)/(spread*spread);
    let core = exp(-3.*r2)*(1.-.65*cell)*(.47+flow);
    let flame = exp(-.84*r2)*(.1+.37*flow);
    return exp(-1.47*d)*(vec3f(1.84,.87,.38)*core+vec3f(.95,.26,.041)*flame);
}
