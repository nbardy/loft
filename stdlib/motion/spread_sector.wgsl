// Open a sector of a circular cross section. At the centre, stretch
// changes the angular derivative by that fraction and turn rotates
// the sector by that many radians. The opposite meridian stays fixed.
fn spread_sector(point:vec2f,axis:f32,stretch:f32,turn:f32)->vec2f {
    let k=vec2f(cos(axis),sin(axis));
    let unit=point*inverseSqrt(max(.00000001,dot(point,point)));
    let u=.5+.5*dot(unit,k);
    let p=u*u;
    // d(sin(q)*u^4)/dq = u^4*(10u-9) >= -.484, |d(u^4)/dq| < .887.
    // These bounds keep the derivative above .32, even at full turn.
    let sine=dot(unit,vec2f(-k.y,k.x));
    let delta=p*p*(clamp(stretch,-.3,.96)*sine+clamp(turn,-.24,.24));
    return point*cos(delta)+vec2f(-point.y,point.x)*sin(delta);
}
