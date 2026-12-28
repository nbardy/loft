// Premultiplied radiance + opacity in a 2x2x2 block. For each axial
// ray average front-to-back and back-to-front compositing, then average
// all twelve paths. Squaring the mean transmittance would forget whether
// two occluders lie behind one another or block separate rays.
fn symmetric_layers(a:vec4f,b:vec4f)->vec4f {
    return a*(1.-.5*b.a)+b*(1.-.5*a.a);
}

// The three least significant bits are the child offsets along X, Y, Z.
fn axial_mip(a:vec4f,b:vec4f,c:vec4f,d:vec4f,e:vec4f,f:vec4f,g:vec4f,h:vec4f)->vec4f {
    let x=symmetric_layers(a,b)+symmetric_layers(c,d)+symmetric_layers(e,f)+symmetric_layers(g,h);
    let y=symmetric_layers(a,c)+symmetric_layers(b,d)+symmetric_layers(e,g)+symmetric_layers(f,h);
    let z=symmetric_layers(a,e)+symmetric_layers(b,f)+symmetric_layers(c,g)+symmetric_layers(d,h);
    return (x+y+z)*(1./12.);
}
