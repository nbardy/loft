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
    let lod=clamp(log2(max(.001,fp*326./sqrt(max(.05,1.-y*y)))),0.,9.99);
    // In low orbit the camera sees only a few degrees of the globe. Wind
    // filaments ride over the synoptic map at a shorter angular scale.
    let broad=mix(readWeather(uv,u32(lod)),readWeather(uv,u32(lod)+1u),fract(lod));
    let jet=vec2f(uv.x*7.+.808,fract(6.*(uv.y-.44)+.595));
    let other=vec2f(jet.x-.393,fract(jet.y+.5));
    let fineLod=clamp(log2(max(.001,fp*636./sqrt(max(.05,1.-y*y)))),0.,9.99);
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
    let stars=nightSky(r);
    let haze=grain3(r*3.1)+.3*grain3(r*8.25)+.15*grain3(r*39.1);
    let dust=exp(-6.*abs(r.x+.32*r.y-.11*haze))*pow(haze,3.);
    var color=stars+vec3f(.003,.006,.012)*(haze+3.*dust);
    let sunDot=saturate(dot(sun,ray));
    color+=vec3f(1.,.71,.431)*(.167*pow(sunDot,51.)+1.23*pow(sunDot,356.)+17.*pow(sunDot,7600.));
    // A captured moon remains inertial while the orbital frame turns.
    let moon=skySphere(r,normalize(vec3f(-.70,-.16,-.704)),.041,.000043);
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
            let h=dot(sun,v);
            let shadow=select(1.,smoothstep(.967,1.035,length(v-h*sun)),h<0.);
            let width=min(.043,pixelAngle()*t/(radius*abs(den)));
            color=mix(color,vec3f(.531,.411,.316)*(.031+.72*shadow),iceBand(q,width));
        }
    }
    return color;
}
fn fieldLight(n:vec3f,r:vec3f,rough:f32)->FieldLight {
    let down=vec3f(0,-1,0);
    let sky=vec3f(.026,.041,.081);
    let warm=vec3f(.906,.634,.417);
    let ambient=vec3f(.084,.129,.194)+warm*.36*sq(saturate(.5-.5*n.y));
    let limb=exp(-sq((r.y+.352)/(.026+rough*rough*.397)));
    let env=diskLight(r,down,.936,rough,warm*.72,sky)+vec3f(.315,.55,.99)*limb;
    return FieldLight(vec3f(3.95,3.43,2.79),.08,vec3f(.69,.19,-.96),
        vec3f(.98,1.42,2.09),ambient,env);
}
fn localRadiance(p:vec3f,v:vec3f,c:Coat,id:f32,l:vec3f,vis:f32,ao:f32)->vec3f {
    if p.z< -1.0 {return vec3f(0);}
    let q=clamp(p*25.6+63.5,vec3f(0),vec3f(126.999));
    let base=vec3u(q);
    let f=fract(q);
    var sum=vec4f(0.);
    for(var j=0u;j<8u;j++){
        let delta=(vec3u(j)>>vec3u(0,1,2))&vec3u(1);
        let k=delta+base;
        let data=unpack4x8unorm(HullBounce[k.x+128u*(k.y+128u*k.z)]);
        let weight=mix(1.-f,f,vec3f(delta));
        sum+=vec4f(data.xyz*data.w,data.w)*weight.x*weight.y*weight.z;
    }
    let reflected=sum.xyz/max(.12,sum.w);
    return c.color*reflected*vec3f(.44,.372,.309)*(.4+.6*ao)*(1.-.64*c.metal)*smoothstep(-1.,-.745,p.z);
}
