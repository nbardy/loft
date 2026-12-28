{{MATERIALS}}
{{HARMONICS}}
{{INCIDENT}}
{{STATIONS}}
// The seed is immutable during the gather. Reading the final table here
// would make bounce color depend on workgroup scheduling.
@group(1) @binding(5) var<storage,read> DirectLight:array<SeedLight>;
@group(2) @binding(1) var<storage,read_write> ForestLight:array<LightField>;

fn bounce_radiance(h:Hit,p:vec3f,v:vec3f)->vec3f {
    let tri=light_triangle(h.id,h.local);
    var seed:SeedLight;
    for(var j=0u;j<3u;j++){
        let tap=DirectLight[tri.sites[j]];let w=tri.weights[j];
        seed.mean+=w*tap.mean;seed.x+=w*tap.x;seed.y+=w*tap.y;seed.z+=w*tap.z;
    }
    // Filter the donor at the sector footprint. Use its actual pigment and
    // transmission, without tracing an unresolved mirror glint as diffuse GI.
    var finish:ForestFinish;
    let s=shade_material(h.id,h.material,p,h.n,h.uv,v,max(.003,.28*h.t),&finish);
    let first=seed.x.rgb*s.n.x+seed.y.rgb*s.n.y+seed.z.rgb*s.n.z;
    var front=max(vec3f(0),seed.mean.rgb+first);
    var back=max(vec3f(0),seed.mean.rgb-first);
    let mu=dot(s.n,sun_axis());
    let solar=sun_flux(clearing(p))*(seed.mean.w/PI);
    front+=solar*max(0.,mu);back+=solar*max(0.,-mu);
    if seed.x.w>0. {
        let delta=firelight()-p;let ml=dot(s.n,safeunit(delta));
        let lamp=vec3f(.376,.143,.025)*seed.x.w/(PI*max(.009,dot(delta,delta)));
        front+=lamp*max(0.,ml);back+=lamp*max(0.,-ml);
    }
    return (1.-s.coat)*(s.body*front+s.through*back);
}

@compute @workgroup_size(64) fn gather(@builtin(global_invocation_id) g:vec3u){
    let i=g.x;
    if i>=arrayLength(&ForestLight) || ForestLight[i].ready!=0. {return;}
    let site=station(i);let p=site.p;
    var field:LightField;
    if site.active_site {
        let uv=bed_chart(p.xz);
        if any(site.n!=vec3f(0)) && all(uv>vec2f(0)) && all(uv<vec2f(1)) {
            field.depth=max(0.,creek_wave(p.xz).x-p.y);
        }
        let submerged=field.depth>.001;
        for(var k=0u;k<24u;k++){
            var pair=vec3f(0);
            for(var side=0u;side<2u;side++){
                let d=sector_direction(k,f32(side));
                if dot(site.n,d)<0. {continue;}
                var o=p+.0006*site.n+.0002*d;var ray=d;
                // A bed receiver sees the sky through Snell's window. Trace
                // the upward leg as well as the camera's return through water.
                var h=trace_forest(o,d,65.,false,!submerged);
                var throughput=vec3f(1);
                if submerged {
                    throughput=tannin_transmittance(h.t);
                    if h.material==WATER {
                        let n=select(h.face,-h.face,dot(d,h.face)>0.);
                        ray=refract(d,n,1.333);
                        if dot(ray,ray)<1.e-8 {ray=reflect(d,n);}
                        else {throughput*=1.-water_fresnel(dot(d,n));}
                        o+=h.t*d+.0006*ray;
                        h=trace_forest(o,ray,65.,false,true);
                        if dot(ray,n)>0. {throughput*=tannin_transmittance(h.t);}
                    }
                }
                // Keep the original underwater direction for the receiver's
                // projection and the refracted direction at the donor.
                var L=vec3f(0);
                if h.id==EMPTY {L=sky_at(o,ray);}
                else {L=bounce_radiance(h,o+h.t*ray,-ray);}
                L*=throughput;
                project_irradiance(&field.diffuse,d,L/48.);
                pair+=.5*L;
            }
            field.sectors[k]=pack_radiance(pair);
        }
        field.sources=vec2f(DirectLight[i].mean.w,DirectLight[i].x.w);
    }
    field.ready=1.;ForestLight[i]=field;
}
