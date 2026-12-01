{{DOMAIN}}
{{OPTICS}}
@group(1) @binding(0) var GrassPigment:texture_2d<f32>;
@group(1) @binding(1) var GrassSurface:texture_2d<f32>;
@group(1) @binding(2) var MeadowLight:texture_2d<f32>;
@group(1) @binding(3) var MeadowShadow:texture_depth_2d;
const GROUND=6144u; // 32 x 32 quads, then 1650 tuft instances
const UP=vec3f(0,1,0);
fn terrain(q:vec2f)->f32 {
    return -.078*q.x-.066*q.y+.21*sin(q.x*1.1+q.y*.47)+.095*cos(q.y*1.2-q.x*.62);
}
fn lens()->vec3f {return select(vec3f(.36,.70,1.97),vec3f(.039,.334,.281),{{MACRO_VIEW}}());}
fn forward()->vec3f {return normalize(select(vec3f(-.06,-.078,-1),vec3f(-.065,-.071,-.073),{{MACRO_VIEW}}()));}
fn view_basis()->mat3x3f {
    let f=forward();let r=normalize(cross(f,UP));return mat3x3f(r,cross(r,f),f);
}
fn aperture()->vec2f {return select(.35,.255,{{MACRO_VIEW}}())*vec2f(f32(frame.size.x)/f32(frame.size.y),1);}
fn sun()->vec3f {return normalize(vec3f(.265,.145,-1));}
struct V { @builtin(position) clip:vec4f,@location(0) p:vec3f,@location(1) across:vec3f,
    @location(2) along:vec3f,@location(3) shell:vec3f,@location(4) uv:vec2f,
    @location(5) @interpolate(flat) form:u32,@location(6) @interpolate(flat) strip:u32 }
fn sunlight_clip(p:vec3f)->vec4f {
    let l=sun();let right=normalize(cross(UP,l));let axis=cross(l,right);
    let d=p-vec3f(0,.45,-2.);
    return vec4f(dot(right,d)/6.1,dot(axis,d)/1.85,.5-dot(l,d)/16.,1);
}
fn plant_vertex(id:u32,shadow:bool)->V {
    var s:MeadowVertex;
    if id<GROUND {
        let cell=id/6u;
        let uv=array<vec2f,6>(vec2f(0),vec2f(1,0),vec2f(0,1),vec2f(0,1),vec2f(1,0),vec2f(1))[id%6u];
        let q=(vec2f(f32(cell%32u),f32(cell/32u))+uv)/32.*vec2f(10,9)-vec2f(5,6.7);
        s=MeadowVertex(vec3f(q.x,terrain(q)-.008,q.y),vec3f(1,0,0),vec3f(0,0,1),UP,uv,5u,0u);
    } else {
        let i=id-GROUND;let seed=i/960u;
        var q=vec2f(grass_rand(seed*3u),grass_rand(seed*3u+1u))*vec2f(9.9,8.9)-vec2f(4.95,6.65);
        if seed==0u {q=vec2f(0);}
        let size=(.73+.56*grass_rand(seed*3u+2u))*(.85+.20*sin(q.y*1.4+q.x*2.1));
        s={{TUFT}}(vec3f(q.x,terrain(q),q.y),seed,size,frame.eye.w,i%960u);
    }
    let local=transpose(view_basis())*(s.p-lens());
    let clip=vec4f(local.xy/aperture(),1.001*local.z-.012,local.z);
    return V(select(clip,sunlight_clip(s.p),shadow),s.p,s.across,s.along,s.shell,s.uv,s.form,s.strip);
}
@vertex fn plants(@builtin(vertex_index) id:u32)->V {return plant_vertex(id,false);}
@vertex fn casters(@builtin(vertex_index) id:u32)->@builtin(position) vec4f {return plant_vertex(id,true).clip;}
@fragment fn depth_only() {}
fn sun_visibility(p:vec3f)->f32 {
    let q=sunlight_clip(p);let uv=q.xy*vec2f(.5,-.5)+.5;
    if any(uv<vec2f(0)) || any(uv>vec2f(1)) {return 1.;}
    let texel=vec2i(uv*2048.);
    var sum=0.;
    for(var i=-1;i<=1;i++){for(var j=-1;j<=1;j++){
        sum+=f32(q.z-.00033<=textureLoad(MeadowShadow,clamp(texel+vec2i(i,j),vec2i(0),vec2i(2047)),0));
    }}
    return sum/9.;
}
fn read_strip(tex:texture_2d<f32>,lo:vec2i,hi:vec2i,f:vec2f)->vec4f {
    return mix(mix(textureLoad(tex,lo,0),textureLoad(tex,vec2i(hi.x,lo.y),0),f.x),
        mix(textureLoad(tex,vec2i(lo.x,hi.y),0),textureLoad(tex,hi,0),f.x),f.y);
}
@fragment fn light(v:V)->@location(0) vec4f {
    let eye=normalize(lens()-v.p);let key=sun();
    let uv=clamp(v.uv*vec2f(128,1024)-.5,vec2f(0),vec2f(127,1023));
    let texel=vec2i(uv)+vec2i(i32(v.strip)*128,0);
    let hi=min(texel+1,vec2i(i32(v.strip)*128+127,1023));
    let ink=read_strip(GrassPigment,texel,hi,fract(uv));
    let surf=read_strip(GrassSurface,texel,hi,fract(uv));
    let surface=MeadowVertex(v.p,v.across,v.along,v.shell,v.uv,v.form,v.strip);
    let color={{SHADE}}(surface,ink,surf,eye,key,vec3f(2.9,1.91,.94),vec3f(.43,.56,.57),sun_visibility(v.p));
    let z=dot(forward(),v.p-lens());
    let air=1.-exp(-max(z-.8,0.)*.084);
    return vec4f(mix(color,vec3f(.53,.44,.25),air),z);
}
@vertex fn screen(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
    return vec4f(vec2f(f32((i<<1u)&2u),f32(i&2u))*2.-1.,0,1);
}
fn sky(ray:vec3f)->vec3f {
    let dist=length(ray-sun());
    var col=mix(vec3f(1.04,.66,.33),vec3f(.34,.56,.68),smoothstep(-.02,.35,ray.y));
    col+=vec3f(.98,.60,.20)*exp(-dist*5.)+vec3f(4.,3.4,1.95)*(1.-smoothstep(.026,.034,dist));
    let a=atan2(ray.x,-ray.z);
    for(var i=0;i<3;i++){
        let k=f32(i);
        let ridge=.065-.039*k+.027*sin(a*5.3+2.8*k)+.009*sin(a*17.+k)+.004*sin(a*39.+2.*k);
        col=mix(col,mix(vec3f(.79,.59,.39),vec3f(.28,.32,.236),k*.48),1.-smoothstep(ridge-.003,ridge+.004,ray.y));
    }
    return col;
}
fn sensor(q:vec2i)->vec4f {
    let dim=vec2i(textureDimensions(MeadowLight));let px=clamp(q,vec2i(0),dim-1);
    let c=textureLoad(MeadowLight,px,0);if c.w>.011 {return c;}
    let ndc=((vec2f(px)+.5)/vec2f(dim)*2.-1.)*vec2f(1,-1);
    return vec4f(sky(normalize(view_basis()*vec3f(ndc*aperture(),1))),12.);
}
@fragment fn photograph(@builtin(position) px:vec4f)->@location(0) vec4f {
    let q=vec2i(px.xy);let base=sensor(q);
    let focus=select(1.85,.12,{{MACRO_VIEW}}());
    let radius=clamp(abs(1.-focus/base.w)*select(.0035,.009,{{MACRO_VIEW}}())*f32(frame.size.y),0.,12.);
    var sum=base.rgb;var weight=1.;
    for(var i=0;i<60;i++){
        let a=f32(i)*2.399963;let r=radius*sqrt((f32(i)+.5)/60.);
        let c=sensor(q+vec2i(round(r*vec2f(cos(a),sin(a)))));
        let w=smoothstep(.68,.97,c.w/base.w);
        sum+=c.rgb*w;weight+=w;
    }
    let hdr=sum/weight;
    return vec4f(hdr/(.68+.64*hdr),1);
}
