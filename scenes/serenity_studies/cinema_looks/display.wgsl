// Cinema Dramatic Lighting & Film Print LUT display pass.
// Extends ../../orbital_burn/fitted-display.wgsl with stdlib/post/cinema_looks.wgsl,
// stdlib/post/optics.wgsl (Vision3 red-dominant halation tint + post-LUT TPDF dither),
// plus a lightweight 2-ring linear highlight neighborhood for real 35mm optical halation.
// When Lens[21].y <= 0, output is bit-for-bit identical to stock fitted-display.wgsl.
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
{{CINEMA_LOOKS}}
{{OPTICS}}

fn sampleHalation(p:vec2i)->vec3f {
    // 8-tap dual-ring highlight bloom in decoded linear light (3.5 px inner + 7 px outer),
    // weighted toward bright solar bevels, lamps, and firefly embers (linear luma > 0.42).
    let o1=array<vec2i,4>(vec2i(3,0),vec2i(-3,0),vec2i(0,3),vec2i(0,-3));
    let o2=array<vec2i,4>(vec2i(5,5),vec2i(-5,5),vec2i(5,-5),vec2i(-5,-5));
    var sum=vec3f(0.);
    for(var i=0;i<4;i++){
        let l1=cinema_srgb_to_linear(tap(p+o1[i]));
        let y1=cinema_luma(l1);
        let e1=max(0.,y1-.40)/(y1+.25);
        sum+=l1*e1*.16;

        let l2=cinema_srgb_to_linear(tap(p+o2[i]));
        let y2=cinema_luma(l2);
        let e2=max(0.,y2-.45)/(y2+.28);
        sum+=l2*e2*.09;
    }
    return sum;
}

@fragment fn present(@builtin(position) pos:vec4f)->@location(0) vec4f {
    camera();
    let ip=vec2i(pos.xy);
    var c=tap(ip);
    if flying && channel==0 {
        if instant>5.55 && instant<14.81 {c=jump(pos.xy/dims,c);}
        let fade=min(1.,min((instant+.13)/.72,(18.-instant)/1.23));
        c*=smoothstep(0.,1.,fade);
    }
    if channel==0 && Lens[21].x>0.5 && Lens[21].y>0. {
        var halo=vec3f(0.);
        if Lens[22].z>0. {
            halo=optics_halation_tint(sampleHalation(ip),1.0,.24,.03);
        }
        let seed=u32(instant*96.)+2026u;
        c=cinema_apply_print_look(c,halo,pos.xy,dims,seed,Lens[21],Lens[22]);
        if Lens[21].w>0. && Lens[21].x>=6. {
            c+=vec3f(optics_tpdf_dither(pos.xy,seed));
        }
    }
    c=saturate(c);
    // The delivery target performs the final sRGB encode on both hosts.
    return vec4f(select(c/12.92,pow((c+.055)/1.055,vec3f(2.4)),c>vec3f(.04045)),1.);
}
