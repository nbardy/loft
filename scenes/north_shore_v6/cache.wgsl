{{MATERIALS}}
struct BedSample { radiance_depth:vec4f, valid:vec4f }
@group(2) @binding(0) var<storage,{{ACCESS}}> CreekBed:array<BedSample>;
{{HARMONICS}}
{{INCIDENT}}
@group(2) @binding(1) var<storage,read> ForestLight:array<LightField>;
{{POOL_RESOLVE}}
const BATHYMETRY=vec2i(256,1024);
fn bed_lookup(ij:vec2i)->BedSample {
    let cell=clamp(ij,vec2i(0),BATHYMETRY-1);
    return CreekBed[cell.x+cell.y*BATHYMETRY.x];
}
fn refracted_bed(p:vec3f,d:vec3f)->vec3f {
    // Converge on the refracted hit in the measured bathymetry before filtering its colour.
    var t=.14;var xy=vec2f(0);
    for(var i=0u;i<3u;i++){
        xy=bed_chart(p.xz+d.xz*t)*vec2f(BATHYMETRY)-.5;
        let bed=bed_lookup(vec2i(round(xy)));
        if bed.valid.x==0. {break;}
        t=clamp((p.y-bed.radiance_depth.w)/max(.22,-d.y),.002,1.6);
    }
    xy=bed_chart(p.xz+d.xz*t)*vec2f(BATHYMETRY)-.5;
    let k=vec2i(floor(xy));let f=fract(xy);
    var sum=vec3f(0);var norm=0.;
    for(var j=0u;j<4u;j++){
        let offset=vec2i(i32(j&1u),i32(j>>1u));
        let sample=bed_lookup(k+offset);let w=select(1.-f,f,offset!=vec2i(0));
        let weight=w.x*w.y*sample.valid.x;
        sum+=sample.radiance_depth.rgb*weight;norm+=weight;
    }
    let tr=creek_transmittance(t);
    return sum/max(1.e-8,norm)*tr+creek_scatter(tr);
}
struct Incident { sh:DiffuseSH, sources:vec2f, depth:f32 }
fn incident_light(tri:LightTriangle)->Incident {
    var light:Incident;
    for(var j=0u;j<3u;j++){
        let i=tri.sites[j];let w=tri.weights[j];
        let sh=ForestLight[i].diffuse;
        light.sources+=w*ForestLight[i].sources;light.depth+=w*ForestLight[i].depth;
        light.sh.mean+=w*sh.mean;
        light.sh.x+=w*sh.x;light.sh.y+=w*sh.y;light.sh.z+=w*sh.z;
        light.sh.xx+=w*sh.xx;light.sh.yy+=w*sh.yy;
        light.sh.xy+=w*sh.xy;light.sh.yz+=w*sh.yz;light.sh.zx+=w*sh.zx;
    }
    return light;
}
// Diffuse SH removes the sharp part of the sky. Filter the independent
// sectors around the reflected ray. Normalize so rotating a mirror under
// a uniform environment cannot pump its brightness.
fn glossy_light(tri:LightTriangle,r:vec3f,rough:f32)->vec3f {
    var sum=vec3f(0);var norm=0.;
    let width=rough*rough;
    for(var k=0u;k<24u;k++){
        let axis=normalize(sector_direction(k,.5));
        let mu=dot(r,axis);
        if mu<=0. {continue;}
        let m2=mu*mu;let m4=m2*m2;let m8=m4*m4;
        let kernel=mix(m8*m8,m2,width*width);
        var rgb=vec3f(0);
        for(var j=0u;j<3u;j++){
            rgb+=tri.weights[j]*unpack_radiance(ForestLight[tri.sites[j]].sectors[k]);
        }
        sum+=kernel*rgb;norm+=kernel;
    }
    return sum/max(.00001,norm);
}
fn lit_surface(p:vec3f,v:vec3f,s:SurfaceClosure,finish:ForestFinish,tri:LightTriangle)->vec3f {
    let light=incident_light(tri);
    let front=diffuse_irradiance(light.sh,s.n);
    let back=diffuse_irradiance(light.sh,-s.n);
    var gloss=front;
    if s.coat>0. {gloss=glossy_light(tri,reflect(-v,s.n),s.rough);}
    var col=surface_sky(s,v,front,back,gloss);
    if finish.film>0. {
        // The film has its own smoother normal and 1.333 IOR. Attenuate
        // the substrate once, as in forest_eval's direct wet-stone branch.
        let nv=saturate(dot(finish.film_n,v));
        let f=.02037+.97963*pow(1.-nv,5.);
        let film=glossy_light(tri,reflect(-v,finish.film_n),.16);
        col=(1.-.08*finish.film)*col+finish.film*f*film;
    }
    var sun=sun_flux(clearing(p))*light.sources.x;
    if light.depth>.001 {
        sun*=creek_transmittance(light.depth/sun_axis().y)*(1.-water_fresnel(sun_axis().y));
    }
    col+=forest_eval(s,finish,v,sun_axis())*sun;
    if light.sources.y>0. {
        let delta=firelight()-p;
        col+=light.sources.y*forest_eval(s,finish,v,safeunit(delta))*vec3f(.376,.143,.025)/max(.009,dot(delta,delta));
    }
    return col;
}
fn lit_hit(h:Hit,p:vec3f,v:vec3f)->vec3f {
    var finish:ForestFinish;
    let s=shade_material(h.id,h.material,p,h.n,h.uv,v,.025/max(.2,abs(dot(h.n,v))),&finish);
    return lit_surface(p,v,s,finish,light_triangle(h.id,h.local));
}
fn reflected_hit(o:vec3f,d:vec3f)->vec4f {
    var h=scene_hit(o,d,65.,false);
    // A reflected ray crosses the same bank mist as a direct camera ray.
    // Use the air distance up to the first surface, never through the bed.
    let air=creek_air(o,d,h.t);
    if h.id==EMPTY {return vec4f(air.rgb+air.w*sky_at(o,d),70);}
    var p=o+d*h.t;
    if h.material==WATER {
        let under=trace_forest(p+d*.001,d,5.,false,true);
        if under.id==EMPTY {return vec4f(.11,.083,.041,5);}
        h=under;p+=d*(h.t+.001);
    }
    return vec4f(air.rgb+air.w*lit_hit(h,p,-d),distance(o,p));
}
{{PROBE_BAKE}}
{{CACHE_BAKE}}
