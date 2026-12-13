// RGB cloud deck plus prefiltered high-altitude relief. Mip zero is 2048x1024.
// Integer wrap on longitude avoids a derivative seam at the antimeridian.
fn weatherTap(q:vec2i,level:u32)->vec4f {
    let w=2048u>>level;
    let h=w/2u;
    let base=((2097152u-w*h)*4u)/3u;
    let i=base+w*u32(clamp(q.y,0,i32(h)-1))+(bitcast<u32>(q.x)&(w-1u));
    return unpack4x8unorm(Weather[i]);
}
fn readWeather(uv:vec2f,level:u32)->vec4f {
    let p=uv*vec2f(2048.,1024.)/f32(1u<<level)-.5;
    let q=vec2i(floor(p));
    let a=fract(p);
    return mix(mix(weatherTap(q,level),weatherTap(q+vec2i(1,0),level),a.x),
               mix(weatherTap(q+vec2i(0,1),level),weatherTap(q+1,level),a.x),a.y);
}
fn bands(n:vec3f,pole:vec3f,fp:f32)->vec3f {
    let right=normalize(cross(pole,vec3f(0,1,0)));
    let meridian=cross(right,pole);
    let y=clamp(dot(pole,n),-.999999,.999999);
    let uv=vec2f(.515+atan2(dot(n,right),dot(n,meridian))*.15915494,.5-.31830989*asin(y));
    let baseLod=log2(max(.001,fp*326./sqrt(max(.05,1.-y*y))));
    let lod=clamp(baseLod,0.,9.99);
    // In low orbit the camera sees only a few degrees of the globe. Wind
    // filaments ride over the synoptic map at a shorter angular scale.
    let broad=mix(readWeather(uv,u32(lod)),readWeather(uv,u32(lod)+1u),fract(lod));
    let jet=vec2f(uv.x*7.+.808,fract(6.*(uv.y-.44)+.595));
    let other=vec2f(jet.x-.393,fract(jet.y+.5));
    // The detail chart repeats seven times in longitude and six in
    // latitude. Apply that Jacobian before clamping the mip level.
    let fineLod=clamp(baseLod+select(log2(7.),log2(636./326.),filmMode==0),0.,9.99);
    let first=mix(readWeather(jet,u32(fineLod)),readWeather(jet,u32(fineLod)+1u),fract(fineLod));
    let second=mix(readWeather(other,u32(fineLod)),readWeather(other,u32(fineLod)+1u),fract(fineLod));
    let detail=mix(second,first,smoothstep(.115,.36,min(jet.y,1.-jet.y)));
    let m=clamp(broad+vec4f(.84,.78,.54,.89)*(detail-vec4f(.532,.152,.325,.5))
        *(1.-smoothstep(.88,.993,abs(y))),vec4f(0.),vec4f(1.));
    let copper=mix(vec3f(.092,.021,.009),vec3f(1.,.72,.38),m.x);
    let slate=mix(vec3f(.018,.032,.102),vec3f(.515,.683,.925),m.x);
    return mix(mix(copper,slate,m.z),vec3f(1.,.95,.88),.71*m.y)*(.56+.88*m.w);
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
fn background(ray:vec3f)->vec3f {
    let axis=vec3f(0,-1,0);
    let radius=.936;
    let r=inertial(ray);
    let sun=sunRay();
    let pole=normalize(vec3f(.55,.195,.812));
    let localPole=vec3f(pole.x,rot(pole.yz,-cam.orbit));
    let planet=skySphere(ray,axis,radius,max(.0005,pixelAngle()*.61));
    let n=planet.xyz;
    let limb=dot(ray,axis)-sqrt(1.-radius*radius);
    let day=smoothstep(-.217,.88,dot(n,sun));
    let points=nightPoints(r);
    let stars=nightVeil(r)+points;
    let haze=grain3(r*3.1)+.3*grain3(r*8.25)+.15*grain3(r*39.1);
    let dust=exp(-6.*abs(r.x+.32*r.y-.11*haze))*pow(haze,3.);
    var color=stars+vec3f(.003,.006,.012)*(haze+3.*dust);
    let sunDot=saturate(dot(sun,ray));
    color+=vec3f(1.,.71,.431)*(.167*pow(sunDot,51.)+1.23*pow(sunDot,356.)+17.*pow(sunDot,7600.));
    // A captured moon remains inertial while the orbital frame turns.
    let moon=skySphere(r,normalize(vec3f(-.70,-.16,-.704)),.041,.000043);
    if planet.w==0. && moon.w==0. {openStars=vec4f(points,1.);}
    if moon.w>.0 {
        let rock=.418+.265*grain3(moon.xyz*14.)+.215*grain3(moon.xyz*53.);
        color=mix(color,vec3f(.009,.012,.019)+rock*vec3f(.821,.773,.693)*saturate(dot(moon.xyz,inertial(sun))),moon.w);
    }
    if planet.w>.0001 {
        let nv=saturate(dot(n,-ray));
        let weather=bands(inertial(n),pole,pixelAngle()*(.102+.8*(1.-nv))/(.13+nv));
        let dens=exp(-5.5*nv);
        let terminator=1.-abs(2.*day-1.);
        let sunAngle=dot(localPole,sun);
        let t=-dot(localPole,n)/select(max(sunAngle,.001),min(sunAngle,-.001),sunAngle<0.);
        let shade=select(1.,1.-.8*iceBand(length(n+t*sun),.009),t>0.);
        let atmosphere=mix(vec3f(.204,.434,.865),vec3f(1.,.61,.261),terminator);
        let body=vec3f(.005,.012,.024)+weather*vec3f(.051,.078,.151)*(.35+.65*day)
            +weather*(.53*day*shade)+atmosphere*dens*(.09+.83*day);
        color=mix(color,body,planet.w);
    }
    let glow=vec3f(.216,.492,1.027)*exp(-abs(limb)*127.)+vec3f(.734,.847,1.033)*exp(-abs(limb)*622.);
    color+=glow*(.17+.94*day);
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
        let day=smoothstep(-.217,.88,dot(disk.xyz,sunlight));
        let nv=saturate(dot(disk.xyz,-r));
        let fp=cone*(.102+.8*(1.-nv))/(.13+nv);
        let clouds=bands(inertial(disk.xyz),pole,fp);
        let glow=mix(vec3f(.204,.434,.865),vec3f(1.,.61,.261),1.-abs(2.*day-1.));
        let radiance=vec3f(.005,.012,.024)+clouds*(vec3f(.051,.078,.151)*(.35+.65*day)+.53*day)
                     +glow*exp(-5.5*nv)*(.09+.83*day);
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
    let delta=incident-ambient;
    let correction=delta-.46*saturate(chromeAmount)*max(delta,vec3f(0.));
    return hot+diffuse*correction*occupancy;
}
