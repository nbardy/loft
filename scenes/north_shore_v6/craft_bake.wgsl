{{VALUE3}}
{{GRAD}}
{{SPECTRA}}
{{FILTER}}
{{ATOMS}}
{{DFG}}
{{PBR}}
{{MICRO}}
{{GRANITE}}
{{WOOD}}
{{MOSS}}
{{CC0}}

@group(1) @binding(0) var<storage,read> CraftReady:array<u32>;
@vertex fn screen(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
    if CraftReady[0]!=0u {return vec4f(3,3,0,1);}
    return vec4f(array<vec2f,3>(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[i],0,1);
}
struct Specimen {
    @location(0) color_height:vec4f,
    @location(1) slope_width:vec4f
}
fn surface_sample(s:MicroSurface)->Specimen {
    let s2=s.roughness*s.roughness;
    return Specimen(vec4f(s.base_color,1000.*s.height_m),
        vec4f(s.normal.xy/max(s.normal.z,.001),s2*s2,0));
}

fn humus(mm:vec2f)->vec4f {
    let fold=2.*noised2(mm/15.+3.4).x-1.;
    let seam=mm.x+.54*mm.y+3.1*fold;
    let pulp=noised2(vec2f(seam/3.1,mm.y/8.)).x;
    let fines=noised2(mm/1.8+9.1).x;
    let ribbon=smoothstep(.47,.77,pulp+.18*(fines-.5));
    let grit=noised2(mm/3.2+vec2f(12,17)).x;
    let flake=smoothstep(.66,.85,grit+.13*(fines-.5));
    let loam=mix(vec3f(.026,.015,.009),vec3f(.128,.082,.050),.42*ribbon+.58*grit);
    let peat=mix(loam,vec3f(.244,.210,.151),.74*flake)*(.71+.51*fines);
    return vec4f(peat,1.65*fold+.86*ribbon+.61*fines+1.45*flake);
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
// One full scan period spans one 256 mm atlas chart, so the 16 mm overscan apron
// repeats the chart's own start and the edge join is an identity.
fn cc0_specimen(pack:u32,chart:vec2f,size:vec2i,relief_mm:f32)->Specimen {
    let s=cc0_sample(pack,chart,size);
    var col=s.albedo*mix(1.,s.ao,.55);
    if pack==0u {
        // The scan is a warm pitted sandstone. Keep its value structure (pits,
        // fractures, lichen) but regrade hue and mean to the shore granite at ~.215.
        let y=dot(col,vec3f(.2126,.7152,.0722));
        col=mix(vec3f(y),col,.24)*vec3f(.94,.985,1.03)*(.215/.34);
    } else {
        // Bark Brown 02 is close to weathered cedar; warm it slightly toward cinnamon.
        col*=vec3f(1.07,.97,.90);
    }
    return Specimen(vec4f(col,relief_mm*(s.height-.5)),vec4f(s.slope,s.roughness4,0));
}
fn organic_sample(layer:vec4f,r:f32)->Specimen {
    let slope=-2.*vec2f(dpdx(layer.w),dpdy(layer.w)); // 0.5 mm per texel
    return Specimen(layer,vec4f(slope,r*r*r*r,0));
}
@fragment fn deposit(@builtin(position) px:vec4f)->Specimen {
    let row=u32(px.y)/544u;
    let p=vec3f(vec2f(px.x,px.y-544.*f32(row))*.0005,0);
    let n=vec3f(0,0,1);
    let cedar=surface_sample(wood_finish(0u,p,n,.0005));
    // The rock row spans 1.8 m. Store height in atlas-chart units so the
    // unchanged horizon, wrap derivative and parallax all use the same metric.
    let scale=1.8/.256;
    var stone=weathered_coastal_granite(p*scale-vec3f(.83,.92,0),n,.0005*scale);
    let aji=chiselled_aji_granite(p*scale-vec3f(.83,.92,0),n,.0005*scale);
    stone.base_color=mix(stone.base_color,aji.base_color,.23);
    stone.normal=normalize(mix(stone.normal,aji.normal,.23));
    stone.height_m=mix(stone.height_m,aji.height_m,.23)/scale;
    let rock=surface_sample(stone);
    let cushion=surface_sample(moss_canopy(p,n,.0005,0.));
    let peat=humus(p.xy*1000.);
    let shoots=organic_sample(moss_bed(p.xy*1000.,peat),.78);
    let moss=Specimen(mix(shoots.color_height,cushion.color_height,.22),
                      mix(shoots.slope_width,cushion.slope_width,.22));
    let soil=organic_sample(peat,.86);
    let chart=p.xy/.256;
    let rock_scan=cc0_size(0u);let bark_scan=cc0_size(1u);
    switch row {
        case 0u:{
            if bark_scan.x>0 {return cc0_specimen(1u,chart,bark_scan,7.);}
            return cedar;
        }
        case 1u:{
            // The rock chart spans 1.8 m; ~30 mm of real pitting in chart units.
            if rock_scan.x>0 {return cc0_specimen(0u,chart,rock_scan,30./scale);}
            return rock;
        }
        case 2u:{return moss;} default:{return soil;}
    }
}
