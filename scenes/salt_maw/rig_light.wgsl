fn shade_skiff(f:Fragment,p:vec3f,n:vec3f,view:vec3f,foot:f32)->vec4f {
    let slot=u32(round(f.pos.w));
    let l=key();
    if channel_id()==80. {
        var colour=vec3f(.81,.57,.286);
        switch slot{
            case 5u:{colour=vec3f(.72,.157,.058);}
            case 6u:{colour=vec3f(1.,.832,.667);}
            case 7u:{colour=vec3f(.34,.722,.784);}
            case 12u,13u,14u:{colour=vec3f(.248,.772,.664);}
            default:{}
        }
        return vec4f(colour*(.55+.45*abs(dot(n,l))),1.);
    }
    if channel_id()==18. {
        return vec4f(vec3f(.72,.643,.553)*(.19+.74*max(0.,dot(n,l))*visibility(p,n)),1.);
    }
    let sun_colour=vec3f(2.97,2.23,1.51);
    let paint=skiff_pigment(f.pos.w,f.uv);
    let lit=surface_field(f).field;
    let sky=lit.sky.rgb+.092*(lit.ground.rgb+lit.body.rgb);
    let visual=abs(dot(view,n));
    let edge=pow(1.-saturate(visual),3.);
    let visibility_here=visibility(p,l)*high_beam(p)*mix(1.,light_at(p).z,cloud_settings().x);
    let cosine=dot(n,l);
    let transmitted=saturate(-cosine);
    var rgb=vec3f(0.);
    switch slot {
        case 5u,6u,7u:{
            let span=f.uv.xy;
            let grain=grain3(vec3f(span*vec2f(36.,7.),11.9))-.5;
            let warp=sin(89.*span.x+16.*grain)*sin(67.*span.y+35.*span.x);
            let weave=(.146*grain+.047*warp)*(1.-smoothstep(.012,.056,foot));
            let seam=1.-smoothstep(.004,.029,abs(fract(4.*span.y+.5)-.5));
            let patina=1.-.34*seam+.132*sin(10.81*span.x+1.17*grain)+weave;
            let through=mix(.136,.637,saturate(1.19*paint.g));
            let tint=vec3f(.98,.638,.32)*(.14+1.31*paint)*through;
            let cloth=max(cosine,0.)*paint+transmitted*tint;
            rgb=(paint*max(sky,vec3f(.043,.022,.017))+sun_colour*visibility_here*cloth)*patina;
            rgb+=.061*edge*paint;
        }
        default:{
            let vis=mix(visibility_here,lit.ground.w/max(.02,lit.body.w),.57);
            let ambient=sky+vec3f(.03,.014,.008);
            let direct=sun_colour*max(cosine,0.)*vis;
            let metal=slot==10u || slot==14u;
            let gloss=select(.028,.413,metal);
            let light=reflect(-view,n);
            let spec=pow(saturate(dot(l,light)),select(29.,78.,metal));
            let highlight=direct*spec+vec3f(.64,.411,.223)*edge*max(0.,light.y);
            let grain=grain3(p*37.)-.5;
            rgb=paint*(ambient+direct)*(.993+.139*grain)+gloss*highlight;
        }
    }
    return vec4f(max(rgb,vec3f(0)),1.);
}
