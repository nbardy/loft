// A stratum is one ring in release mass, not in elapsed time. This
// permutation uses all 384 subcells once even at a sharp leading edge.
fn sheet_rank(i:u32)->u32 {
    let j=i/384u;
    return 384u*j+(197u*(i%384u)+151u*j)%384u;
}
fn early_rank(i:u32,amount:f32)->u32 {
    let sector_id=i%192u;
    let a=FirstRise[sector_id].w;
    let b=FirstRise[sector_id+192u].w;
    if min(a,b)<=0. || a==b {return sheet_rank(i);}
    let bias=.95*amount*tanh((b-a)/.296);
    let rank=paired_departure(i/384u,128u,bias,i%384u>=192u);
    // The old permutation can swap the early and late halves of a
    // ring. If the same side owns both events that reverses two
    // strata. Keep the permutation of pairs and order within each.
    let ring=384u*(rank/2u);
    let offset=(197u*sector_id+151u*(rank/2u))%192u;
    return ring+offset+192u*(rank%2u);
}
fn from_sheet(i:u32,start:f32,phase:f32,front:vec4f)->Launch {
    let k=hash_u(i+187881u);
    let theta=TAU*(f32(i%384u)+.5+.72*(rnd(k)-.5))/384.;
    let n=vec2f(cos(theta),sin(theta));
    let tangent=vec2f(-n.y,n.x);
    let r=6.48+3.14*phase+.105*(rnd(k+1u)-.5);
    let dir=theta-2.743;
    let shoulder=cos(3.*dir+.41*sin(4.*dir)+.46*phase);
    let flank=.87-.151*n.x-.091*n.y;
    let shelf=.5+.5*shoulder;
    let wrinkle=grain3(vec3f(n*6.71,1.73*phase))-.5;
    let weak=grain3(vec3f(19.4*n,2.72*phase+8.341))-.5;
    let peak=clamp(flank*(.284+.749*shelf+.31*wrinkle+.174*weak),.161,1.);
    let head=1.-.84*smoothstep(.301,.965,phase);
    let power={{FLIGHT}}().z/1.12;
    let rise=front.y*power*power*head*peak;
    // The broad and fine fissures migrate a fraction of a sector
    // across the launch interval. Independent scatter comes afterwards.
    let turns=theta/TAU;
    let warp=.247*sin(7.*theta+.842)+.213*sin(11.*theta+1.81*phase);
    let broad=(fract(23.*turns+warp+.34*phase)-.5)*(TAU/23.);
    let fine=(fract(71.*turns-.87*warp-.421*phase)-.5)*(TAU/71.);
    let slip=.78*broad+.48*fine;
    let speed=(3.47+4.32*(1.-phase)+1.13*peak+.57*wrinkle)*{{WEATHER}}().z;
    let launch=curtain_velocity(r,speed,rise,slip,1.49,front.z);
    // Breaking the seam can scatter a parcel sideways. Varying the
    // other two components too also changed its range and apex.
    let spread=vec3f(.596,.596,.221+.48*front.z);
    let fuzz=spread*(vec3f(rnd(k+2u),rnd(k+3u),rnd(k+4u))-.5);
    let v=launch+fuzz;
    let horizontal=n*v.x+tangent*v.z;
    let p=vec3f(n.x*r,forecast(r*n,start)+.026,n.y*r);
    let limit=u32(round(separation().x*49152.));
    return Launch(p,vec3f(horizontal.x,v.y,horizontal.y),start,select(4.,5.,release_rank(i)<limit));
}
fn project_sheet(i:u32,source:Launch,front:vec4f,response:vec2f)->vec3f {
    let j=i%384u;
    let partner=(j+192u)%384u;
    let local=FirstRise[j];
    let far_side=FirstRise[partner];
    if local.w<=0. {return source.v;}
    // Evaluate both sides against one direction. Recomputing the
    // antipode by adding pi would perturb the pressure ratio.
    let theta=TAU*(f32(j%192u)+.5)/384.;
    let n=select(1.,-1.,j>=192u)*vec2f(cos(theta),sin(theta));
    let other=384u*(i/384u)+partner;
    var velocity=source.v;
    if response.x>0. && far_side.w>0. && rnd(other+255103u)<front.x {
        let u=(f32(sheet_rank(other))+.5)/49152.;
        let phase=.5-sin(asin(1.-2.*u)/3.);
        let opposing=from_sheet(other,source.time,phase,front).v.y;
        let closing=vec2f(dot(local.xz,n),-dot(far_side.xz,n))+.48*vec2f(local.y,far_side.y);
        velocity.y=shared_rise(vec2f(source.v.y,opposing),closing,4.,response.x);
    }
    if response.y>0. {
        let speed=dot(local.xz,vec2f(-n.y,n.x));
        let arc=response.y*atan2(speed,max(3.,.46*local.y));
        let planar=deflected_throw(source.v.xz,n,arc,1.29);
        velocity=vec3f(planar.x,velocity.y,planar.y);
    }
    return velocity;
}
