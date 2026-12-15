// Analytic blank profile. Use one object frame, a unit geometric normal,
// distance inward from the edge, and a direction pointing toward the edge.
// fp is the full pixel width along that direction in the same units as
// radius. Curvature is signed inverse length (+convex) before the roll.
// Pass zero outward for a continuous surface. No screen derivatives.
struct FormedSurface {
    normal:vec3f, tangent:vec3f, rub:f32, shelter:f32,
    variance:f32, directionality:f32
}
fn formed_surface(n:vec3f,edgeDistance:f32,outward:vec3f,curvature:f32,
                  fp:f32,radius:f32,stock:vec3f)->FormedSurface {
    let edge=outward-n*dot(n,outward);
    let width=max(0.,fp);
    let bend=clamp(curvature*max(0.,radius),-1.,1.);
    var normal=n;
    var roll=0.;
    var seam=0.;
    var spread=0.;
    if radius>0. && dot(edge,edge)>1.e-10*dot(outward,outward) {
        // A parabolic lip meets the flat with zero slope and rolls to
        // 45 degrees. Integrate the linear slope over the visible blank.
        let d=max(0.,edgeDistance);
        let lo=max(0.,d-.5*width)/radius;
        let hi=(d+.5*width)/radius;
        let a=saturate(1.-lo);
        let b=saturate(1.-hi);
        var coverage=1.;
        if hi>1. {coverage=a/(hi-min(lo,1.));}
        let mean=.5*(a+b);
        roll=coverage*mean;
        normal=normalize(n+normalize(edge)*roll);
        // Variance within the lip plus variance between lip and flat.
        spread=coverage*((a-b)*(a-b)/12.+(1.-coverage)*mean*mean);
        // A narrow recess at the joint. Average slope^4 over the pixel
        // before applying the mask so a subpixel seam retains its area.
        seam=coverage*(a*a*a*a+a*a*a*b+a*a*b*b+a*b*b*b+b*b*b*b)/5.;
    }
    let shelter=max(-bend,seam*(1.-max(0.,bend)));
    let rub=max(bend,roll)*(1.-shelter);
    // Add this half-trace directly to perceptual roughness^4. The
    // curvature term is the variance of a linear bend over a box pixel.
    let turn=curvature*width;
    let variance=.5*(spread+turn*turn/12.);

    // Scale GGX anisotropy by directionality. End grain is isotropic,
    // so even a zero stock vector has a well-defined shading frame.
    let grain=stock-normal*dot(normal,stock);
    let directionality=saturate(dot(grain,grain)/max(dot(stock,stock),1.e-20));
    var tangent=grain;
    if directionality<1.e-10 {
        let axis=select(vec3f(0,0,1),vec3f(1,0,0),abs(normal.z)>.9);
        tangent=cross(axis,normal);
    }
    return FormedSurface(normal,normalize(tangent),rub,shelter,variance,directionality);
}
