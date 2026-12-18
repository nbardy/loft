// Camera study fork of ../../orbital_burn/fitted-sky.wgsl: the sky appears at gates().x.
{{VIEW}}
@group(3) @binding(0) var KeyDepth:texture_depth_2d;
{{SKY}}
{{HANGAR}}
@fragment fn background(@builtin(position) pos:vec4f)->@location(0) vec4f {
    camera();
    let uv=(pos.xy/dims-.5)*vec2f(2.,-2.);
    let q=(uv - ({{SIGN}})*vec2f(.5,.25)/dims)*extent;
    let ray=normalize(forwardAxis+rightAxis*q.x+upAxis*q.y);
    let sky=orbitSky(ray,0.);
    if channel!=0 || (flying && instant<gates().x) {return vec4f(0.,0.,0.,1.);}
    if hangar {return vec4f(hangarSky(ray,0.),1.);}
    let jet=Lens[10].x;
    var c=sky;
    if jet>0. { c+=jet*(plume(ray,-1.214)+plume(ray,1.214)); }
    return vec4f(c,1.);
}
