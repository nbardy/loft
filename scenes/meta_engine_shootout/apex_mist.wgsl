{{SCENE}}
{{SCREEN}}
{{PBRT}}
{{PATH}}
@group(1) @binding(0) var ShootGeom:texture_2d<f32>;

// Half-resolution single scattering. Store the optical segment depth separately
// (in the geometry pass) so the resolve can preserve leaf/housing silhouettes.
@fragment fn integrateMist(@builtin(position) px:vec4f)->@location(0) vec4f {
    let size=vec2i(textureDimensions(ShootGeom));let halfSize=max(size/2,vec2i(1));
    let q=min(vec2i(px.xy/vec2f(halfSize)*vec2f(size)),size-1);
    let z=textureLoad(ShootGeom,q,0).w;let t=select(z,FAR_T,z==0.0);
    let rd=cameraRay(vec2f(q)+.5,vec2f(size));let key=vec2u(q);
    var fog=vec4f(0);
    // Adjacent pixels take independent subsequences of the upstream PMJ set.
    let shift=32u*(siteHash(vec3i(q,27))%8u);
    for(var i=0u;i<32u;i++){fog+=pathMist(eye(),rd,t,key,shift+i);}
    return fog/32.0;
}
