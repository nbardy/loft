// White-furnace instrument: one column per closure/swatch/view, a row per
// midpoint polar angle, upper hemisphere followed by lower hemisphere. Integrate
// f*|N.L| in solid angle. No lights, occlusion, exposure or display transform.
{{FILAMENT}}
{{MATERIALX}}
{{PBRT}}
{{SCENE}}
{{PATH}}
{{APEX_BRDF}}
{{LOOKUP}}
{{SCREEN}}

fn furnaceSwatch(i:u32) -> Surface {
    let n=vec3f(0,0,1);
    var base=vec3f(1);
    var rough=0.34;
    var metal=0.0;
    var id=0u;
    switch i {
    case 1u: { rough=0.83; }
    case 2u: { base=vec3f(.20,.08,.04); rough=.78; id=3u; }
    case 3u: { base=vec3f(.103,.25,.065); rough=.47; id=2u; }
    case 4u: { base=vec3f(.82,.55,.227); rough=.30; metal=1; id=6u; }
    case 5u: { rough=.55; metal=1; id=6u; }
    case 6u: { base=vec3f(.082,.095,.091); rough=.22; id=1u; }
    default: {}
    }
    return Surface(vec3f(0),n,base,rough,metal,id,n);
}

fn furnaceResponse(model:u32,s:Surface,v:vec3f,l:vec3f,dfg:vec2f)->vec3f {
    switch model {
    case 0u: { return vec3f(max(dot(s.n,l),0.0)/FIL_PI); }
    case 1u: { return fil_surface(s.n,v,l,s.base,s.rough,s.metal,siteSheen(s),siteLeaf(s),dfg); }
    case 2u: { return mx_surface(s.n,v,l,s.base,s.rough,s.metal,siteSheen(s),siteLeaf(s),siteFilm(s)); }
    case 3u: { return pathBSDF(s,v,l).xyz; }
    default: { return apexDirect(s,v,l,dfg); }
    }
}

@fragment fn integrateFurnace(@builtin(position) p:vec4f)->@location(0) vec4f {
    let x=u32(p.x);
    let y=u32(p.y);
    let count=u32({{POLAR_STEPS}});
    let theta=(f32(y%count)+.5)*(.5*FIL_PI/f32(count));
    let st=sin(theta);
    let z=select(cos(theta),-cos(theta),y>=count);
    let s=furnaceSwatch(x/5u%7u);
    let nv=select(1.0,.25,x>=35u);
    let v=vec3f(sqrt(1.0-nv*nv),0,nv);
    let dfg=lookupDFG(nv,s.rough);
    let nphi=count*2u;
    var sum=vec3f(0);
    for(var i=0u;i<nphi;i++) {
        let phi=(f32(i)+.5)*(2.0*FIL_PI/f32(nphi));
        let l=vec3f(st*cos(phi),st*sin(phi),z);
        sum+=furnaceResponse(x%5u,s,v,l,dfg);
    }
    return vec4f(sum*(FIL_PI*FIL_PI*st/(f32(nphi)*f32(count))),1);
}
