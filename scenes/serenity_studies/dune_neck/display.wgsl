// Dune Monolithic Neck study display pass.
// Extends ../../orbital_burn/fitted-display.wgsl with the reusable Greig Fraser
// Dune Film Print LUT from stdlib/post/dune_film.wgsl (controlled by Lens[19]).
// When Lens[19].x == 0, output is bit-for-bit identical to stock fitted-display.wgsl.
{{VIEW}}
@group(3) @binding(0) var Developed:texture_2d<f32>;
@group(3) @binding(1) var SceneDepth:texture_depth_2d;
fn tap(p:vec2i)->vec3f {
    return textureLoad(Developed,clamp(p,vec2i(0),vec2i(dims)-1),0).rgb;
}
fn jumpPlate(uv:vec2f)->vec3f {
    let p=uv*dims-.5;
    let i=vec2i(floor(p));
    let f=fract(p);
    return mix(mix(tap(i),tap(i+vec2i(1,0)),f.x),mix(tap(i+vec2i(0,1)),tap(i+1),f.x),f.y);
}
{{JUMP}}
{{DUNE_FILM}}

@fragment fn present(@builtin(position) pos:vec4f)->@location(0) vec4f {
    camera();
    var c=tap(vec2i(pos.xy));
    if flying && channel==0 {
        if instant>5.55 && instant<14.81 {c=jump(pos.xy/dims,c);}
        let fade=min(1.,min((instant+.13)/.72,(18.-instant)/1.23));
        c*=smoothstep(0.,1.,fade);
    }
    if channel==0 && Lens[19].x>0. {
        let seed=u32(instant*96.)+1337u;
        c=dune_film_print(c,pos.xy,dims,seed,Lens[19]);
    }
    c=saturate(c);
    // The delivery target performs the final sRGB encode on both hosts.
    return vec4f(select(c/12.92,pow((c+.055)/1.055,vec3f(2.4)),c>vec3f(.04045)),1.);
}
