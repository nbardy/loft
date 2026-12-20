// On the 49.152 m closed tissue chart. H is relative to one pitch.
// For H(1-q²)² on an ellipse, the second moment integrated over the
// entire cell has trace (2π/3) H² (a/b + b/a). Random axes make the
// covariance isotropic before the pullback to the moving triangle.
struct Silt { finish:Tissue, light:vec3f, detail:vec3f }
fn silt_grain(u:vec2f,foot:f32,inv:mat2x2f,period:i32,orientation:mat2x2f,height:f32,seed:u32)->vec4f {
    let pitch=49.152/(5.*f32(period));
    let keep=1.-smoothstep(.13,.57,foot/pitch);
    let radii=vec2f(.382,.275);
    let shape=radii.x/radii.y+radii.y/radii.x;
    let power=2.0943951*height*height*shape;
    let brightness=.5*3.14159265*radii.x*radii.y;
    let energy=.5*(dot(inv[0],inv[0])+dot(inv[1],inv[1]));
    let lost=power*(1.-keep*keep)*energy;
    if keep<=0. {return vec4f(0,0,brightness,lost);}
    let period2=vec2i(period);
    let a=tissue_field(u,period2,seed+1u);
    let b=tissue_field(u,period2,seed+2u);
    let warp=mat2x2f(1,0,0,1)+.168*transpose(mat2x2f(a.xy,b.xy));
    // Both orientations have integer entries and length five. Wrapping
    // in cell space keeps the first and last material columns identical.
    let g=orientation*(u*f32(period)+.168*vec2f(a.z,b.z));
    let cell=vec2i(floor(g));
    let q=vec2u((cell%period2+period2)%period2);
    let mark=unpack4x8unorm(continuum_hash(seed^continuum_hash(q.x+u32(period)*q.y)));
    let phase=6.2831853*mark.z;
    let x=vec2f(cos(phase),sin(phase));
    let axes=mat2x2f(x,vec2f(-x.y,x.x));
    let v=transpose(axes)*(fract(g)-.5-.228*(mark.xy-.5))/radii;
    let d=max(0.,1.-dot(v,v));
    let local=(-4.*height*d)*axes*(v/radii);
    let slopes=transpose(.2*orientation*warp*inv)*local;
    return vec4f(keep*slopes,mix(brightness,d*(.57+.86*mark.w),keep),lost);
}
fn continuum_silt(under:Tissue,chart:vec2f,foot:f32,n:vec3f,along:vec3f,inv:mat2x2f,
                  amount:f32,moisture:f32,seed:u32)->Silt {
    let u=chart/49.152;
    let k=continuum_hash(seed+331u);
    let lumps=silt_grain(u,foot,inv,1536,mat2x2f(3.,4.,-4.,3.),.091,k);
    let dust=silt_grain(u,foot,inv,12288,mat2x2f(-4.,3.,-3.,-4.),.148,k+341u);
    let stain=tissue_field(u,vec2i(139,296),k+111u);
    let gouge=tissue_field(u,vec2i(745,1141),k+89u);
    let brush=tissue_field(u,vec2i(1684,3191),k+157u);
    let coarse=1.-smoothstep(.018,.216,foot);
    let middle=1.-smoothstep(.004,.056,foot);
    let close=1.-smoothstep(.0009,.011,foot);
    let place=coarse*stain.z+.68*middle*gouge.z+.5*close*brush.z;
    let grain=saturate(.74*lumps.z+.54*dust.z);
    let dose=amount*(1.+.79*place+.43*(grain-.211));
    let mask=smoothstep(.098,.977,dose);
    let binder=saturate(moisture+.53*place-.33*grain);
    let ochre=mix(vec3f(.643,.355,.131),vec3f(.164,.064,.026),binder);
    let crystal=vec3f(.284,.208,.127)*(grain-.211);
    let colour=max(vec3f(.006),ochre*(1.+.38*place)+crystal);
    let x=normalize(along-n*dot(n,along));
    let strength=1.-.57*binder;
    let grit=strength*(lumps.xy+dust.xy);
    let bevel=transpose(inv)*(.086*middle*gouge.xy+.071*close*brush.xy);
    let slope=grit+bevel;
    let normal=normalize(n-slope.x*x-slope.y*cross(x,n));
    let loss=strength*strength*(lumps.w+dust.w);
    let rough=min(.92,continuum_fold_residual_variance(mix(.63,.264,binder),loss));
    let result=Tissue(mix(under.base,colour,mask),normalize(mix(under.n,normal,mask)),
        sqrt(mix(under.rough*under.rough,rough*rough,mask)),mix(under.moisture,binder*.79,mask));
    return Silt(result,vec3f(mask,binder,grain),vec3f(length(grit),loss,rough));
}
