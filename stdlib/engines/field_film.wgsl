// Camera-independent bounded field walk. Entry and exit are ray distances.
// Region zero identifies empty acceleration bounds, including at tangency.
// A miss still carries the closest passed surface for adaptive refinement.
fn fieldFilmRay(eye:vec3f,rd:vec3f,pixelAngleRad:f32,entry:f32,limit:f32)->FilmSample {
    var cone=FilmCone(1.e6,1.e6);
    var h=entry;
    for(var j=0;j<218 && h<=limit;j++){
        let p=eye+h*rd;
        let s=field(p);
        let fp=pixelAngleRad*h;
        let eps=clamp(.145*fp,.00015,.00124);
        if s.x<eps && fieldSurface(s.y) {
            let b=vec2f(eps*1.32,-eps*1.32);
            let g=b.xyy*field(p+b.xyy).x+b.yyx*field(p+b.yyx).x
                 +b.yxy*field(p+b.yxy).x+b.xxx*field(p+b.xxx).x;
            let n=g*inverseSqrt(max(dot(g,g),1.e-22));
            let color=lighting(p,n,-rd,s.y,fp);
            return FilmSample(color,n,s.y,h,fp,filmRisk(cone,n,rd,true));
        }
        if fieldSurface(s.y) {cone=filmPass(cone,s.x,fp);}
        h+=.73*max(s.x,.25*eps);
    }
    return FilmSample(vec3f(0.),vec3f(0.),0.,0.,0.,filmRisk(cone,vec3f(0.),rd,false));
}
