{{VALUE3}}
{{GRAD}}
{{SPECTRA}}
{{CRAFT}}

@group(1) @binding(0) var<storage,read> CraftReady:array<u32>;
@vertex fn screen(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
    if CraftReady[0]!=0u {return vec4f(3,3,0,1);}
    return vec4f(array<vec2f,3>(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[i],0,1);
}
struct Specimen {
    @location(0) color_height:vec4f,
    @location(1) slope_width:vec4f
}
fn surface_sample(s:CraftSurface)->Specimen {
    let s2=s.roughness*s.roughness;
    return Specimen(vec4f(s.base_color,1000.*s.height_m),
        vec4f(s.normal.xy/max(s.normal.z,.001),s2*s2,0));
}

// Two exposed layers share decomposed litter. The pleurocarp shoot rises
// from its base along a curved costa, with paired leaflets closing over peat.
fn humus(mm:vec2f)->vec4f {
    let fold=2.*noised2(mm/15.+3.4).x-1.;
    let seam=mm.x+.54*mm.y+3.1*fold;
    let pulp=noised2(vec2f(seam/3.1,mm.y/8.)).x;
    let fines=noised2(mm/1.8+9.1).x;
    let ribbon=smoothstep(.47,.77,pulp+.18*(fines-.5));
    return vec4f(mix(vec3f(.021,.012,.006),vec3f(.121,.068,.032),ribbon)*(.67+.66*fines),
        1.7*fold+1.45*ribbon+.40*fines);
}
fn moss_bed(mm:vec2f,peat:vec4f)->vec4f {
    let chart=mm+2.4*vec2f(noised2(mm/14.2+9.).x,noised2(mm/17.9-3.).x);
    let cell=vec2i(floor(chart/9.));let f=fract(chart/9.);
    var height=0.;var green=vec3f(0);
    for(var j=-1;j<=1;j++){for(var i=-1;i<=1;i++){
        let k=cell+vec2i(i,j);
        let d=9.*(f-vec2f(vec2i(i,j))-.1-.8*vec2f(lattice(vec3i(k,5)),lattice(vec3i(k,11))));
        let az=6.2831853*lattice(vec3i(k,19));let axis=vec2f(cos(az),sin(az));
        let u=dot(d,axis);let v=dot(d,vec2f(-axis.y,axis.x))+.045*u*u;
        let scale=.80+.47*lattice(vec3i(k,23));
        let reach=6.6*scale;
        let t=u/reach;let wing=3.8*scale*(1.-.55*t*t);
        let mat=1.-smoothstep(.65,1.,t*t+v*v/max(.2,wing*wing));
        let rib=u-.62*abs(v)+.18*v*v;
        let leaf=1.-smoothstep(.10,.50,abs(fract(rib/(2.10*scale)+.5)-.5));
        let lift=scale*mat*(3.4+2.0*leaf+.9*(1.-min(1.,abs(v)/3.)))*(1.+.21*t);
        if lift>height {
            height=lift;
            let hue=lattice(vec3i(k,29));
            let lamina=mix(vec3f(.119,.237,.019),vec3f(.293,.354,.057),hue);
            let edge=smoothstep(.35,.91,leaf)*smoothstep(-.4,.7,t+.21*abs(v));
            green=mix(lamina,vec3f(.364,.435,.110),.61*edge)*(.74+.39*leaf+.17*t);
        }
    }}
    // Interlocking shoots share the same depression in pigment and relief.
    let mound=noised2(chart/21.+vec2f(7,3)).x;
    let weakness=noised2(chart/28.+11.).x+.25*(noised2(chart/8.9-1.3).x-.5);
    let slot=(1.-smoothstep(.020,.101,abs(weakness-.54)))*smoothstep(.16,.57,mound+.11);
    let island=smoothstep(.11,.80,mound)*(1.-.91*slot);
    let cover=smoothstep(.04,1.55,height)*(1.-.94*slot);
    let litter=mix(peat.rgb,vec3f(.084,.148,.019),.83*island);
    let pigment=mix(litter,green*(.83+.39*island),cover);
    return vec4f(pigment,peat.w*.38+(3.3+3.4*island+height)*(1.-.90*slot));
}
fn organic_sample(layer:vec4f,r:f32)->Specimen {
    let slope=-2.*vec2f(dpdx(layer.w),dpdy(layer.w)); // 0.5 mm per texel
    return Specimen(layer,vec4f(slope,r*r*r*r,0));
}
@fragment fn deposit(@builtin(position) px:vec4f)->Specimen {
    let row=u32(px.y)/544u;
    let uv=vec2f(px.x,px.y-544.*f32(row))*.0005;
    let p=vec3f(uv,0);
    // Fragment derivatives in both library evaluators need uniform control
    // flow. All four rows share this metric chart, including its 16 mm apron.
    let cedar=surface_sample({{CEDAR}}(uv,p,.59,.0005));
    let rock=surface_sample({{GRANITE}}(p,vec3f(0,0,1),.44,.0005));
    let peat=humus(uv*1000.);
    let moss=organic_sample(moss_bed(uv*1000.,peat),.79);
    let soil=organic_sample(peat,.86);
    switch row {
        case 0u:{return cedar;} case 1u:{return rock;}
        case 2u:{return moss;} default:{return soil;}
    }
}
