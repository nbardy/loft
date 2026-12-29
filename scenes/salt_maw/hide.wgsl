struct SkinMap { chart:vec2f, inv:mat2x2f, pitch:f32, minor:f32, axes:mat2x2f }
// Keep the material meridian closed. The warp breaks the shorter repeat along the
// rolled lip and the 27 m lining. xy are derivatives per metre.
fn mantle_grain(q:vec2f,cells:vec2i,seed:u32)->vec3f {
    let a=tissue_field(q/vec2f(49.152,98.304),cells*vec2i(1,2),seed);
    return vec3f(a.xy*vec2f(cells)/49.152,a.z);
}
// A worn exterior, a working edge and the glistening inside share a
// material chart. Pigment, occlusion and water follow the same cuts.
struct MantleDetail {
    skin:Tissue,
    filter_rgb:vec3f,
    film:f32,
    shelter:f32,
    marks:vec3f,
}
fn dress_mantle(base:Tissue,map:SkinMap,n:vec3f,axis:vec3f,view:vec3f,
                growth:vec2f,film:f32,amount:f32,fray:f32,seed:u32)->MantleDetail {
    let q=map.chart;
    let rim=smoothstep(7.38,9.46,q.y)*(1.-smoothstep(10.62,12.4,q.y));
    let inside=smoothstep(10.12,11.34,q.y);
    let outside=1.-smoothstep(7.1,9.9,q.y);
    let stock=mantle_layers(q);
    let key=continuum_hash(seed^0x76431521u);
    let major=continuum_cylinder(q,49.152,vec2i(9,5),9./49.152,key);
    let buckle=continuum_cylinder(q,49.152,vec2i(53,-13),23./49.152,key+1u);
    let raw=continuum_cylinder(q,49.152,vec2i(51,38),64./49.152,key+2u);
    // Follow the back's spiral into shorter tension lines on the lip.
    // Decouple the two principal directions where the lip rolls over.
    let turn=clamp((q.y-7.2)/4.,0.,1.);
    let sweep=.218*q.y-.27*(4.*turn*turn*turn*(1.-.5*turn)+max(0.,q.y-11.2));
    let shear=.218-.27*turn*turn*(3.-2.*turn);

    let u=q+vec2f(sweep+.72*major.z+.163*buckle.z+.046*raw.z,
                   -.54*major.z+.267*buckle.z-.067*raw.z);
    let du=vec2f(1.,shear)+.72*major.xy+.163*buckle.xy+.046*raw.xy;
    let dv=vec2f(0.,1.)-.54*major.xy+.267*buckle.xy-.067*raw.xy;
    let j=transpose(mat2x2f(du,dv));
    let span=j*map.axes;
    let pull=transpose(j*map.inv);
    let fx=length(vec2f(span[0].x,span[1].x));
    let fy=length(vec2f(span[0].y,span[1].y));

    // Discontinuous axial splits cross short transverse lamellae. Do
    // not march a periodic wave around the lip or along the back.
    let bundle=continuum_cylinder(u,49.152,vec2i(58,25),18./49.152,key+3u);
    let part=continuum_cylinder(u,49.152,vec2i(32,-9),81./49.152,key+4u);
    let fib=continuum_cylinder(u,49.152,vec2i(107,79),63./49.152,key+5u);
    let edge=continuum_cylinder(u,49.152,vec2i(68,-19),168./49.152,key+6u);
    let ga=continuum_band_gain(max(1.49*fx,.37*fy),.46,1.33);
    let gb=continuum_band_gain(max(.59*fx,1.65*fy),.46,1.33);
    let gc=continuum_band_gain(max(3.28*fx,1.28*fy),.5,1.56);
    let gd=continuum_band_gain(max(1.24*fx,3.42*fy),.5,1.56);
    let rake=continuum_furrow(bundle+.28*gc*fib,span,pull,.079,.042,.39);
    let flap=continuum_furrow(part+.31*gd*edge,span,pull,.065,.031,.44);
    let vein=continuum_furrow(fib-.23*bundle,span,pull,.037,.013,.77);
    let crease=continuum_furrow(edge+.26*part,span,pull,.031,.011,.71);
    // Ring compression shortens the distance represented by a chart
    // metre. Reweight wrinkles without changing their material phase.
    let compression=smoothstep(.83,1.67,length(map.inv[1]));
    let scars=smoothstep(-.29,.18,buckle.z+.33*major.z+.24*stock.x);
    let stress=.55+.45*compression;
    // Tension pulls out the long fibres. Compression breaks the ends
    // into short folds. Restrict both to their own neighbourhood.
    // Directional fissures taper out where a longer bundle curves
    // across the pull. Breaks are on a calmer warp than the plates,
    // so even a shallow nick has a distinct leading end.
    let axial=abs(bundle.x)*inverseSqrt(.14+dot(bundle.xy,bundle.xy));
    let across=abs(part.y)*inverseSqrt(.22+dot(part.xy,part.xy));
    var fibre=vec4f(0.);
    if fray>0. {
        let bend=mat2x2f(1.,0.,.11-.13*turn*turn*(3.-2.*turn),1.);
        let warp=bend+.44*transpose(mat2x2f(.72*major.xy+.16*buckle.xy,
                                              -.54*major.xy+.27*buckle.xy));
        let flow=q+vec2f(.11*q.y-.13*(turn*turn*turn*(4.-2.*turn)+max(0.,q.y-11.2)),
                        0.)+.44*vec2f(.72*major.z+.16*buckle.z,-.54*major.z+.27*buckle.z);
        let screen=warp*map.axes;
        let spacing=vec2f(206./49.152,1.12);
        let span_x=spacing.x*length(vec2f(screen[0].x,screen[1].x));
        let span_y=spacing.y*length(vec2f(screen[0].y,screen[1].y));
        let weight=fray*continuum_band_gain(max(span_x,span_y),.46,1.26);
        if weight>0. {
            fibre=continuum_splits(flow,spacing,206u,screen,transpose(warp*map.inv),.022,key+9u);
            let force=weight*(.57+.43*scars+.31*rim+.28*inside);
            fibre*=vec4f(force,force,force,force*force);
        }
    }
    let a=(1.-fray*(.91-.52*axial*axial))*ga*(.17+.88*scars)*(.59+.48*rim+.68*inside);
    let b=(1.-fray*(.81-.59*across*across))*gb*(.12+.92*(1.-scars))*(.94*outside+.43*rim+stress*.34*inside);
    let c=(1.-.52*fray)*gc*(.16+.63*scars+.34*inside);
    let d=(1.-.43*fray)*gd*(.14+.67*stress)*(1.-.74*scars)*(1.-.68*inside);
    let incision=saturate(.84*fibre.z+a*rake.bed+b*flap.bed+.72*(c*vein.bed+d*crease.bed));
    let polish=saturate(a*rake.shoulder+b*flap.shoulder+.33*growth.x+.14*stock.y);
    let cut=fibre.xy+a*rake.slope+b*flap.slope+c*vein.slope+d*crease.slope;
    let lost=fibre.w+a*a*rake.lost+b*b*flap.lost+c*c*vein.lost+d*d*crease.lost;

    // Restricted, directional grain on the intact fibre and the cut.
    let hf=continuum_band_gain(max(8.9*fx,3.9*fy),.45,1.5);
    let hg=continuum_band_gain(max(5.7*fx,12.8*fy),.45,1.5);
    var hair=vec3f(0.);
    var fringe=vec3f(0.);
    if hf>0. {hair=continuum_cylinder(u,49.152,vec2i(347,143),192./49.152,key+7u);}
    if hg>0. {fringe=continuum_cylinder(u,49.152,vec2i(187,134),629./49.152,key+8u);}
    let fine=.016*hf*hair+.009*hg*fringe;
    let intact=.043*ga*bundle+.023*gb*part+.028*gc*fib+.014*gd*edge+fine;
    let t=normalize(axis-n*dot(axis,n));
    let cross_axis=cross(t,n);
    let prior=-vec2f(dot(base.n,t),dot(base.n,cross_axis))/max(.26,dot(n,base.n));
    // The lip receives little water on the sand-facing side. Save
    // polished film for the protected troughs inside the turn.
    let shelter=saturate(.66*incision+.41*stock.z+.17*growth.y);
    let pool=saturate(.52+.64*buckle.z-.45*ga*bundle.z+.73*incision+.37*stock.z-.51*polish);
    // The free margin gets scoured before the cuts dry out.
    let scrub=rim*(1.-shelter)*smoothstep(-.14,.37,
                      .29*stock.x+.39*polish+.73*gc*fib.z-.56*gb*part.z+.31*buckle.z);
    let water=saturate((.19*rim+.91*inside)*(.21+.79*pool)+.51*rim*pool*pool)*(1.-.77*scrub);
    let detail=1.-.26*water;
    let retain=1.-min(1.,amount)*.35;
    let g0=prior*retain+amount*detail*(cut+pull*intact.xy);
    let g=g0*inverseSqrt(1.+.41*dot(g0,g0));
    var normal=normalize(n-g.x*t-g.y*cross_axis);
    // Do not let a bent shading normal turn the viewer into an
    // internal ray at grazing incidence. Keep the tangent component.
    normal=normalize(normal+max(0.,min(.084,dot(n,view))-dot(normal,view))*view);
    let variance=(26./175.)*(.024*(1.-hf*hf)+.017*(1.-hg*hg)+.018*(1.-gc*gc));
    let dry_rough=.67-.212*polish+.067*stock.z-.11*growth.x;
    let wet_rough=.53-.298*water+.058*incision-.092*polish;
    // Carry the same fraction of the substrate slope variance as of
    // the resolved slopes. Replacing roughness wholesale loses the
    // filtered glands precisely when they slip under the footprint.
    let local=max(.18,mix(mix(wet_rough,dry_rough,outside),.68,scrub));
    let rough=sqrt(sqrt(mix(pow(local,4.),pow(base.rough,4.),retain*retain)));
    let spread=continuum_fold_residual_variance(max(.18,rough),amount*amount*detail*detail*(lost+variance));
    // A light, frayed mineral margin sits on the polished dark horn.
    // Silt adhering to a split must still be illuminated by the scene.
    let scrap=saturate(.63*polish+.29*stock.y+.28*growth.x);
    let residue=smoothstep(.35,.84,shelter+.34*major.z+.19*buckle.z);
    let grain=gc*fib.z+.57*gd*edge.z+.44*hf*hair.z+.27*hg*fringe.z;
    let corneous=base.base*vec3f(.97,1.02,1.09)*(.94+.34*stock.x+.54*scrap);
    // Exposed ledges see abrasion and lighter, dry horn. Shelter
    // retains the fine mineral fraction. Both follow the real ribs.
    let raised=saturate(1.67*growth.x);
    let lip_colour=.15+.54*raised-.28*growth.y;
    let dry=mix(corneous,vec3f(.53,.287,.137),(.38-.17*fray)*residue+.09*scrap)
            *max(.68,1.+fray*(lip_colour-.29));
    let wet=base.base*vec3f(1.03,.87,.83)*(1.+.24*(stock.w-.5)+.23*polish);
    let grain_contrast=mix(.47,.24,outside*smoothstep(.06,.24,map.pitch))*(1.-.19*fray);
    let flaked=mix(wet,vec3f(.59,.247,.113),.39*scrub);
    let tissue=mix(flaked,dry,outside)*(1.+grain_contrast*grain-.14*buckle.z);
    let dye=mix(vec3f(.265,.396,.379),vec3f(.51,.73,.68),outside);
    let colour=saturate(mix(base.base,tissue*exp(-incision*dye),min(1.,amount)));
    let skin=Tissue(colour,normal,min(.89,spread),mix(base.moisture,water,min(1.,amount)));
    // Incoming transmission has already been spread over the wall.
    // Restore local optical depth only on the final trip to the surface.
    // The normal path is in the sheet solution. Add only the excess
    // distance at this view angle inside tissue, using Snell's law.
    let cos_o=saturate(dot(normal,view));
    let excess=inverseSqrt(1.-(1.-cos_o*cos_o)/(1.36*1.36))-1.;
    let absorb=.31*incision+.11*stock.z-.11*polish-.31*grain+.18*(stock.w-.38)
              +fray*(.16*fibre.z+.117*grain-.1*(stock.w-.38));
    let path=vec3f(.91,1.39,1.62)*absorb+vec3f(.67,1.34,1.68)*excess;
    let tint=exp(-(1.-outside)*path*amount);
    return MantleDetail(skin,tint,mix(film,water,min(1.,amount)),shelter,vec3f(incision,polish,water));
}
