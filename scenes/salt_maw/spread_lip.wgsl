fn plant(d:Node,t:f32)->Node {
    if diving() || t<6.8 || t>10.65 || d.uv.y< -9. {return d;}
    let p=d.pos.xyz;
    let response={{FEEDING}}().x*smoothstep(-9.,-1.,d.uv.y)*smoothstep(6.8,7.44,t)*(1.-smoothstep(9.69,10.65,t));
    let gap=bed(p.xz,t)-p.y;
    let lift=.5*(gap+sqrt(gap*gap+.36))*response;
    let dist=p.xz-BITE;
    // Average the hard stop over a range of strengths. Keep the zero
    // case on the same arithmetic path as lift. An intervening branch
    // changed the last digits of unchanged vertical displacements.
    let knee={{SOFTNESS}}();
    let slack=max(0.,knee-abs(3.-lift));
    let loss=.25*slack*slack/select(1.,knee,knee>0.);
    let spread=.49*dist*inverseSqrt(.21+dot(dist,dist))*(min(3.,lift)-loss);
    let centre=p.xz+spread;
    let adjust=bed(centre,t)-bed(p.xz,t);
    // Ease the whole rolled sheet, including its inset enamel, against
    // the same local ground. A hard maximum would flatten its normals.
    return Node(vec4f(centre.x,p.y+lift+response*adjust,centre.y,d.pos.w),d.uv);
}
