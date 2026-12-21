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
        let weather = giantWeather(normalize(p),fp);
        let haze = pow(1.-view,3.)*day;
        let diffuse = weather*(.002+.031*day+shade*(.82*key+.11*day));
        let color = diffuse+vec3f(.30,.45,.62)*haze*(.16+.84*shade);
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
