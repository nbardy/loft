struct Silt { finish:Tissue, light:vec3f, detail:vec3f, grains:vec3f }
// A cell is only an address for candidates. Each centre is uniform over
// the whole cell, including its border, and may lie across the meridian.
// In local elliptical coordinates u=x+βy², v=y the Jacobian is one.
// The shear multiplies the second axial slope moment by 1+0.4β².
fn silt_grain(u:vec2f,foot:f32,inv:mat2x2f,period:i32,orientation:mat2x2f,height:f32,seed:u32)->vec4f {
    let pitch=49.152/(5.*f32(period));
    let keep=1.-smoothstep(.13,.57,foot/pitch);
    let radii=vec2f(.382,.275);
    let bend=.61;
    let shape=radii.y/radii.x+(1.+.4*bend*bend)*radii.x/radii.y;
    let power=2.0943951*height*height*shape;
    let brightness=.5*3.14159265*radii.x*radii.y;
    let energy=.5*(dot(inv[0],inv[0])+dot(inv[1],inv[1]));
    let lost=power*(1.-keep*keep)*energy;
    if keep<=0. {return vec4f(0,0,brightness,lost);}
    let g=orientation*(u*f32(period));
    let cell=vec2i(floor(g));
    let period2=vec2i(period);
    var gradient=vec2f(0);
    var crown=0.;
    for(var cy=-1;cy<=1;cy++){for(var cx=-1;cx<=1;cx++){
        let shift=vec2i(cx,cy);
        let d=fract(g)-vec2f(shift);
        if any(abs(d-.5)>vec2f(1.16)) {continue;}
        let q=vec2u(((cell+shift)%period2+period2)%period2);
        let base=continuum_hash(seed^continuum_hash(q.x+u32(period)*q.y));
        for(var j=0u;j<3u;j++){
            let mark=continuum_hash(base+0x3f0f17fdu*(1u+j));
            if mark>=0x55555555u {continue;}
            let k=continuum_hash(mark+928451u);
            let centre=unpack2x16unorm(k);
            let z=d-centre;
            if dot(z,z)>.4356 {continue;}
            let key=continuum_hash(k+73973u);
            let size=select(.55,1.30288142,(key&1u)!=0u);
            let b=select(-bend,bend,(key&2u)!=0u);
            let phase=6.2831853*f32(key>>16u)/65536.;
            let x=vec2f(cos(phase),sin(phase));
            let axes=mat2x2f(x,vec2f(-x.y,x.x));
            let v=transpose(axes)*z/(size*radii);
            let area=vec2f(v.x+b*v.y*v.y,v.y);
            let w=1.-dot(area,area);
            if w<=0. {continue;}
            let mineral=.19+1.62*f32((key>>2u)&16383u)/16383.;
            let deriv=vec2f(area.x,area.y*(1.+2.*b*area.x))/radii;
            gradient+=(-4.*height*w)*(axes*deriv);
            crown+=w*mineral;
        }
    }}
    let slopes=transpose(.2*orientation*inv)*gradient;
    return vec4f(keep*slopes,mix(brightness,crown,keep),lost);
}
fn continuum_silt(under:Tissue,chart:vec2f,foot:f32,n:vec3f,along:vec3f,inv:mat2x2f,
                  amount:f32,moisture:f32,seed:u32)->Silt {
    let u=chart/49.152;
    let k=continuum_hash(seed+331u);
    let lumps=silt_grain(u,foot,inv,1536,mat2x2f(3.,4.,-4.,3.),.091,k);
    let dust=silt_grain(u,foot,inv,12288,mat2x2f(4.,3.,-3.,4.),.148,k+341u);
    let powder=silt_grain(u,foot,inv,61440,mat2x2f(-5.,0.,0.,-5.),.103,k+79u);
    let stain=tissue_field(u,vec2i(139,296),k+111u);
    let gouge=tissue_field(u,vec2i(745,1141),k+89u);
    let brush=tissue_field(u,vec2i(1684,3191),k+157u);
    let coarse=1.-smoothstep(.018,.216,foot);
    let middle=1.-smoothstep(.004,.056,foot);
    let close=1.-smoothstep(.0009,.011,foot);
    let place=coarse*stain.z+.68*middle*gouge.z+.5*close*brush.z;
    let grain=saturate(.55*lumps.z+.47*dust.z+.26*powder.z);
    let dose=amount*(1.+.79*place+.43*(grain-.211));
    let mask=smoothstep(.098,.977,dose);
    let binder=saturate(moisture+.53*place-.33*grain);
    let ochre=mix(vec3f(.643,.355,.131),vec3f(.164,.064,.026),binder);
    let crystal=vec3f(.284,.208,.127)*(grain-.211);
    let colour=max(vec3f(.006),ochre*(1.+.38*place)+crystal);
    let x=normalize(along-n*dot(n,along));
    let strength=1.-.57*binder;
    let grit=strength*(lumps.xy+dust.xy+powder.xy);
    let bevel=transpose(inv)*(.086*middle*gouge.xy+.071*close*brush.xy);
    let slope=grit+bevel;
    let normal=normalize(n-slope.x*x-slope.y*cross(x,n));
    let loss=strength*strength*(lumps.w+dust.w+powder.w);
    let rough=min(.92,continuum_fold_residual_variance(mix(.63,.264,binder),loss));
    let result=Tissue(mix(under.base,colour,mask),normalize(mix(under.n,normal,mask)),
        sqrt(mix(under.rough*under.rough,rough*rough,mask)),mix(under.moisture,binder*.79,mask));
    return Silt(result,vec3f(mask,binder,grain),vec3f(length(grit),loss,rough),vec3f(lumps.z,dust.z,powder.z));
}
