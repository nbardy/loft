// Metric, orthographic curved strips. UV is arc length on the unrolled
// blank. Plate coordinates, light and camera stay put for every recipe.
@group(1) @binding(0) var<storage,read> Wear:array<u32>;
fn wear_load(i:u32)->u32 {return Wear[i];}
{{NOISE}}
{{GRAD}}
{{GRAIN}}
{{WEAR}}
{{SCORE}}
{{FORMED}}
struct Finish { surface:WearSurface, anisotropy:f32 }
{{LIBRARY}}

fn sample_strip(a:WearSurface,ratio:f32,view:vec3f,l:vec3f,axis:vec3f,
                extent:vec2f,power:vec3f)->vec3f {
    if l.z<=0. || view.z<=0. {return vec3f(0.);}
    let dv={{STRIP}}(view,l,axis,a.rough,ratio,extent);
    let f0=mix(vec3f(.04),a.base,a.metal);
    let f=mix(f0,vec3f(1.),pow(saturate(1.-dot(l,normalize(view+l))),5.));
    let diffuse=(1.-f)*(1.-a.metal)*a.base*.318309886;
    return power*l.z*(diffuse+dv*f);
}
@vertex fn screen(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
    return vec4f(array(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[i],0,1);
}
@fragment fn plate(@builtin(position) pos:vec4f)->@location(0) vec4f {
    let size=vec2f(frame.size.xy);
    let settings={{SETTINGS}}();
    let pixel=settings.y*.001/size.x;
    let xy=(pos.xy-.5*size)*vec2f(pixel,-pixel);
    let index=clamp(select(round(settings.x),floor(xy.x/.076+2.),settings.x<0.),0.,3.);
    let p=xy-vec2f(select(0.,(index-1.5)*.076,settings.x<0.),0.);
    let radial=clamp(p.x/.040,-.99,.99);
    let z=sqrt(1.-radial*radial);
    let uv=vec2f(.040*asin(radial),p.y);
    // A 68 mm projected width, 140 mm height and 6 mm corner radius.
    let q=abs(uv)-vec2f(.03464,.064);
    let d=.006-length(max(q,vec2f(0.)))-min(0.,max(q.x,q.y));
    let fp=pixel/z;
    let edge=select(select(vec2f(0,1),vec2f(1,0),q.x>=q.y),max(q,vec2f(0.)),max(q.x,q.y)>0.);
    let backdrop=vec3f(.003,.004,.006)*(1.+1.7*saturate(.5+p.y*6.))*(1.-.77*exp(min(d,0.)*310.));
    if d<-.5*fp {return vec4f(backdrop,1.);}
    let form=formed_surface(vec3f(0,0,1),d,vec3f(sign(uv)*edge,0.),25.,fp,.0024,vec3f(0,1,0));
    let recipe=sample_finish(u32(index),uv,form,fp,settings.w);
    var a=recipe.surface;
    a.rough=min(1.,sqrt(sqrt(pow(a.rough,4.)+form.variance)));
    a.occlusion*=1.-.72*form.shelter;
    // Transport the final normal and grain frame together around the
    // cylinder. A glint cannot rotate the manufacturing coordinates.
    let wrap=mat3x3f(vec3f(z,0,-radial),vec3f(0,1,0),vec3f(radial,0,z));
    let n=wrap*a.normal;
    switch i32({{CHANNEL}}()) {
        case 1: {return vec4f(a.base,1.);}
        case 2: {return vec4f(.5+.5*n,1.);}
        case 3: {return vec4f(vec3f(a.rough),1.);}
        case 4: {return vec4f(vec3f(a.metal),1.);}
        case 5: {return vec4f(vec3f(a.occlusion),1.);}
        default: {}
    }
    let t=normalize(wrap*form.tangent-n*dot(n,wrap*form.tangent));
    let basis=mat3x3f(t,cross(n,t),n);
    let v=vec3f(0,0,1)*basis;
    let ratio=recipe.anisotropy*form.directionality;
    let y=uv.y*6.;
    let key=normalize(vec3f(-.91+settings.z,.27-y,.76));
    let rim=normalize(vec3f(1.,-.25-y,.08));
    let front=sample_strip(a,ratio,v,key*basis,vec3f(0,1,0)*basis,
        vec2f(.59,.078),vec3f(2.6,3.05,3.48));
    let back=sample_strip(a,ratio,v,rim*basis,vec3f(0,1,0)*basis,
        vec2f(.48,.044),vec3f(2.8,1.42,.53));
    let sky=vec3f(.155,.185,.208)*(.7+.48*n.y+.25*y);
    let fill=sky*(a.base+.04)*(1.-.35*a.metal);
    let radiance=fill*a.occlusion+(front+back)*sqrt(a.occlusion);
    return vec4f(mix(backdrop,{{DISPLAY}}(radiance),smoothstep(-.5*fp,.5*fp,d)),1.);
}
