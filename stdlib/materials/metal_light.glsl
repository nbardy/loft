// Direct lighting for rolled_alloy.glsl. The source supplies radiance
// integrated over its solid angle. Directions point away from the surface.
vec3 metalLight(Alloy a,vec3 view,vec3 l,vec3 radiance,float angularRadius) {
    mat3 frame=mat3(a.tangent,cross(a.normal,a.tangent),a.normal);
    vec3 wi=l*frame, wo=view*frame;
    if(wi.z<=0. || wo.z<=0.)return vec3(0.);
    vec3 h=normalize(wi+wo);
    float ratio=1.+a.aniso;
    vec2 axes=(a.rough*a.rough)*vec2(1./ratio,ratio);
    // At small angles a source spans half its radius in half-vector space.
    // Broaden the normalized distribution, preserving integrated brightness.
    vec2 spread=sqrt(axes*axes+vec2(.25*angularRadius*angularRadius));
    vec2 u=h.xy/spread;
    float q=dot(u,u)+h.z*h.z;
    float D=.318309886/(spread.x*spread.y*q*q);
    float masking=wo.z*length(vec3(wi.xy*axes,wi.z))+wi.z*length(vec3(wo.xy*axes,wo.z));
    vec3 F0=mix(vec3(.04),a.base,a.metal);
    vec3 F=mix(F0,vec3(1.),pow(clamp(1.-dot(wi,h),0.,1.),5.));
    vec3 diffuse=(1.-F)*(1.-a.metal)*a.base*.318309886;
    return radiance*wi.z*(diffuse+F*(.5*D/max(.0001,masking)));
}
