// Project both signed slopes onto the sun before filtering. Only linear
// interpolation follows, so this needs the existing four taps per level.
fn weatherTap(q:vec2i,level:u32,light:vec2f)->vec4f {
    let w=2048u>>level;
    let h=w/2u;
    let base=((2097152u-w*h)*4u)/3u;
    let i=base+w*u32(clamp(q.y,0,i32(h)-1))+(bitcast<u32>(q.x)&(w-1u));
    let word=Weather[i];
    let slope=vec2f(vec2u((word>>24u)&15u,word>>28u))-8.;
    return vec4f(unpack4x8unorm(word).rgb,dot(slope,light));
}
fn readWeather(uv:vec2f,level:u32,light:vec2f)->vec4f {
    let p=uv*vec2f(2048.,1024.)/f32(1u<<level)-.5;
    let q=vec2i(floor(p));
    let a=fract(p);
    return mix(mix(weatherTap(q,level,light),weatherTap(q+vec2i(1,0),level,light),a.x),
               mix(weatherTap(q+vec2i(0,1),level,light),weatherTap(q+1,level,light),a.x),a.y);
}
fn weatherLevel(uv:vec2f,lod:f32,light:vec2f)->vec4f {
    let lo=u32(lod);
    let a=readWeather(uv,lo,light);
    if fract(lod)==0. {return a;}
    return mix(a,readWeather(uv,lo+1u,light),fract(lod));
}
fn bands(n:vec3f,pole:vec3f,sun:vec3f,fp:f32)->vec4f {
    let right=normalize(cross(pole,vec3f(0,1,0)));
    let meridian=cross(right,pole);
    let y=clamp(dot(pole,n),-.999999,.999999);
    let uv=vec2f(.515+atan2(dot(n,right),dot(n,meridian))*.15915494,.5-.31830989*asin(y));
    let sec=inverseSqrt(max(.05,1.-y*y));
    // Chart +U follows longitude, +V points south. The polar cap fades
    // instead of amplifying the singular longitude gradient.
    let tangent=vec2f(dot(cross(pole,n),sun),y*dot(n,sun)-dot(pole,sun))*sec;
    let light=tangent*vec2f(min(sec,1.8),1.)/7.;
    let baseLod=log2(max(.001,fp*326.*sec));
    let broad=weatherLevel(uv,clamp(baseLod,0.,10.),light);
    let jet=vec2f(uv.x*7.+.808,fract(6.*(uv.y-.44)+.595));
    let seam=smoothstep(.115,.36,min(jet.y,1.-jet.y));
    let fineLod=clamp(baseLod+log2(7.),0.,10.);
    var detail=vec4f(.532,.152,.325,0.);
    // Neither the second chart nor a second mip pays for itself when its
    // interpolation weight is zero. Keep a continuous blend near the seam.
    if abs(y)<.993 {
        let lightFine=light*vec2f(1.,6./7.);
        if seam>0. {detail=weatherLevel(jet,fineLod,lightFine);}
        if seam<1. {
            let other=vec2f(jet.x-.393,fract(jet.y+.5));
            detail=mix(weatherLevel(other,fineLod,lightFine),detail,seam);
        }
    }
    let scale=1.-smoothstep(.88,.993,abs(y));
    let m=saturate(broad.xyz+vec3f(.84,.78,.54)*(detail.xyz-vec3f(.532,.152,.325))*scale);
    let copper=mix(vec3f(.092,.021,.009),vec3f(1.,.72,.38),m.x);
    let slate=mix(vec3f(.018,.032,.102),vec3f(.515,.683,.925),m.x);
    let ice=mix(mix(copper,slate,m.z),vec3f(.98,.977,1.),.82*m.y);
    // Only direct sunlight sees slope contrast. Broad sky fill reaches
    // both faces and keeps the dark sides of high ice from turning black.
    return vec4f(ice,clamp(broad.w+.91*detail.w*scale,-.68,.78));
}
fn iceBand(r:f32,fp:f32)->f32 {
    let a=smoothstep(1.13,1.29,r)*(1.-smoothstep(1.38,1.405,r));
    let b=smoothstep(1.42,1.427,r)*(1.-smoothstep(1.61,1.634,r));
    let fine=(1.-smoothstep(1.,4.,1487.*fp))*cos(1487.*r);
    let lanes=(1.-smoothstep(1.,4.,227.*fp))*cos(227.*r);
    let gaps=(1.-smoothstep(1.,4.,490.*fp))*sin(490.*r);
    return (.576+.12*lanes+.13*fine+.068*gaps)*(a+.46*b);
}
var<private> openStars:vec4f;
// One shaded disk for camera and reflection rays. Cone width and viewing
// direction can differ, while atmosphere, key and ring eclipse stay fixed.
fn giantLight(n:vec3f,ray:vec3f,pole:vec3f,sun:vec3f,cone:f32)->vec3f {
    let nv=saturate(dot(n,-ray));
    let mu=dot(n,sun);
    let day=smoothstep(-.217,.88,mu);
    let fp=skyFootprint(-ray.y,.936,nv,cone);
    let deck=bands(inertial(n),inertial(pole),inertial(sun),fp);
    let sunAngle=dot(pole,sun);
    let t=-dot(pole,n)/select(max(sunAngle,.001),min(sunAngle,-.001),sunAngle<0.);
    var shade=1.;
    if t>0. && t<2.65 {shade-=.8*iceBand(length(n+t*sun),max(.009,fp));}
    let key=.55*day*shade*(1.+deck.w);
    let surface=vec3f(.004,.009,.019)+deck.rgb*(vec3f(.044,.072,.135)*(.34+.66*day)+key);
    let sunset=1.-smoothstep(.04,.45,abs(mu));
    let air=mix(vec3f(.292,.489,.87),vec3f(1.,.525,.197),sunset)*(.075+.85*day);
    return shellLight(surface,air,vec3f(.014,.024,.040),shellAirMass(nv,.0026));
}
fn background(ray:vec3f)->vec3f {
    let axis=vec3f(0,-1,0);
    let radius=.936;
    let sun=sunRay();
    let pole=normalize(vec3f(.55,.195,.812));
    let localPole=vec3f(pole.x,rot(pole.yz,-cam.orbit));
    let planet=skySphere(ray,axis,radius,max(.0005,pixelAngle()*.61));
    let n=planet.xyz;
    let limb=dot(ray,axis)-sqrt(1.-radius*radius);
    var color=vec3f(0.);
    if planet.w<1. {
        let r=inertial(ray);
        let points=nightPoints(r);
        color=stellarDust(r)+points;
        let sunDot=saturate(dot(sun,ray));
        if sunDot>.75 {
            color+=vec3f(1.,.71,.431)*(.167*pow(sunDot,51.)+1.23*pow(sunDot,356.)+17.*pow(sunDot,7600.));
        }
        let moon=skySphere(r,normalize(vec3f(-.70,-.16,-.704)),.041,.000043);
        if planet.w==0. && moon.w==0. {openStars=vec4f(points,1.);}
        if moon.w>0. {
            let rock=.418+.265*grain3(moon.xyz*14.)+.215*grain3(moon.xyz*53.);
            color=mix(color,vec3f(.009,.012,.019)+rock*vec3f(.821,.773,.693)*saturate(dot(moon.xyz,inertial(sun))),moon.w);
        }
    }
    if planet.w>0. {
        color=mix(color,giantLight(n,ray,localPole,sun,pixelAngle()),planet.w);
    }
    if abs(limb)<.078 {
        let glow=vec3f(.216,.492,1.027)*exp(-abs(limb)*145.)+vec3f(.734,.847,1.033)*exp(-abs(limb)*654.);
        color+=glow*(.12+.82*smoothstep(-.217,.88,dot(n,sun)));
    }
    // Intersect a world-space ring plane, with mutual planet occlusion.
    let den=dot(ray,localPole);
    if abs(den)>.001 {
        let t=dot(axis,localPole)/den;
        let v=(ray*t-axis)/radius;
        let q=length(v);
        if t>0. && q>1.13 && q<1.64 && (planet.w<.5 || dot(v,ray)<0.) {
            openStars=vec4f(0.);
            let h=dot(sun,v);
            let shadow=select(1.,smoothstep(.967,1.035,length(v-h*sun)),h<0.);
            let width=min(.043,pixelAngle()*t/(radius*abs(den)));
            color=mix(color,vec3f(.531,.411,.316)*(.031+.72*shadow),iceBand(q,width));
        }
    }
    return color;
}
// Use the same orbit, cloud coordinates and ring plane as the camera.
// Broaden the limb with the reflection cone and filter the weather before
// applying Fresnel. The sun disk already contributes through direct().
fn orbitReflection(r:vec3f,rough:f32)->vec3f {
    let down=vec3f(0,-1,0);
    let sky=vec3f(.026,.041,.081);
    let ground=vec3f(.542,.381,.252);
    let cone=.003+sq(rough)*.74;
    let limb=exp(-sq((r.y+.352)/(.015+.62*cone)));
    let horizon=vec3f(.315,.55,.99)*limb*(.024/(.024+cone));
    let base=diskLight(r,down,.936,rough,ground,sky);
    let gloss=1.-smoothstep(.19,.49,rough);
    if gloss<.001 {return base+horizon;}
    let pole=normalize(vec3f(.55,.195,.812));
    let localPole=vec3f(pole.x,rot(pole.yz,-cam.orbit));
    let disk=skySphere(r,down,.936,cone);
    let sunlight=sunRay();
    var env=sky;
    if disk.w>0. {
        let radiance=giantLight(disk.xyz,r,localPole,sunlight,cone);
        env=mix(env,radiance,disk.w);
    }
    let den=dot(r,localPole);
    if den< -.001 {
        let t=-localPole.y/den;
        let pos=(t*r-down)/.936;
        let q=length(pos);
        let width=cone*t/(-.936*den);
        if q>1.13 && q<1.64 && width<.25 && (disk.w<.5 || dot(pos,r)<0.) {
            let h=dot(sunlight,pos);
            let shadow=select(1.,smoothstep(.967,1.035,length(pos-h*sunlight)),h<0.);
            let coverage=iceBand(q,width)*(1.-smoothstep(.035,.25,width));
            env=mix(env,vec3f(.531,.411,.316)*(.031+.72*shadow),coverage);
        }
    }
    return mix(base,env,gloss)+horizon;
}
fn orbitAmbient(n:vec3f)->vec3f {
    return vec3f(.081,.126,.199)+vec3f(.324,.188,.042)*sq(saturate(.5-.5*n.y));
}
fn fieldLight(n:vec3f,r:vec3f,rough:f32)->FieldLight {
    let env=orbitReflection(r,rough);
    // With cards active, flag the front and broad kicker so the
    // shoulders read primarily by reflection, with room for the drive.
    if fieldStripCount>0 {
        return FieldLight(vec3f(1.29,1.41,1.53),.052,vec3f(.69,.19,-.96),
            vec3f(.21,.37,.53),orbitAmbient(n)*.56,env*.80);
    }
    return FieldLight(vec3f(3.95,3.43,2.79),.08,vec3f(.69,.19,-.96),
        vec3f(.98,1.42,2.09),orbitAmbient(n),env);
}

// The receiver normal rejects opposite sides of thin panels. The columns
// encode sqrt radiance, so decode both samples before interpolating.
fn hullIrradiance(p:vec3f,n:vec3f)->vec4f {
    let q=clamp(p*25.6+63.5,vec3f(0,43,0),vec3f(126.999,83.999,126.999));
    let base=vec3u(q);
    let f=fract(q);
    let arc=clamp(cam.orbit/.63,0.,2.);
    let stride=42u*128u;
    var sum=vec4f(0.);
    for(var j=0u;j<8u;j++){
        let delta=(vec3u(j)>>vec3u(0,1,2))&vec3u(1);
        let k=delta+base;
        let i=k.x+128u*(k.y+128u*k.z);
        let word=HullBounce[i];
        if word<2u {continue;}
        let a=unpack4x8unorm(HullBounce[i-stride]);
        let b=unpack4x8unorm(word);
        let c=unpack4x8unorm(HullBounce[i+stride]);
        let axis=vec3f(a.w,b.w,c.w)*2.-1.;
        let weight=mix(1.-f,f,vec3f(delta));
        let tap=weight.x*weight.y*weight.z*smoothstep(.14,.81,dot(axis,n));
        let side=select(a.xyz,c.xyz,arc>1.);
        let irradiance=mix(b.xyz*b.xyz,side*side,abs(arc-1.))*1.5;
        sum+=vec4f(irradiance,1.)*tap;
    }
    return vec4f(sum.xyz/max(.001,sum.w),smoothstep(.025,.48,sum.w));
}

// The glowing rim seen by the fixed collar grows as the petals separate.
// The tail material picks up this light from z=-.98 through the moving tips.
fn collarLight(p:vec3f,v:vec3f,c:Coat)->vec3f {
    let r=length(p.xy);
    if p.z> -.62 || p.z< -1.32 || r<.39 || r>.78 {return vec3f(0.);}
    let source=vec3f(p.xy*(.477/r),-1.37);
    let d=source-p;
    let d2=dot(d,d);
    let l=d*inverseSqrt(d2);
    if dot(c.n,l)<=0. {return vec3f(0.);}
    let mask=smoothstep(.62,.91,-p.z)*(1.-smoothstep(.978,1.32,-p.z));
    let radial=smoothstep(.39,.432,r)*(1.-smoothstep(.66,.78,r));
    let power=.081*reactorPower()*(.22+.78*burn.y);
    let flux=reactorHue()*power*mask*radial*(.02/(.017+d2));
    return direct(c,v,l,.39)*flux;
}
fn localRadiance(p:vec3f,v:vec3f,c:Coat,id:f32,l:vec3f,vis:f32,ao:f32)->vec3f {
    if id>=21. || p.z< -1.32 {return vec3f(0.);}
    let hot=collarLight(p,v,c)*sqrt(ao);
    if p.z< -1.23 || c.metal>=.999 {return hot;}
    let cache=hullIrradiance(p,c.n);
    let nv=saturate(dot(c.n,v));
    let f0=mix(vec3f(.039),c.color,c.metal);
    let fresnel=mix(f0,max(vec3f(1.-c.rough),f0),pow(1.-nv,5.));
    let diffuse=c.color*(1.-c.metal)*(1.-fresnel);
    // Replace the analytic hemisphere in field_transport, including its
    // AO term. Keep fine contact from live geometry. Polishing the donor
    // panels into chrome cuts the diffuse color they can return.
    let occupancy=cache.w*smoothstep(-1.23,-1.11,p.z);
    let incident=cache.rgb*sqrt(ao);
    let ambient=orbitAmbient(c.n)*ao;
    // Match the fill subtracted here to the hemisphere used above.
    let delta=select(incident-ambient,incident*.43-ambient*.56,fieldStripCount>0);
    let correction=delta-.46*saturate(chromeAmount)*max(delta,vec3f(0.));
    return hot+diffuse*correction*occupancy;
}
