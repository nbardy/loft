// WGSL counterparts of continuum_skin.loft and anisotropic_dermis.loft.
// Tangent steps are inverse-warp samples, not normalized directions.
fn skin_deformation_strain(x0:vec3f,x_t:vec3f,x_b:vec3f,eps:f32)->vec4f {
    let jt=(x_t-x0)/eps;
    let jb=(x_b-x0)/eps;
    let a=dot(jt,jt);
    let b=dot(jt,jb);
    let c=dot(jb,jb);
    let gap=length(vec2f(a-c,2.*b));
    let major=sqrt(.5*(a+c+gap));
    let jac=length(cross(jt,jb));
    let angle=.5*atan2(2.*b,select(a-c,1.,gap==0.));
    return vec4f(major/jac,1./major,1./jac,angle);
}
fn buckle_wave(phase:f32,amp:f32)->vec3f {
    let c=cos(phase);
    let valley=.5+.5*c;
    return amp*vec3f(.25-c-.5*c*c,sin(phase)*(1.+c),valley*valley);
}
fn transported_dermis_normal(x_rest:vec3f,n:vec3f,t_vec:vec3f,b_vec:vec3f,jt:vec3f,jb:vec3f,
                              strain:vec4f,base_scale:f32,strength:f32)->vec4f {
    let grad=dermis_slope(x_rest,base_scale);
    let axis=t_vec*cos(strain.w)+b_vec*sin(strain.w);
    let material_axis=normalize(jt*cos(strain.w)+jb*sin(strain.w));
    let tile=x_rest*(.12*base_scale);
    let local=fract(tile);
    let w=local*local*(vec3f(3)-2.*local);
    let shortening=clamp(1.-strain.y,0.,.65);
    let amp=shortening*smoothstep(.02,.10,shortening);
    var folds=vec3f(0);
    for(var i=0u;i<8u;i++){
        let off=vec3f(f32(i&1u),f32((i>>1u)&1u),f32((i>>2u)&1u));
        let basis=vec3f(1)-abs(w-off);
        let phase=12.5663706*dot(local-off,material_axis);
        folds+=buckle_wave(phase,amp)*(basis.x*basis.y*basis.z);
    }
    let cell_tilt=t_vec*dot(jt,grad)+b_vec*dot(jb,grad);
    return vec4f(normalize(n-strength*(cell_tilt+axis*(4.*folds.y))),folds.z);
}
fn dermis_slope(p:vec3f,scale:f32)->vec3f {
  let chart=p*scale*vec3f(0.9,1.35,1.05)+0.20*sin(p.yzx*8.0);
  let cell=floor(chart);
  let f=fract(chart);
  var first=10.0; var second=10.0;
  var a=vec3f(0); var b=vec3f(0);
  for(var k=-1;k<=1;k++){for(var j=-1;j<=1;j++){for(var i=-1;i<=1;i++){
    let off=vec3f(f32(i),f32(j),f32(k));
    let h=cell+off;
    let rnd=fract(sin(vec3f(dot(h,vec3f(17.2,37.1,14.8)),dot(h,vec3f(61.7,19.2,33.8)),dot(h,vec3f(12.2,53.9,92.3))))*4375.71);
    let d=f-off-0.18-0.64*rnd;
    let r=dot(d,d);
    if(r<first){second=first;b=a;first=r;a=d;}else if(r<second){second=r;b=d;}
  }}}
  let grad=(b*inverseSqrt(max(second,0.00001))-a*inverseSqrt(max(first,0.00001)));
  let pulled=grad*vec3f(0.9,1.35,1.05)+(1.6/scale)*grad.zxy*cos(p*8.0);
  let slope=pulled*(1.0-smoothstep(0.035,0.22,sqrt(second)-sqrt(first)));
  return slope;
}

fn skin_tangent(n:vec3f,axis:vec3f)->vec3f {
  let tangent = axis - n * dot(n,axis);
  let ref_axis = select(vec3f(0,1,0),vec3f(1,0,0),abs(n.y)>0.8);
  return normalize(select(cross(n,ref_axis),tangent,dot(tangent,tangent)>1e-8));
}


fn morph_dermis(p:vec3f,n:vec3f,stretch_dir:vec3f,stretch_ratio:f32,fold_compress:f32,base_scale:f32,strength:f32,want_normal:bool)->vec4f {
    let t=skin_tangent(n,stretch_dir);
    let b=cross(n,t);

    let fold = clamp(fold_compress,0.0,1.0);
    let inv_t = 1.0/max(stretch_ratio,0.25);
    let inv_b = 1.0+1.8*fold;
    // R diag(1/lambda) R^T has the same metric as principal coordinates,
    // but keeps the resting lattice fixed when the tangent frame rotates.
    let u = p + t*((inv_t-1.0)*dot(p,t)) + b*((inv_b-1.0)*dot(p,b));
    // Integrating the density keeps each local frequency in [0.6,1.8].
    // Multiplying the position by a varying scale can fold the chart back.
    let k = vec3f(2.3,1.4,1.7);
    let bias = vec3f(0.3,0.7,-0.9);
    let density = 1.2+0.6*sin(k*u+bias);
    let x = max(base_scale,0.1)*(1.2*u+0.6*(cos(bias)-cos(k*u+bias))/k);
    let warp = 0.18*sin(x.yzx*0.69+vec3f(0.4,1.7,2.2));
    let chart = x+warp;
    let cell = floor(chart);
    var first = 10.0;
    var second = 10.0;
    var a = vec3f(0);
    var b2 = vec3f(0);
    var tint = 0.0;
    for (var iz=-1; iz<=1; iz++) {
      for (var iy=-1; iy<=1; iy++) {
        for (var ix=-1; ix<=1; ix++) {
          let off = vec3f(f32(ix),f32(iy),f32(iz));
          let h = cell+off;
          let rnd = fract(sin(vec3f(dot(h,vec3f(17.2,37.1,14.8)),
                                    dot(h,vec3f(61.7,19.2,33.8)),
                                    dot(h,vec3f(12.2,53.9,92.3))))*4375.71);
          let d = fract(chart)-off-0.18-0.64*rnd;
          let r = dot(d,d);
          if (r<first) {
            second=first; b2=a;
            first=r; a=d; tint=rnd.y;
          } else if (r<second) {
            second=r; b2=d;
          }
        }
      }
    }
    // Signed distance to the bisector of the two candidate sites.
    let separation = max(length(b2-a),1e-4);
    let gap = (second-first)/(2.0*separation);
    let edge = clamp(gap/0.135,0.0,1.0);
    let weight = mix(1.0,0.58,clamp(stretch_ratio-1.0,0.0,1.0))*(1.0-0.55*fold);
    let depth = (1.0-smoothstep(0.0,1.0,edge))*weight;
    let gc = (b2-a)/separation*(6.0*edge*(1.0-edge))*weight;
    let warp_d = 0.1242*cos(x.yzx*0.69+vec3f(0.4,1.7,2.2));
    // A smooth pebble height sin(x)sin(y)sin(z) inside each warped plaque.
    let micro = chart*vec3f(4.1,3.7,4.5);
    let grain = 0.048*vec3f(1.0,0.9024,1.0976)*cos(micro)*sin(micro.yzx)*sin(micro.zxy);
    let gchart = gc+grain;
    let gu = density*(gchart+(gchart*warp_d).zxy);
    let plaque = gu+t*((inv_t-1.0)*dot(t,gu))+b*((inv_b-1.0)*dot(b,gu));
    // A narrow, rounded valley and a broad back. Differential is taken before
    // projection; the phase drift along the fold also contributes a slope.
    let along = dot(p,t)*base_scale;
    let across = dot(p,b)*base_scale;
    let phase = across*5.2+0.64*sin(along*1.7);
    let skew = phase+0.38*(1.0-cos(phase));
    let valley = 0.5+0.5*cos(skew);
    let crease = pow(valley,4.0);
    let phase_grad = 5.2*b+1.088*cos(along*1.7)*t;
    let tension = smoothstep(1.0,2.25,stretch_ratio);
    let lines = 2.0*valley*valley*valley*sin(skew)*(1.0+0.38*sin(phase))*phase_grad;
    let slope = max(strength,0.0)*(plaque + lines*(0.40*fold+0.045*tension));
    let tang = slope-n*dot(n,slope);
    if (want_normal) { return vec4f(normalize(n-tang/max(1.0,length(tang)/0.95)),0.0); }
    return vec4f(depth,fold*crease,tint,tension*(1.0-depth)*(1.0-crease));
}
fn fold_crease_normal(p:vec3f,n:vec3f,fold_axis:vec3f,fold_prox:f32,freq:f32,strength:f32)->vec3f {
    let t=skin_tangent(n,fold_axis);
    let b=cross(n,t);

    let k = 6.2831853*max(freq,0.01);
    let u = dot(p,t)*k;
    let v = dot(p,b)*k;
    let fork = 0.5+0.5*sin(0.24*u);
    let phase = v+2.6*fork*fork;
    let crown = 0.5+0.5*cos(phase);
    let daughter = 2.0*crown*crown*crown*sin(phase)*(b+0.624*fork*cos(0.24*u)*t);
    let trunk = 0.5+0.5*cos(v);
    let slope = 0.6*(2.0*trunk*trunk*trunk*sin(v)*b)+0.4*daughter;
    return normalize(n-slope*strength*smoothstep(0.0,1.0,fold_prox));
}

// Invert a planar tapered limb sweep. Axial coordinates follow the
// endpoints, perpendicular distances stay in metres as the joint rotates.
fn restSegment(p:vec2f,a:vec2f,b:vec2f,ra:vec2f,rb:vec2f)->vec2f {
    let v=b-a;
    let w=rb-ra;
    let u=dot(p-a,v)/dot(v,v);
    let across=dot(p-a,normalize(vec2f(-v.y,v.x)));
    return ra+w*u+normalize(vec2f(-w.y,w.x))*across;
}
