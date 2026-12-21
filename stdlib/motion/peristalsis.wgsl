// Move circular or noncircular sections along a material coordinate s.
// Turn displacement on and off over the first and last thirds of the
// interval. drive = peak shortening, wavelength, velocity (toward lower s),
// phase in radians. Returns the new station and its spatial derivative.
// The caller scales radii by 1/sqrt(derivative) for a straight-tube
// volume law. Choose the amplitude smaller than
// 1 / sqrt(1 + (4.5*wavelength/(2*pi*interval_length))^2).
fn peristalsis(s:f32,t:f32,region:vec2f,drive:vec4f)->vec2f {
    if drive.x==0. || s<=region.x || s>=region.y {return vec2f(s,1);}
    let slope=3./(region.y-region.x);
    let ends=vec2f(s-region.x,region.y-s);
    let u=min(1.,slope*min(ends.x,ends.y));
    let envelope=u*u*(3.-2.*u);
    let gradient=6.*u*(1.-u)*select(-slope,slope,ends.x<ends.y);
    let k=6.28318530718/drive.y;
    let angle=k*(s-region.y+t*drive.z)+drive.w;
    let offset=sin(angle)/k;
    return vec2f(s-drive.x*envelope*offset,
                 1.-drive.x*(envelope*cos(angle)+gradient*offset));
}
