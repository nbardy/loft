// Local coordinates in metres. A union of two cubic lattices gives an exact
// BCC Voronoi nearest feature with two comparisons, independent of ray angle.
struct ShellHit { position:vec3f, normal:vec3f, height:f32, fibre:f32, travel:f32 }
alias loft_type_ShellHit=ShellHit;
fn carve_cell(p:vec3f)->vec3f {
    let a=fract(p+.5)-.5;let b=fract(p)-.5;
    return select(a,b,dot(b,b)<dot(a,a));
}
// Each compact dome is C1 at its support radius. Cell ties use a one-sided gradient.
fn carve_dome(q:vec3f,frequency:vec3f)->vec4f {
    let d=carve_cell(q*frequency);
    let h=max(0.0,1-2.85*dot(d,d));
    return vec4f(-11.4*h*d*frequency,h*h);
}
// The cyclic warp is a full 3D deformation. Transport its gradient by J^T.
fn shell_field(p:vec3f,bark:bool,foot:f32)->vec4f {
    var q=p;
    if bark {q*=vec3f(1,.095,1);}
    let phase=q.yzx*vec3f(16.7,20.3,14.9)+vec3f(2,.6,4);
    let phi=q.zxy*vec3f(43,37,48)+vec3f(1,4,2);
    let warped=q+.038*sin(phase)+.007*sin(phi);
    let broad=carve_dome(warped,vec3f(12.5));
    let middle=carve_dome(warped.yzx+vec3f(.03,.053,.011),vec3f(43,53,48)).zxyw;
    let micro=carve_dome(warped.zxy+vec3f(.017,.09,.04),vec3f(279,333,select(112.,67.,bark))).yzxw;
    let medium_band=1-smoothstep(.004,.025,foot);
    let micro_band=1-smoothstep(.00065,.005,foot);
    let h=.018*broad+.010*mix(vec4f(0,0,0,.37),middle,medium_band)+.004*mix(vec4f(0,0,0,.37),micro,micro_band);
    let cross1=(h.xyz*.038*cos(phase)*vec3f(16.7,20.3,14.9)).zxy;
    let cross2=(h.xyz*.007*cos(phi)*vec3f(43,37,48)).yzx;
    let grad=(h.xyz+cross1+cross2)*select(vec3f(1),vec3f(1,.095,1),bark);
    return vec4f(grad,h.w);
}
fn volume_carve(p:vec3f,n:vec3f,v:vec3f,bark:bool,amount:f32,foot:f32)->ShellHit {
    let mu=max(.0001,dot(n,v));let depth=.034*amount;
    if depth<=foot*1.45 {
        // Only the differential field survives the projected pixel aperture.
        let h=shell_field(p,bark,foot);return ShellHit(p,normalize(n-amount*h.xyz),h.w/.032,length(h.xyz),0);
    }
    let end=depth/mu;
    // At end the implicit field is nonpositive for all three octaves. Test
    // intervals front to back, then bisect the first observed sign change.
    var lo=0.;var hi=end;var safe=depth*(1.-.032/.034)/(mu+12.*amount);
    for(var i=1u;i<=6u;i++){
        let t=min(end,max(end*f32(i)/6,lo+safe));let h=shell_field(p-v*t,bark,foot).w;
        let gap=depth-mu*t-amount*h;
        if gap<=0 {hi=t;break;}
        // ||Jwarp|| <= 2.108, ||grad dome|| <= 2.60 prior to scaling.
        // F/(mu+12a) contains no root, even on the fine shoot octave.
        lo=t;safe=gap/(mu+12.*amount);
    }
    for(var j=0u;j<4u;j++){
        let mid=(lo+hi)*.5;let h=shell_field(p-v*mid,bark,foot).w;
        if depth-mu*mid-amount*h>0 {lo=mid;}else{hi=mid;}
    }
    let t=.5*(lo+hi);let pos=p-v*t;let h=shell_field(pos,bark,foot);
    let normal=normalize(n-amount*h.xyz);
    return ShellHit(pos,normal,saturate(h.w/.032),length(h.xyz),t);
}
// A shadow ray leaves the shell after depth/(n.l). At subpixel footprints
// smooth the three horizon tests to avoid a binary stipple in distant stands.
fn shell_visibility(hit:ShellHit,p:vec3f,n:vec3f,l:vec3f,bark:bool,amount:f32,foot:f32)->f32 {
    if hit.travel<=0 {return 1.;}
    let height=dot(p-hit.position,n);let mu=dot(n,l);
    if mu<=0 {return .0;}
    let end=min(.075,height/max(mu,.001));var visible=1.;
    for(var i=1u;i<=3u;i++){
        let d=end*f32(i)/4;let h=shell_field(hit.position+d*l,bark,foot).w;
        let gap=.034*amount-height+mu*d-amount*h;
        visible=min(visible,smoothstep(-.0015, .0002,gap+.0008));
    }
    return visible;
}
