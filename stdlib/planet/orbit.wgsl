// Scene-linear orbital radiance. All directions are unit vectors in the planet's
// rest frame. 'pixel' is a full pixel cone angle in radians (also for compute).
// Pass the sky already evaluated along this ray. The caller owns the camera,
// exposure and star field. No frame uniforms or fragment derivatives required.

// Spherical Earth, distances in km. The terrain and weather share a footprint
// on the oblique ground plane. Use the geometric mean of its two axes so a
// grazing ray doesn't erase all detail along the uncompressed horizon.
fn planetEarth(origin:vec3f, ray:vec3f, light:vec3f, pixel:f32, night:f32, space:vec3f)->vec3f {
    let radius = 6371.;
    let along = -dot(origin,ray);
    if along<=0. { return space; }
    let impact = length(cross(origin,ray));
    let edge = max(.001,.5*pixel*along);
    var behind = space;
    var cloudTransmission = 1.;
    if impact<radius+13.+edge {
        let clouds = planetClouds(origin,ray,light,pixel,night);
        if impact<radius+edge {
            let chord = sqrt(max(0.,(radius-impact)*(radius+impact)));
            let t = along-chord;
            let n = normalize(origin+t*ray);
            let fp = t*pixel*inverseSqrt(max(chord/radius,.015));
            let surface = planetSurface(n,-ray,light,fp,clouds.shadow,night);
            behind = mix(space,surface,1.-smoothstep(radius-edge,radius+edge,impact));
        }
        cloudTransmission = clouds.transmittance;
        behind = clouds.radiance+cloudTransmission*behind;
    }
    return planetAir(origin,ray,light,pixel,night,behind,cloudTransmission);
}

// Oblate gas giant. The equatorial radius is the ring unit. The storm field
// uses planetocentric latitude, the illumination uses the ellipsoid normal.
fn planetGiant(origin:vec3f, ray:vec3f, light:vec3f, pixel:f32, space:vec3f)->vec3f {
    return giantDisk(origin,ray,light,pixel,space,false);
}

fn giantDisk(origin:vec3f, ray:vec3f, light:vec3f, pixel:f32, space:vec3f, outbreak:bool)->vec3f {
    let scale = RING_SCALE;
    let o = scale*origin;
    let d = scale*ray;
    let rd = normalize(d);
    let along = -dot(o,rd);
    let impact = length(cross(o,rd));
    let edge = max(.00001,.5*pixel*along);
    var body = space;
    if along>0. && impact<1.+edge {
        let chord = sqrt(max(0.,1.-impact*impact));
        let t = (along-chord)/length(d);
        let p = origin+t*ray;
        let n = normalize(p*scale*scale);
        let fp = t*pixel*inverseSqrt(max(chord,.02));
        let mu = dot(n,light);
        let view = saturate(-dot(n,ray));
        // Diffuse multiple scattering softens the night boundary. A long path
        // through the aerosol above the cloud tops lifts the sunlit limb.
        let day = smoothstep(-.14,.24,mu);
        let key = pow(max(0.,mu),.72);
        let shade = ringShadow(p,light,fp);
        var weather: vec3f;
        if outbreak { weather = giantOutbreak(normalize(p),fp); }
        else { weather = giantWeather(normalize(p),fp); }
        let haze = pow(1.-view,3.)*day;
        let diffuse = weather*(.002+.031*day+shade*(.82*key+.11*day));
        var color = diffuse+vec3f(.30,.45,.62)*haze*(.16+.84*shade);
        if outbreak {
            // Less diffuse return in the umbra. The illuminated limb
            // sees the incident beam through a longer, warmer path.
            let path = vec3f(1.,.96,.89)-vec3f(.025,.087,.18)*haze;
            color = weather*path*(.001+.014*day+shade*(1.10*key+.090*day))
                    +vec3f(.40,.48,.52)*haze*(.035+.61*shade);
        }
        body = mix(color,space,smoothstep(1.-edge,1.+edge,impact));
    }
    return planetRings(origin,ray,light,pixel,body);
}

// Helium variant (iss-night-helium): separates direct city emission from smooth
// metropolitan skyglow so translucent clouds scatter warm sodium-amber light
// upward instead of punching black cutouts over cities.
fn phEarth(origin:vec3f, ray:vec3f, light:vec3f, pixel:f32, night:f32, space:vec3f)->vec3f {
    let radius = 6371.;
    let along = -dot(origin,ray);
    if along<=0. { return space; }
    let impact = length(cross(origin,ray));
    let edge = max(.001,.5*pixel*along);
    var behind = space;
    var cloudTransmission = 1.;
    if impact<radius+13.+edge {
        let clouds = phClouds(origin,ray,light,pixel,night);
        if impact<radius+edge {
            let chord = sqrt(max(0.,(radius-impact)*(radius+impact)));
            let t = along-chord;
            let n = normalize(origin+t*ray);
            let fp = t*pixel*inverseSqrt(max(chord/radius,.015));
            let surface = phSurface(n,-ray,light,fp,clouds.shadow,night);
            let surfMask = 1.-smoothstep(radius-edge,radius+edge,impact);
            let surfCol = clouds.radiance
                        + clouds.transmittance*(surface.base+surface.city)
                        + vec3f(1.,.55,.19)*surface.cityBlur*clouds.glowScatter*.78;
            behind = mix(clouds.radiance+clouds.transmittance*space,surfCol,surfMask);
        } else {
            behind = clouds.radiance+clouds.transmittance*space;
        }
        cloudTransmission = clouds.transmittance;
    }
    return phAir(origin,ray,light,pixel,night,behind,cloudTransmission);
}

// Earth viewed through three broken cloud decks. Apply the direct
// transmission once and return part of the scattered city flux in the
// upgoing field before the atmospheric solve.
fn planetMarine(origin:vec3f, ray:vec3f, light:vec3f, pixel:f32, night:f32, space:vec3f, resolveTops:bool)->vec3f {
    let along = -dot(origin,ray);
    if along<=0. { return space; }
    let impact = length(cross(origin,ray));
    let edge = max(.001,.5*pixel*along);
    var behind = space;
    var tr = 1.;
    if impact<AIR_R+13.+edge {
        let clouds = wcMarineClouds(origin,ray,light,pixel,night,resolveTops);
        tr = clouds.transmittance;
        var glow = vec3f(0.);
        if impact<AIR_R+edge {
            let chord = sqrt(max(0.,(AIR_R-impact)*(AIR_R+impact)));
            let t = along-chord;
            let n = normalize(origin+t*ray);
            let fp = t*pixel*inverseSqrt(max(chord/AIR_R,.015));
            let ground = geoBasin(n,-ray,light,fp,clouds.shadow,night);
            let cover = 1.-smoothstep(AIR_R-edge,AIR_R+edge,impact);
            behind = mix(space,ground.base+ground.city,cover);
            glow = vec3f(1.,.53,.16)*clouds.glowScatter*ground.cityBlur*cover;
        }
        behind = clouds.radiance+glow+tr*behind;
    }
    return airLayers(origin,ray,light,pixel,night,behind,tr,true);
}

// Full moon above the marine shelf. The finite area of each broken deck
// leaves clear lines of sight to the surface. Scale its reflected radiance,
// lost transmission and upward city scatter together.
fn planetMoonCoast(origin:vec3f, ray:vec3f, light:vec3f, pixel:f32, space:vec3f, resolveTops:bool)->vec3f {
    let along = -dot(origin,ray);
    if along<=0. { return space; }
    let impact = length(cross(origin,ray));
    let edge = max(.001,.5*pixel*along);
    var behind = space;
    var tr = 1.;
    if impact<AIR_R+13.+edge {
        let clouds = wcMarineClouds(origin,ray,light,pixel,1.,resolveTops);
        let alpha = 1.-clouds.transmittance;
        let fraction = .86*smoothstep(.0,.14,alpha);
        tr = 1.-fraction*alpha;
        var sodium = vec3f(0.);
        if impact<AIR_R+edge {
            let chord = sqrt(max(0.,(AIR_R-impact)*(AIR_R+impact)));
            let t = along-chord;
            let n = normalize(origin+t*ray);
            let fp = t*pixel*inverseSqrt(max(chord/AIR_R,.015));
            let ground = geoMoonCoast(n,-ray,light,fp,mix(1.,clouds.shadow,.86));
            let cover = 1.-smoothstep(AIR_R-edge,AIR_R+edge,impact);
            behind = mix(space,ground.base+ground.city,cover);
            sodium = vec3f(1.4,.73,.22)*clouds.glowScatter*ground.cityBlur*cover;
        }
        behind = fraction*(.68*clouds.radiance+sodium)+tr*behind;
    }
    let sky = airLayers(origin,ray,light,pixel,1.,behind,tr,true);
    // The long tangent path through the oxygen maximum adds a narrow
    // 557.7 nm line above the broader, lower sodium and hydroxyl emission.
    let tangent = (origin+along*ray)/max(1.,impact);
    let wave = sin(dot(tangent,vec3f(19.,7.,13.)))+.55*sin(dot(tangent,vec3f(-11.,23.,17.)));
    let oxygen = airShell(impact,94.+wave,7.,along*pixel);
    // Only the far chord passes through the tangent column and clouds.
    let far = select(vec3f(0.),tr*exp(-2.*airTau(airColumn(max(0.,impact-AIR_R),0.))),impact>AIR_R);
    return sky+vec3f(.004,.049,.010)*(oxygen/378.)*(1.+far);
}

// Same oblate figure, solar shadow and optical ring profile as planetGiant.
// Only the brightest cloud crests get a shoulder, before the upper haze
// and the foreground rings. A black ring umbra remains black.
fn planetMarbled(origin:vec3f, ray:vec3f, light:vec3f, pixel:f32)->vec3f {
    let o = RING_SCALE*origin;
    let d = RING_SCALE*ray;
    let rd = normalize(d);
    let along = -dot(o,rd);
    let impact = length(cross(o,rd));
    let edge = max(.00001,.5*pixel*along);
    var body = vec3f(0.);
    if along>0. && impact<1.+edge {
        let chord = sqrt(max(0.,1.-impact*impact));
        let t = (along-chord)/length(d);
        let p = origin+t*ray;
        let n = normalize(p*RING_SCALE*RING_SCALE);
        let fp = t*pixel*inverseSqrt(max(chord,.02));
        let mu = dot(n,light);
        let day = smoothstep(-.14,.24,mu);
        let key = pow(max(0.,mu),.72);
        let shade = ringShadow(p,light,fp);
        let cloud = giantMarbling(normalize(p),fp)*(.002+.031*day+shade*(.82*key+.11*day));
        let crest = max(0.,dot(cloud,vec3f(.2126,.7152,.0722))-.38);
        let haze = pow(1.-saturate(-dot(n,ray)),2.95)*day;
        let color = cloud/(1.+.28*crest*crest)+vec3f(.30,.45,.62)*haze*(.16+.84*shade);
        body = color*(1.-smoothstep(1.-edge,1.+edge,impact));
    }
    return planetRings(origin,ray,light,pixel,body);
}
