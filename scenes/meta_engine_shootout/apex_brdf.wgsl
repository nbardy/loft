// Loft composition: Filament's compensated glossy lobe covers a MaterialX
// substrate. Its integrated reflectance determines the remaining energy.
fn apexDirect(s:Surface,v:vec3f,l:vec3f,dfg:vec2f)->vec3f {
    let nv=clamp(dot(s.n,v),1e-4,1.0);let nl=saturate(dot(s.n,l));
    let f0=mix(vec3f(.04),s.base,s.metal);
    let e=saturate(fil_ibl_dfg(f0,dfg)*fil_energy(f0,dfg.y));
    var base=mx_eon(nv,max(1e-5,nl),dot(l,v),s.rough,s.base)*(nl/MX_PI);
    if s.id==2u {base=mx_thin_walled(s.n,v,l,s.base,s.rough,-.12);}
    var result=fil_specular(s.n,v,l,f0,s.rough,dfg)+(1.0-s.metal)*(1.0-e)*base;
    let fiber=siteSheen(s);
    if fiber>0.0 {
        let fuzz=mx_sheen(s.n,v,l,s.rough);
        result=mx_layer(vec3f(fiber*fuzz.x),vec3f(1.0-fiber*fuzz.y),result);
    }
    return result;
}
