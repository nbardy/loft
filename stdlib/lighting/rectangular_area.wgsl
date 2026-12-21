// World-space half spans. The emitting face looks toward the target.
// Caller provides intersectMesh and the Continuum BRDF.
struct Rectangle {
    center:vec3f, width:vec3f, height:vec3f, axis:vec3f, radiance:vec3f
}
struct Reflection { diffuse:vec3f, glossy:vec3f, clear:f32 }
fn rectangular_area(r:Rectangle,p:vec3f,geom:vec3f,n:vec3f,v:vec3f,rough:f32,
                    pigment:vec3f,f0:vec3f,grid:u32)->Reflection {
    var light:Reflection;
    let d=r.center-p;
    let h=dot(r.axis,d);
    if h<=0. || dot(n,v)<=0. {return light;}
    let local=transpose(continuum_surface_frame(n));
    let wo=local*v;
    let width=length(r.width);
    let height=length(r.height);
    // For a fixed set of 144 incident directions change only the number
    // of shadow tests. grid=0 integrates an unoccluded emitter.
    let side=max(1u,grid);
    let taps=12u/side;
    let da=4.*width*height/144.;
    let origin=p+.00015*geom;
    for(var y=0u;y<side;y++){
        for(var x=0u;x<side;x++){
            let uv=(vec2f(vec2u(x,y))+.5)*(2./f32(side))-1.;
            let cell=d+uv.x*r.width+uv.y*r.height;
            if grid>0u {
                let end=p+cell-origin;
                let far=length(end);
                if dot(end,geom)<=0. {continue;}
                let hit=intersectMesh(origin,end/far,.000025,far,true);
                if hit.tri!=0u {continue;}
            }
            light.clear+=1.;
            let first=vec2u(x,y)*taps;
            for(var b=0u;b<taps;b++){
                for(var a=0u;a<taps;a++){
                    let u=(vec2f(first+vec2u(a,b))+.5)/6.-1.;
                    let dir=d+u.x*r.width+u.y*r.height;
                    let inv2=1./dot(dir,dir);
                    let wi=local*dir*sqrt(inv2);
                    let dw=da*h*inv2*sqrt(inv2);
                    let energy=r.radiance*(dw*max(0.,wi.z));
                    light.diffuse+=energy;
                    light.glossy+=energy*continuum_smooth_ggx_lobe(wo,wi,rough,f0);
                }
            }
        }
    }
    light.clear/=f32(side*side);
    light.diffuse*=pigment*(1.-f0)/3.14159265;
    return light;
}
