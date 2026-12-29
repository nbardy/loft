// Distance along a ray is in fine-cell units. Position is in world XYZ,
// storage XZY. Use this integral on the worm and inside the dust.
fn dust_at_cell(v:vec3f)->f32 {
    let p=clamp(v-.5,vec3f(0),vec3f(158.9999,126.9999,158.9999));
    let i=dot(vec3u(p),vec3u(1,25600,160));
    let u=fract(p);
    let a=mix(FineDust[i],FineDust[i+1u],u.x);
    let b=mix(FineDust[i+160u],FineDust[i+161u],u.x);
    let c=mix(FineDust[i+25600u],FineDust[i+25601u],u.x);
    let d=mix(FineDust[i+25760u],FineDust[i+25761u],u.x);
    return mix(mix(a,b,u.z),mix(c,d,u.z),u.y);
}
fn through_dust(p:vec3f,dir:vec3f,scale:f32)->f32 {
    let bounds=vec3f(160,128,160);
    let inv=1./select(dir,vec3f(1.e-7),abs(dir)<vec3f(1.e-7));
    let a=-p*inv;
    let b=(bounds-p)*inv;
    let lo=min(a,b);
    let hi=max(a,b);
    let fold=fold_motion();
    let box=AirFrame[2];
    let pad=2.85*fold.w/box.w;
    let corner=box.xyz-box.w*vec3f(80,0,80);
    var t=max(0.,max(lo.x,max(lo.y,lo.z)));
    var end=min(hi.x,min(hi.y,hi.z));
    if fold.w>0. {
        // Expand the actual slabs before intersecting, including grazing rays.
        let low=lo-abs(inv)*pad;
        let high=hi+abs(inv)*pad;
        t=max(0.,max(low.x,max(low.y,low.z)));
        end=min(high.x,min(high.y,high.z));
    }
    var tau=0.;
    if fold.w>0. {
        // March a straight light ray in world space. Applying the shear to
        // the ray direction once would make the shadow swim across the fold.
        for(var n=0u;n<512u && t<end && tau<8.;n++){
            let step_m=min(end-t,mix(.43,1.04,smoothstep(6.,32.,t*box.w))/box.w);
            let loc=corner+box.w*(p+dir*(t+.5*step_m));
            let cell=(dust_pull(loc,fold)-corner)/box.w;
            if all(cell>=vec3f(.5)) && all(cell<bounds-.5) {
                tau+=scale*step_m*dust_at_cell(cell);
            }
            t+=step_m;
        }
        return exp(-tau);
    }
    for(var n=0u;n<210u && t<end && tau<8.;n++){
        let step_m=min(end-t,mix(.89,1.66,smoothstep(10.,48.,t)));
        tau+=scale*step_m*dust_at_cell(p+dir*(t+.5*step_m));
        t+=step_m;
    }
    return exp(-tau);
}
fn dust_visibility(p:vec3f,dir:vec3f,base:f32)->f32 {
    let box=AirFrame[2];
    if AirFrame[10].z<=.5 || box.w<=0. {return base;}
    let q=(p-box.xyz)/box.w+vec3f(80,0,80);
    return base*through_dust(q,dir,box.w*AirFrame[11].x);
}
