{{NOISE}}
{{PIGMENT}}
@group(3) @binding(0) var Negative:texture_2d<f32>;
@vertex fn screen(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
    return vec4f(array(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[i],0,1);
}
fn guide(p:vec2f,r:f32)->vec2f {
    let h=vec2f(r,0);
    let gx=pigment_read(Negative,p+h.xy)-pigment_read(Negative,p-h.xy);
    let gy=pigment_read(Negative,p+h.yx)-pigment_read(Negative,p-h.yx);
    return vec2f(pigment_light(gx),pigment_light(gy));
}
fn paint(p:vec2f,uv:vec2f,c:vec3f,r:f32,dry:f32)->vec3f {
    let angle=.73*(grain3(vec3f(uv*16.,7.))-.5)-.27;
    let fallback=vec2f(cos(angle),sin(angle));
    let g=guide(p,max(1.,.59*r))+.54*guide(p,max(1.,1.53*r));
    let tangent=vec2f(-g.y,g.x);
    let along=normalize(tangent*sign(dot(tangent,fallback))+.032*fallback);
    let knot=grain3(vec3f(uv*vec2f(54.,127.),3.))-.5;
    let rag=grain3(vec3f(uv*vec2f(175.,190.),4.))-.5;
    let scale=r*(1.+.91*knot+.5*rag);
    let wet=pigment_stroke(Negative,p+along*scale*.67*rag,along,scale);
    let base=mix(c,wet,.83+.08*dry);
    // Integrate a fixed dry-brush texture along the tangent. Projecting
    // absolute coordinates onto a changing direction would tear the hatch.
    var grain=0.;
    for(var j=-3;j<=3;j++){
        grain+=grain3(vec3f(uv*vec2f(382.,427.)+along*f32(j)*1.21,11.))-.5;
    }
    grain*=.37;
    let light=pigment_light(base);
    let key=smoothstep(.045,.41,length(g));
    let dab=grain*.57+knot*.34+rag*.12;
    let coverage=clamp(light+.056*dab,0.,1.);
    let levels=mix(18.,8.,dry);
    let step_mark=floor(coverage*levels+.5)/levels;
    let wash=(step_mark-light)*(.27+.37*dry);
    let tint=(.073+.18*dry)*dab;
    let edge=key*(.018+.037*dry)*(.63+.84*rag);
    return base+wash+vec3f(1.,.81,.58)*tint-vec3f(.53,1.,.81)*edge;
}
@fragment fn print_frame(@builtin(position) p:vec4f)->@location(0) vec4f {
    let centre=textureLoad(Negative,vec2i(p.xy),0);
    // Chart and station bytes must survive the sRGB frame export.
    // A linear 65/255 otherwise decodes as meridian 138 in the proof.
    if {{MODE}}()==42. || {{MODE}}()==64. {
        return vec4f(select(centre.xyz/12.92,pow((centre.xyz+.055)/1.055,vec3f(2.4)),centre.xyz>vec3f(.04045)),1.);
    }
    if {{MODE}}()!=0. {return vec4f(centre.xyz,1.);}
    let style={{PRINT_SETTINGS}}();
    let y=f32(frame.size.y);
    let uv=p.xy/y;
    var c=centre.xyz;
    if style.z>0. {
        c+=style.z*pigment_spill(Negative,p.xy,c,max(3.9,y*.0074));
    }
    let edition=u32(round(style.x));
    if edition>=3u {c=paint(p.xy,uv,c,max(2.,.001*y*style.w),select(0.,1.,edition==4u));}
    if style.y>0. {
        let grain=rnd(u32(p.x)+frame.size.x*u32(p.y))-.5;
        let fibre=grain3(vec3f(uv*623.,17.))-.5;
        let tint=grain3(vec3f(uv*158.,6.))-.5;
        let middle=.73+.33*smoothstep(.07,.33,c.y);
        c+=style.y*middle*(.03*grain+.079*fibre+.026*vec3f(1.,.74,.68)*tint);
    }
    let linear=select(c/12.92,pow(max(vec3f(0),(c+.055)/1.055),vec3f(2.4)),c>vec3f(.04045));
    return vec4f(linear,1.);
}
