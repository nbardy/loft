fn flame_center()->vec3f {return vec3f(SHRINE.x-.032,shrine_floor()+.78,SHRINE.z+.062);}
fn lamp_density(facet:Patch,tri:u32,delta:vec3f)->f32 {
    let a=facet.p[tri+1u].xyz-facet.p[0].xyz;let b=facet.p[tri+2u].xyz-facet.p[0].xyz;
    let A=.5*abs(dot(cross(a,b),normalize(delta)));
    return dot(delta,delta)/max(256*A,1e-16);
}
struct FlameSample { delta:vec3f, radiance:vec3f, pdf:f32 }
fn sample_emitter(p:vec3f,it:u32,xi:vec2f)->FlameSample {
    let mesh=Patches[FIRE_START+it/2u];let tri=it&1u;
    let w=sqrt(xi.x);let b=vec3f(1-w,w*(1-xi.y),w*xi.y);
    let l=mesh.p[0].xyz*b.x+mesh.p[tri+1u].xyz*b.y+mesh.p[tri+2u].xyz*b.z-p;
    let uv=unpack_uv(mesh.p[0].w)*b.x+unpack_uv(mesh.p[tri+1u].w)*b.y+unpack_uv(mesh.p[tri+2u].w)*b.z;
    return FlameSample(l,flame(uv),lamp_density(mesh,tri,l));
}
