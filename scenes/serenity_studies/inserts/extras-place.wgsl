// Shared by extras-surface.wgsl and extras-depth.wgsl (the place template).
// Lens rows (extras.loft): 15.w lever angle, 16.xyz lever pivot, 22 latch
// hinge xyz + angle, 23 chair box min + on, 24 chair box max, 25 feed line
// start + radius, 26 feed line end + clock, 27-28.xy sight-glass spans
// (fractions of the line), 28.z ember count (0 = no cut, no embers), 29 sky heading,
// 30-31 canopy member box (min + on, max).
const EXTRA_GLASS=330000u;
fn turnX(q:vec3f,a:f32)->vec3f {return vec3f(q.x,q.y*cos(a)-q.z*sin(a),q.y*sin(a)+q.z*cos(a));}
fn extraPlace(p:vec3f,group:f32)->vec3f {
    var q=p;
    if group==2. {q=Lens[22].xyz+turnX(q-Lens[22].xyz,Lens[22].w);}
    if group>=1. {q=Lens[16].xyz+turnX(q-Lens[16].xyz,Lens[15].w);}
    return q;
}
fn extraTurn(n:vec3f,group:f32)->vec3f {
    var d=n;
    if group==2. {d=turnX(d,Lens[22].w);}
    if group>=1. {d=turnX(d,Lens[15].w);}
    return d;
}
// Hull fragments this shot removes: the seat the camera sits in (soft parts
// and the shell inside a box) and the copper of the feed line inside each
// sight glass.
fn extrasCut(rest:vec3f,code:f32,kind:f32,paint:vec3f)->bool {
    if Lens[23].w>0. && kind==0. && all(rest>=Lens[23].xyz) && all(rest<=Lens[24].xyz) {
        let soft=code==24. || code==22. || code==125. || code==151. || code==126. || code==124. || code==127. || code==0. || code==12. || code==115.;
        if soft {return true;}
    }
    // Canopy members hidden for the shot (code 36, blackened) inside a box:
    // rows 30 (min + on) and 31 (max).
    if Lens[30].w>0. && code==36. && all(rest>=Lens[30].xyz) && all(rest<=Lens[31].xyz) {return true;}
    if Lens[28].z>0. && code==115. && length(rest.xy)>.484 {
        let a=Lens[25].xyz; let ab=Lens[26].xyz-a;
        let t=dot(rest-a,ab)/dot(ab,ab);
        let radial=length(rest-a-ab*t);
        let inside=(t>Lens[27].x && t<Lens[27].y) || (t>Lens[27].z && t<Lens[27].w) || (t>Lens[28].x && t<Lens[28].y);
        if inside && radial<Lens[25].w*1.6 {return true;}
    }
    return false;
}
