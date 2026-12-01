// Sweep a transverse profile along two C1 Hermite spans. Outside the
// end stations the tangents are zero. All lengths including slots are metres.
fn road_axis(z:f32)->f32 {
    if z<12. {return {{HERMITE}}((z+10.)/22.,22.,vec2f(0),vec2f(-.65,-.08));}
    return {{HERMITE}}((z-12.)/35.,35.,vec2f(-.65,-.08),vec2f(-6.,0));
}
struct Deck { height:f32, curb:f32, gravel:f32, iron:f32, slot:f32 }
fn road_deck(x:f32,z:f32)->Deck {
    let edge=abs(x)-3.6;
    let joint=abs(fract(z/.94+.5)-.5)*.94;
    let curb=smoothstep(-.009,.004,edge)*(1.-smoothstep(.245,.256,edge));
    let bevel=min(clamp(edge/.017,0.,1.),clamp((.255-edge)/.023,0.,1.));
    let top=.127+.014*bevel-.012*(1.-smoothstep(.002,.009,joint));
    let shoulder=smoothstep(-.44,-.14,edge)*(1.-smoothstep(-.14,-.07,edge));
    let g=vec2f(edge+.20,(fract((z-1.2)/5.+.5)-.5)*5.);
    let iron=1.-smoothstep(-.004,.003,max(abs(g.x)-.15,abs(g.y)-.39));
    let slot=iron*(1.-smoothstep(.009,.015,abs(fract(g.y/.063+.5)-.5)*.063))
        *(1.-smoothstep(.105,.124,abs(g.x)))*smoothstep(.008,.016,abs(g.x))
        *(1.-smoothstep(.34,.36,abs(g.y)));
    let h=mix({{CROWN}}(x),-.004-.025*slot,iron);
    return Deck(mix(h+.085*smoothstep(.23,.26,edge),top,curb),curb,shoulder*(1.-iron),iron,slot);
}
