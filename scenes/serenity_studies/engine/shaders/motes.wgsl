// Engine study fork of ../../camera/motes.wgsl: the bulb's radius and slope follow the shape (engineDelta, SHAPED from the block in gen/view.wgsl).
// Camera study fork of ../embers/motes.wgsl: the 4, 6.7 and 7.15 s switches come from gates(),
// and Lens row 13 scales ember size and brightness, adds a depth cue and lights strikes.
{{VIEW}}
{{EMBER}}
{{LOOKS}}
@group(3) @binding(0) var {{Z}}:texture_depth_multisampled_2d;
// Study fork of ../../orbital_burn/fitted-motes.wgsl. Row 264 selects the ember
// look. Look 0 takes exactly the original path; looks 1-5 live in looks.wgsl.
@group(1) @binding(3) var<storage,read> Dials:array<vec4f>;

struct MoteQuad {
    @builtin(position) clip:vec4f,
    @location(0) offset:vec2f,
    @location(1) @interpolate(flat) exterior:vec4f, // width, sqrt(glow), coverage, escape
    @location(2) @interpolate(flat) chamber:vec4f, // radius, identity, strike age or -1, time
    @location(3) @interpolate(flat) axes:vec4f,
    @location(4) @interpolate(flat) jet:vec4f,
    @location(5) @interpolate(flat) state:vec4f, // glow, flash age, elapsed, coal strike age
    @location(6) @interpolate(flat) motion:vec4f, // screen velocity px/s, look, unused
}

fn lookIndex()->u32 {return u32(Dials[264].x);}

fn moteVertex(vertex:u32,outside:bool) -> MoteQuad {
    // Each living identity owns six corners for the coal, six for its
    // stationary contact. All contacts are outside, even on a cold coal.
    var quad:MoteQuad;
    quad.clip=vec4f(0.,0.,-1.,1.);
    let index=vertex/12u;
    let contact=vertex%12u>=6u;
    if index>=Vessel[0].draw.y || (contact && !outside) {return quad;}
    // Camera study: Lens row 13 = (ember size, ember brightness, depth cue,
    // strike gain). (1,1,0,1) is the film and leaves this code path untouched.
    let knob=Lens[13];
    // Only once the lens is outside the throat: on the axis the film's embers stay.
    let tuned=any(knob!=vec4f(1.,1.,0.,1.)) && instant>=gates().x;
    let fly=Sprites[index];
    if contact {
        if fly.strike.w<0. || fly.strike.w>=.5 {return quad;}
    }else if (fly.velocityEscape.w>.5)!=outside || fly.posGlow.w<=0. {return quad;}

    camera();
    if !flying || instant>=14.48 || channel!=0 {return quad;}
    let look=lookIndex();
    let id=fly.clock.y;
    let p=select(fly.posGlow.xyz,fly.strike.xyz,contact);
    let center=project(p,{{SIGN}});
    if center.w<=0. || (instant<=gates().x && center.w<.02) {return quad;}
    let zoom=dims.y/(2.*extent.y*max(.02,center.w));
    let scale=dims.y/520.;
    var axis=coalAxis(id,instant);
    var innerAxis=axis;
    var escape=fly.velocityEscape.w;
    var glow=fly.posGlow.w;
    var size=.92+.37*sqrt(Vessel[0].drive.w)+.46*escape;
    var radius=coalRadius(zoom,id,scale);
    var age=-1.;
    // Nearer than the bulb's middle: larger and brighter; farther: smaller and dimmer.
    let cue=select(1.,pow(Lens[4].w/max(.02,center.w),knob.z),tuned);
    var gain=1.;
    if tuned && !contact {
        size*=knob.x*cue;
        radius=min(radius*knob.x*cue,12.*scale);
        gain=knob.y*cue;
    }
    var reach=5.*radius;
    // Screen velocity in pixels per second, y down like offset.
    let ahead=project(p+fly.velocityEscape.xyz/48.,{{SIGN}});
    let velocity=48.*(ahead.xy/max(.00001,ahead.w)-center.xy/center.w)*dims*vec2f(.5,-.5);
    let shape=lookShape(look);
    var streak=0.;
    if contact {
        age=fly.strike.w;
        escape=1.;
        size=1.4+age*2.;
        let fade=1.-2.*age;
        glow=.24*fade*fade*fade*fade;
        radius=strikeSize(zoom,scale);
        // The cooling bead can reach (7,5) radii in its own frame.
        reach=8.61*radius;
        axis=normalize(p.xy);
        var slope=(.075+.528*(-p.z-1.354)/.845)/.845;
        if SHAPED { slope-=engineDelta(-p.z).y; }
        let tip=project(p+.04*vec3f(axis,-slope),{{SIGN}});
        let delta=(tip.xy/max(.00001,tip.w)-center.xy/center.w)*dims*vec2f(.5,-.5);
        innerAxis=normalize(delta+vec2f(.00001,0.));
        if tuned {
            // Only marks on the near side of the glass, scaled as one.
            if dot(vec3f(axis,-slope),eye-p)<=0. {return quad;}
            radius*=sqrt(knob.w);
            reach=8.61*radius;
            gain=knob.w;
        }
    }else{
        quad.jet=combustion(id,instant,glow);
        if look!=0u {
            // The looks need pixels: a larger world size and a higher cap.
            radius=clamp(.0045*zoom*shape.x*(.68+.7*fract(.75487766*id)),1.55*scale,shape.y*scale);
            streak=min(length(velocity)*shape.w,7.*radius);
            reach=shape.z*radius+streak;
        }
    }

    // Match the fitted point sprite's support and preserve the projected
    // area of subpixel coals as the camera pulls out of the chamber.
    let grow=select(1.,shape.x,look!=0u && !contact);
    let physical=zoom*(.00375+.0009*glow)*size*grow;
    let width=sqrt(physical*physical+.42);
    let exteriorRadius=min(select(16.,24.,look!=0u && !contact),width);
    let coverage=select(0.,min(1.,physical*physical/(width*width)),contact || glow>=.001);
    // The exterior look settles at 6.7 s, but the aperture still shows
    // chamber-sized coals and the full glass discharge through 7.15 s.
    if instant>=gates().w && coverage==0. {return quad;}
    let outer=select(4.*exteriorRadius,shape.z*exteriorRadius+min(length(velocity)*shape.w,7.*exteriorRadius),look!=0u && !contact);
    let halfSize=max(select(reach,0.,instant>=gates().w),select(0.,outer,instant>gates().x));
    let corners=array(vec2f(-1,-1),vec2f(-1,1),vec2f(1,-1),
                      vec2f(1,-1),vec2f(-1,1),vec2f(1,1));
    let offset=corners[vertex%6u]*halfSize;
    quad.clip=vec4f(center.xy+offset*vec2f(2.,-2.)*center.w/dims,center.zw);
    quad.offset=offset;
    quad.exterior=vec4f(exteriorRadius,sqrt(glow),coverage,escape);
    quad.chamber=vec4f(radius,id,age,instant);
    quad.axes=vec4f(axis,innerAxis);
    quad.state=vec4f(glow,fly.clock.z,fly.clock.w,fly.strike.w);
    quad.motion=vec4f(velocity,f32(look),gain);
    return quad;
}

@vertex fn insideMotes(@builtin(vertex_index) vertex:u32) -> MoteQuad {
    return moteVertex(vertex,false);
}
@vertex fn outsideMotes(@builtin(vertex_index) vertex:u32) -> MoteQuad {
    return moteVertex(vertex,true);
}

fn moteLocal(d:vec2f,axis:vec2f) -> vec2f {
    return vec2f(dot(d,axis),dot(d,vec2f(-axis.y,axis.x)));
}

fn moteEmber(m:MoteQuad,r:f32,heat:f32,inside:f32)->Ember {
    return Ember(m.offset,r,heat,m.state.x,m.state.y,m.state.z,m.state.w,
                 fract(.618034*m.chamber.y),m.chamber.w,m.axes.xy,m.motion.xy,inside);
}

fn exteriorMote(m:MoteQuad) -> vec3f {
    let look=u32(m.motion.z);
    if look!=0u {
        let e=moteEmber(m,m.exterior.x,m.exterior.y,0.);
        return lookColor(look,e)*m.exterior.z*(1.+.43*m.exterior.w);
    }
    let d=m.offset/m.exterior.x;
    if max(abs(d.x),abs(d.y))>4. {return vec3f(0.);}
    let q=moteLocal(d,m.axes.xy);
    let rim=1.-smoothstep(.59,1.18,length(q*vec2f(.92,1.07)));
    let spot=exp(-5.*dot(q-.17,q-.17));
    let gas=q-vec2f(.32,0.);
    let fringe=exp(-.56*dot(gas,gas));
    let h=m.exterior.y;
    let tint=mix(vec3f(1.,.12,.013),vec3f(1.,.41,.042),min(1.,h));
    let light=tint*(rim+.27*fringe)+vec3f(3.9,2.3,.72)*h*spot;
    return light*h*m.exterior.z*(1.+.43*m.exterior.w);
}

fn chamberMote(m:MoteQuad) -> vec3f {
    let radius=m.chamber.x;
    let look=u32(m.motion.z);
    if m.chamber.z<0. && look!=0u {return lookColor(look,moteEmber(m,radius,m.jet.w,1.));}
    let q=moteLocal(m.offset/radius,m.axes.zw);
    if m.chamber.z<0. {return coalColor(q,radius,m.jet,true);}
    if q.x< -3. || q.x>7. || abs(q.y)>5. {return vec3f(0.);}
    return glassColor(q,radius,m.chamber.z,m.chamber.y);
}

struct SparkOutput {
    @location(0) color:vec4f,
    @builtin(sample_mask) mask:u32,
}

fn shadeMote(m:MoteQuad,transmission:f32) -> SparkOutput {
    let time=m.chamber.w;
    var aperture=0.;
    if time<gates().w {
        camera();
        aperture=boreAlpha(boreRay(m.clip.xy,{{SIGN}}));
    }
    // The opaque nozzle face closes the mouth at z=-2.252. The intake
    // overlays its color without changing depth, so the chamber and its
    // strikes must use the same aperture, independent of the face's depth.
    if aperture>=1. {
        let tuned=select(1.,m.motion.w,any(Lens[13]!=vec4f(1.,1.,0.,1.)) && m.chamber.w>=gates().x);
        return SparkOutput(vec4f(boreRadiance(chamberMote(m))*tuned,0.),15u);
    }
    // Keep uncovered samples at solid edges. Quartz attenuates the first
    // population, then writes depth before the exterior draw.
    var mask=0u;
    for(var j=0; j<4; j++){
        if m.clip.z<textureLoad({{Z}},vec2i(m.clip.xy),j) {mask |= 1u<<u32(j);}
    }
    if mask==0u && aperture==0. {discard;}
    var chamber=vec3f(0.);
    let blend=smoothstep(gates().x,gates().y,time);
    if blend<1. || aperture>0. {chamber=boreRadiance(chamberMote(m));}
    var light=mix(chamber,transmission*exteriorMote(m),blend);
    if aperture>0. {
        // During the fade, only the exterior term is occluded. Preserve
        // its covered fraction when adding the chamber to all four samples.
        light=mix(light*(.25*f32(countOneBits(mask))),chamber,aperture);
        mask=15u;
    }
    if any(Lens[13]!=vec4f(1.,1.,0.,1.)) && m.chamber.w>=gates().x {light*=m.motion.w;}
    return SparkOutput(vec4f(light,0.),mask);
}

@fragment fn spark(m:MoteQuad) -> SparkOutput {return shadeMote(m,1.);}
