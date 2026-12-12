@group(1) @binding(0) var SunDepth:texture_depth_2d;
struct View {
    @builtin(position) clip:vec4f,
    @location(0) p:vec3f,
    @location(1) n:vec3f,
    @location(2) color:vec3f,
    @location(3) uv:vec2f,
    @location(4) @interpolate(flat) surface:u32,
}
fn eye()->vec3f {return vec3f(.52*(clamp({{SETTINGS}}().w,0.,10.)-5.),1.56,-4.35);}
@vertex fn camera_vertex(@builtin(vertex_index) id:u32)->View {
    let m=model(id);
    let p=m.p-eye();
    let fwd=normalize(vec3f(0,.186,1));
    let z=dot(p,fwd);
    let clip=vec4f(p.x*f32(frame.size.y)/f32(frame.size.x),dot(p,vec3f(0,fwd.z,-fwd.y)),0,0)/.535+
        vec4f(0,0,z-.08,z);
    return View(clip,m.p,m.n,m.color,m.uv,m.surface);
}
fn shadow(p:vec3f)->f32 {
    let s=key_clip(p);
    let xy=s.xy*vec2f(.5,-.5)+.5;
    let a=vec2i(2048.*xy);
    var vis=0.;
    for(var i=-1;i<=1;i++){for(var j=-1;j<=1;j++){
        vis+=step(s.z-.0018,textureLoad(SunDepth,a+vec2i(i,j),0));
    }}
    return mix(vis/9.,.73,smoothstep(.87,.99,max(abs(s.x),abs(s.y))));
}
// Eight-leaf iris roundel. Tempered ruby tips, opal border and cobalt field.
fn roundel(p:vec2f)->vec3f {
    let r=length(p);
    let a=atan2(p.y,p.x);
    let q=vec2f(cos(8.*a),sin(8.*a));
    let petal=length(vec2f(1.5*(r-.51),.42*q.y));
    let outline=min(min(abs(r-.91),abs(r-.16)),abs(petal-.39));
    var c=select(vec3f(.03,.27,.8),vec3f(1.9,.15,.035),q.x>0. && petal<.39);
    if r>.91 || r<.16 || (q.x<0. && petal<.39){c=vec3f(2.25,1.29,.15);}
    return mix(IRON*.3,c,smoothstep(.014,.038,min(outline,abs(r-1.))));
}
fn glazing(m:View,ray:vec3f,n:vec3f)->vec3f {
    let wall=m.surface==WALL;
    let grid=select(m.uv*vec2f(2,5),m.uv*vec2f(6,6),wall);
    let line=abs(fract(grid)-.5);
    let inset=max(line.x,line.y);
    let h=fract(sin(dot(floor(grid)+floor(m.p.z/PITCH)*3.,vec2f(17.1,2.5)))*943.);
    let reflected=reflect(ray,n);
    let sky=mix(vec3f(2.7,2.42,1.86),vec3f(.48,1.15,1.76),abs(ray.y));
    let fresnel=pow(1.-abs(dot(ray,n)),4.);
    let ribs=abs(fract((m.p.z+reflected.z*5.)/PITCH)-.5);
    var pane=sky*(.75+.31*h)+vec3f(4.7,2.6,.79)*pow(max(dot(ray,normalize(SUN)),0.),14.)*{{SETTINGS}}().z;
    if wall {
        if m.p.y<.91 {return IRON*.57;}
        let p=(m.uv-vec2f(.5,.51))*4.3;
        if length(p)<1. {return roundel(p)*.65;}
        // The shaded lower wall looks out into the garden below the tree line.
        let screen=smoothstep(2.1,4.8,m.p.y+.44*sin(m.p.z*1.82)+.28*cos(m.p.z*3.4));
        pane*=mix(vec3f(.029,.066,.042),vec3f(.42,.61,.52),screen);
    }
    pane=mix(pane,vec3f(.15,.33,.38)*(.4+.6*smoothstep(.01,.055,ribs)),fresnel*.82);
    return mix(pane,IRON*.64,smoothstep(.467,.49,inset));
}
@fragment fn shade(m:View)->@location(0) vec4f {
    let s={{SETTINGS}}();
    let ray=normalize(m.p-eye());
    let d=distance(m.p,eye());
    let n=normalize(m.n)*select(-1.,1.,dot(ray,m.n)<0.);
    let l=normalize(SUN);
    let v=shadow(m.p);
    let key=vec3f(3.45,2.14,.88)*s.z*v;
    let h=normalize(l-ray);
    var c=m.color;
    var spec=.065;
    if m.surface==FLOOR {
        let strip=abs(m.p.x);
        let tile=vec2f(m.p.x+m.p.z,m.p.x-m.p.z)*.83;
        let a=abs(fract(tile)-.5);
        let alt=(floor(tile.x)+floor(tile.y))%2.;
        c=select(vec3f(.39,.31,.2),vec3f(.244,.193,.154),abs(alt)>.5);
        if strip>2.42 {c=vec3f(.074,.12,.115);}
        if abs(strip-2.57)<.039 || abs(strip-2.92)<.017 {c=BRASS;}
        c*=1.-.37*smoothstep(.478,.5,max(a.x,a.y));
        c*=.26+.74*smoothstep(2.,2.85,distance(m.p,POOL));
        // Use the same stagger and spacing as the two rows of palm pots.
        let row=clamp(round((m.p.z-2.23-sign(m.p.x)*.31)/PITCH),0.,5.);
        let pot=vec2f(s.x*.5-1.32,2.23+row*PITCH+sign(m.p.x)*.31);
        c*=.16+.84*smoothstep(.28,.94,distance(vec2f(strip,m.p.z),pot));
        spec=.21;
    }
    if m.surface==LEAF {
        let comb=fract(m.uv.x*29.-abs(m.uv.y)*.84);
        if abs(m.uv.y)>.09 && comb>.79 {discard;}
        c*=.73+.36*comb;
        c+=c*max(dot(ray,l),0.)*1.3;
    }
    let ambient=vec3f(.22,.285,.34)*(.72+.48*n.y);
    var rgb=c*(ambient+key*max(dot(n,l),0.));
    let gold=c.x>.8;
    let sheen=pow(max(dot(n,h),0.),select(48.,92.,gold));
    rgb+=key*sheen*select(spec,1.4,gold);
    let refl=reflect(ray,n);
    rgb+=select(vec3f(.009,.017,.024),BRASS*.53,gold)*smoothstep(.09,.58,refl.y);
    if m.surface==GLASS || m.surface==WALL {rgb=glazing(m,ray,n);}
    if m.surface==WATER {
        let sparkle=sin(52.*m.p.y+24.*length(m.p-POOL)+s.w*6.);
        rgb=vec3f(.115,.46,.55)+vec3f(.94,1.1,1.2)*pow(.5+.5*sparkle,5.)*(.3+v);
    }
    // Keep the front two bays clear. A uniform medium over the first 10 m
    // lifted even the darkest pool shadows to a quarter of the sky radiance.
    let path=max(d-10.,0.);
    let haze=1.-exp(-s.z*.017*path*smoothstep(0.,16.,path));
    rgb=mix(rgb,vec3f(1.14,1.01,.76),haze);
    return vec4f(rgb,1);
}
