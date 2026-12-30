@group(1) @binding(4) var<storage,read> ContinuumBank:array<ContinuumRow>;
@group(1) @binding(5) var<storage,read> QuadBvh:array<vec4u>;
fn bvhRow(i:u32)->vec4u {return QuadBvh[i];}
@group(1) @binding(6) var<storage,read> HazeField:array<vec2u>;
struct Lamp { source:vec4f, once:vec4f, twice:vec4f }
struct SurfaceLight { sky:vec4f, body:vec4f, ground:vec4f, second:vec4f, through:vec4f, outgoing:vec4f }
@group(1) @binding(7) var<storage,read> LampRead:array<Lamp>;
@group(1) @binding(8) var<storage,read> SurfaceMap:array<SurfaceLight>;
@group(3) @binding(0) var SunMap:texture_depth_2d;
{{BED}}
fn continuum_load(i:u32)->ContinuumRow {return ContinuumBank[i];}
{{UPPER}}
fn lamp(i:u32)->mat3x4f {
    return mat3x4f(LampRead[i].source,LampRead[i].once,LampRead[i].twice);
}
fn soft_light(f:Fragment)->mat3x4f {
    let u=240.*fract(f.uv.x/6.2831853);
    let x=u32(u)%240u;
    let y=(x+1u)%240u;
    var row=f.row-416.;
    if f.start!=0u {
        // On the enamel recover the underlying chart from the same
        // cleft warp as the sculpt. Depth on its own is not a row.
        let edge=f.uv.y+f.uv.z;
        var lo=0.;
        var hi=143.;
        for(var it=0;it<10;it++){
            let mid=.5*(lo+hi);
            let q=9.-mid*.16875;
            let station=q+(edge-9.)*smoothstep(-6.,9.,q);
            if station>f.uv.y {lo=mid;}else{hi=mid;}
        }
        row=.5*(lo+hi);
    }
    let v=clamp(row,0.,143.);
    let r=min(u32(v),142u);
    let first=1920u+240u*r;
    let a=lamp(first+x)*(1.-fract(u))+lamp(first+y)*fract(u);
    let b=lamp(first+240u+x)*(1.-fract(u))+lamp(first+240u+y)*fract(u);
    return a+(b-a)*(v-f32(r));
}
struct IrradianceSlope { x:vec4f, y:vec4f, z:vec4f }
@group(1) @binding(9) var<storage,read> BounceSlope:array<IrradianceSlope>;
fn receiver_slope(i:u32)->mat3x3f {
    let g=BounceSlope[i];
    return mat3x3f(g.x.xyz,g.y.xyz,g.z.xyz);
}
struct IncidentLight { field:SurfaceLight, gradient:mat3x3f }
fn surface_field(f:Fragment)->IncidentLight {
    var gradient=mat3x3f();
    // Invert the two affine halves of this quad, including the tooth
    // charts. A bilinear filter would spill energy across the diagonal.
    let limit=select(select(vec2u(8,8),vec2u(256,192),f.start==150721u),vec2u(240,576),f.start==0u);
    let uv=clamp(f.local,vec2f(0.),vec2f(limit));
    let cell=min(vec2u(uv),limit-1u);
    let h=uv-vec2f(cell);
    let stride=limit.x+1u;
    let origin=f.start+cell.x+cell.y*stride;
    let second=h.x+h.y>1.;
    let u=select(h,1.-h,second);
    let v=1.-u.x-u.y;
    let bed=f.start==150721u && {{MINERAL_LIGHT}}()>0.;
    if bed || ({{SHELL_WEAR}}().w>0. && f.start==0u) {
        gradient=receiver_slope(select(origin,origin+stride+1u,second))*v
            +receiver_slope(origin+select(1u,stride,second))*u.x
            +receiver_slope(origin+select(stride,1u,second))*u.y;
    }
    let a=SurfaceMap[select(origin,origin+stride+1u,second)];
    let b=SurfaceMap[origin+select(1u,stride,second)];
    let c=SurfaceMap[origin+select(stride,1u,second)];
    let light=SurfaceLight(v*a.sky+u.x*b.sky+u.y*c.sky,v*a.body+u.x*b.body+u.y*c.body,
        v*a.ground+u.x*b.ground+u.y*c.ground,v*a.second+u.x*b.second+u.y*c.second,
        v*a.through+u.x*b.through+u.y*c.through,v*a.outgoing+u.x*b.outgoing+u.y*c.outgoing);
    return IncidentLight(light,gradient);
}
fn returned(a:f32,row:f32)->mat3x4f {
    let uv=vec2f(60.*fract(a/6.2831853),clamp((row-408.)*.25,0.,31.));
    let i=vec2u(uv);
    let h=fract(uv);
    let x=i.x%60u;
    let y=(i.x+1u)%60u;
    let first=min(i.y,30u)*60u;
    let b=lamp(first+x)*(1.-h.x)+lamp(first+y)*h.x;
    let c=lamp(first+60u+x)*(1.-h.x)+lamp(first+60u+y)*h.x;
    return b+(c-b)*(uv.y-f32(first/60u));
}

// Invert the projected position secants, then carry the material secants
// through that inverse. This also reverses the bitangent on the lining.
// Bound the gain when the rolled edge projects to a grazing sliver.
// The opposite point in the same material ring follows the broad
// bend and ignores the undercut of an individual step. Bilerp over the
// wrapped meridian so a moving highlight never snaps between columns.
fn across_ring(f:Fragment)->vec3f {
    let uv=clamp(f.local,vec2f(0.),vec2f(240.,399.));
    let u=vec2u(uv);
    let h=fract(uv);
    let a=(u.x+120u)%240u+241u*u.y;
    let lo=mix(Shell[a].pos.xyz,Shell[a+1u].pos.xyz,h.x);
    let hi=mix(Shell[a+241u].pos.xyz,Shell[a+242u].pos.xyz,h.x);
    return normalize(f.pos.xyz-mix(lo,hi,h.y));
}

fn rest_differential(n:vec3f,along:vec3f,dp:mat2x3f,dc:mat2x2f)->mat2x2f {
    let t=normalize(along-dot(n,along)*n);
    let b=cross(t,n);
    let x=vec2f(dot(dp[0],t),dot(dp[0],b));
    let y=vec2f(dot(dp[1],t),dot(dp[1],b));
    let det=x.x*y.y-x.y*y.x;
    let j=dc*mat2x2f(y.y,-x.y,-y.x,x.x)*(det/(det*det+1e-18));
    return j*(1./max(1.,.3333*max(length(j[0]),length(j[1]))));
}

fn visibility(p:vec3f,n:vec3f)->f32 {
    let q=key_clip(p+.079*n);
    if max(abs(q.x),abs(q.y))>.99 {return 1.;}
    let coord=(vec2f(.5,-.5)*q.xy+.5)*vec2f(textureDimensions(SunMap))-.5;
    let xy=vec2i(coord);
    var v=0.;
    for(var i=-2;i<=2;i++){for(var j=-2;j<=2;j++){
        let d=vec2i(i,j);
        let w=max(vec2f(0),2.-abs(vec2f(d)-fract(coord)));
        v+=w.x*w.y*step(q.z-.00036,textureLoad(SunMap,xy+d,0));
    }}
    return mix(v/16.,1.,smoothstep(.77,.99,max(abs(q.x),abs(q.y))));
}
// The first blocker is the sunlit skin. Its distance from the outer
// surface is only a thickness estimate near the rim. Keep a gap between
// valves dark, and suppress sub-texel self-shadow in the chipped lip.
fn transmitted_red(p:vec3f,n:vec3f)->f32 {
    let q=key_clip(p);
    if max(abs(q.x),abs(q.y))>.96 {return 0.;}
    let dim=vec2f(textureDimensions(SunMap));
    let st=(vec2f(.5,-.5)*q.xy+.5)*dim;
    var amount=0.;
    for(var k=0u;k<9u;k++){
        let a=f32(k)*2.399963;
        let tap=1.35*sqrt(f32(k))*vec2f(cos(a),sin(a));
        let depth=textureLoad(SunMap,vec2i(st+tap),0);
        let gap=180.*max(0.,q.z-depth);
        amount+=exp(-.96*gap)*smoothstep(.047,.28,gap);
    }
    return amount/9.*smoothstep(-.09,.52,-dot(n,key()));
}
// The penumbra on a dune grows with distance from the blocker. Account
// for the receiver's slope, so the wide taps do not shadow the dune itself.
fn ground_shadow(p:vec3f,n:vec3f)->f32 {
    let q=key_clip(p+.11*n);
    let extent=max(abs(q.x),abs(q.y));
    if extent>=.99 {return 1.;}
    let l=key();
    let right=normalize(cross(vec3f(0,1,0),l));
    let pixel=vec2f(textureDimensions(SunMap));
    let coord=(vec2f(.5,-.5)*q.xy+.5)*pixel;
    let depth=q.z-.00045;
    let slope=vec2f(dot(n,right),-dot(n,cross(l,right)))/(180.*max(.26,dot(l,n)));
    var sum=0.;
    var blockers=0.;
    for(var i=0;i<8;i++){
        let a=2.399963*f32(i);
        let d=vec2f(cos(a),sin(a))*1.18*sqrt((f32(i)+.5)*.125);
        let gap=depth+dot(d,slope)-textureLoad(SunMap,vec2i(coord+d*pixel/96.),0);
        blockers+=step(.001,gap);
        sum+=max(gap,0.);
    }
    let radius=clamp(3.33*sum/max(1.,blockers),.14,1.18);
    var covered=0.;
    for(var i=0;i<24;i++){
        let a=2.399963*f32(i);
        let d=vec2f(cos(a),sin(a))*radius*sqrt((f32(i)+.5)/24.);
        let uv=clamp(vec2i(coord+d*pixel/96.),vec2i(0),vec2i(pixel)-1);
        covered+=step(depth+dot(d,slope),textureLoad(SunMap,uv,0));
    }
    return mix(covered/24.,1.,smoothstep(.77,.99,extent));
}
// Filter the signed variation so the average colour survives a pullback.
// Allow for the bend of each channel in its nominal frequency per metre.
fn sand_band(q:vec3f,frequency:f32,fp:f32)->f32 {
    let keep=1.-smoothstep(.24,.5,frequency*fp);
    if keep<=0. {return 0.;}
    return keep*(grain3(q)-.5);
}
// xy are derivatives per material metre, z is signed height. Carry
// the pixel footprint through the same bend that shapes the ridges.
fn sand_relief(q:vec2f,grad:mat2x2f,du:mat2x2f,seed:u32)->vec3f {
    let pixel=transpose(grad)*du;
    let x=pixel[0];
    let y=pixel[1];
    let span=continuum_major_axis(dot(x,x),dot(x,y),dot(y,y));
    let keep=1.-smoothstep(.19,.46,span);
    if keep<=0. {return vec3f(0.);}
    let a=tissue_field(q/16384.,vec2i(16384),seed);
    return keep*vec3f(grad*a.xy,a.z);
}
fn wind_cmul(a:vec2f,b:vec2f)->vec2f {
    return vec2f(a.x*b.x-a.y*b.y,a.x*b.y+a.y*b.x);
}

// Four nearby directions interfere. Where their phases cancel,
// crests meet and fork. Soft normalization keeps the derivative
// finite there. The second and third harmonics follow the same
// forks. Average lost slope power feeds the roughness term.
fn wind_patch(phase:vec3f,reach:vec3f,span:vec3f,du:mat2x2f,seed:u32)->vec4f {
    let alpha=vec4f(-2.37,-.715,1.161,1.924);
    let beta=vec4f(-3.31,6.02,-5.68,2.97);
    let q_eta=vec2f(.44*reach.z+.28*span.z,-.28*reach.z+.44*span.z);
    let g_eta=mat2x2f(.44*reach.xy+.28*span.xy,-.28*reach.xy+.44*span.xy);
    let eta=sand_relief(q_eta,g_eta,du,seed);
    let gamma=vec4f(2.4,-1.9,1.3,-1.8);
    let psi=6.2831853*unpack4x8unorm(continuum_hash(seed));
    let theta=vec4f(phase.z)+alpha*reach.z+beta*span.z+gamma*eta.z+psi;
    let kx=vec4f(phase.x)+alpha*reach.x+beta*span.x+gamma*eta.x;
    let ky=vec4f(phase.y)+alpha*reach.y+beta*span.y+gamma*eta.y;
    let px=kx*du[0].x+ky*du[0].y;
    let py=kx*du[1].x+ky*du[1].y;
    let w2=px*px+py*py;
    let fm=1.-smoothstep(vec4f(1.1025),vec4f(5.6644),w2);
    let f_pow=.25*dot(fm,fm);
    // Partial filtering is approximate. For the resolved field,
    // split gradient variance into a common phase and zero-mean
    // changes in direction. Average the three independent relative
    // phases on the torus. See TIDE.md for the quadrature.
    let phase_mean=.25*vec2f(dot(kx,vec4f(1.)),dot(ky,vec4f(1.)));
    let mean_power=dot(phase_mean,phase_mean);
    let spread=max(0.,.25*(dot(kx,kx)+dot(ky,ky))-mean_power);
    let gains=vec3f(1.,.235,.068);
    let h_var=mean_power*vec3f(.3553401,1.1119895,2.0342575)
             +spread*vec3f(.5096640,.8704919,1.1674952);
    if f_pow<=0. {
        return vec4f(0.,0.,0.,.125*dot(h_var,gains*gains));
    }
    let w2_eff=dot(fm*fm,w2)/(4.*f_pow);
    let keep=1.-smoothstep(vec3f(1.1025),vec3f(5.6644),w2_eff*vec3f(1.,4.,9.));
    let fp_eff=1.27*f_pow/(f_pow+.27);
    let surv=vec3f(fp_eff,fp_eff*fp_eff,fp_eff*fp_eff*fp_eff)*(keep*keep);
    let loss=.125*dot(h_var,gains*gains*(vec3f(1.)-surv));
    let c4=fm*cos(theta);
    let s4=fm*sin(theta);
    let z=.5*vec2f(dot(c4,vec4f(1.)),dot(s4,vec4f(1.)));
    let dz_r=-.5*vec2f(dot(s4,kx),dot(s4,ky));
    let dz_i=.5*vec2f(dot(c4,kx),dot(c4,ky));
    let rho=inverseSqrt(dot(z,z)+.2025);
    let z1=rho*z;
    let zdot=(rho*rho)*(z.x*dz_r+z.y*dz_i);
    let dzr=rho*dz_r-z1.x*zdot;
    let dzi=rho*dz_i-z1.y*zdot;
    let z2=wind_cmul(z1,z1);
    let z3=wind_cmul(z2,z1);
    let rem=.3535534*gains*keep;
    let a1=vec2f(rem.x,0.);
    let a2=rem.y*vec2f(.9171208,.3986093);
    let a3=rem.z*vec2f(.6822212,.7311458);
    let h=a1.x*z1.y+(a2.x*z2.y+a2.y*z2.x)+(a3.x*z3.y+a3.y*z3.x);
    let df=a1+2.*wind_cmul(a2,z1)+3.*wind_cmul(a3,z2);
    let dh=df.y*dzr+df.x*dzi;
    return vec4f(dh,h,loss);
}

{{FACETS}}
// The chart follows the cover flow, including each local stretch.
// About 1.5 faces per square mm. The source's half-angle is
// halved again in half-vector space. A coherent footprint replaces
// spatial dither as the lens moves over grazing sand.
fn crystal_return(view:vec3f,light:vec3f,home:vec2f,du:mat2x2f,
                  rough:f32,opening:f32,dome:vec3f)->vec4f {
    let micro=length(vec2f(.047,.5*transport().z));
    let f0=.044;
    let split=glint_iso_dfg(view.z,rough);
    let exit=saturate(f0*split.x+split.y);
    var sun=vec3f(0.);
    if opening>0. && light.z>0. {
        let gloss=eval_glint_ggx(view,light,home,du[0],du[1],rough,20.5,micro,vec3f(f0));
        sun=gloss*vec3f(2.97,2.23,1.51)*(OP_PI*light.z*opening);
    }
    return vec4f(dome*exit+sun,exit);
}

// OpenPBR takes single-scatter colour. Invert its mean EON albedo
// first, so the sand sends back the same colour used by mesh exchange.
// For uniform illumination the returned multiple-scatter term then
// simplifies to rho * colour. All lighting inputs are irradiance / pi.
fn dry_sand(colour:vec3f,rough:f32,n:vec3f,t:vec3f,view:vec3f,sun:f32,dome:vec3f,
            home:vec2f,du:mat2x2f,faces:f32)->vec3f {
    let local=transpose(openpbr_frame(n,t));
    let eye=local*view;
    let v=normalize(vec3f(eye.xy,max(1.e-4,eye.z)));
    let l=local*key();
    let a=1./(1.+(.5-2./(3.*OP_PI))*rough);
    let mean=a*(1.+(2./3.-28./(15.*OP_PI))*rough);
    let rho=colour/(colour+(1.-colour)*mean);
    let ef=op_eon_albedo(v.z,rough,a);
    let sky=rho*(ef+(1.-ef)*colour);
    let direct=eval_eon_diffuse(v,l,rho,rough)*(OP_PI*max(0.,l.z)*sun);
    let diffuse=sky*dome+vec3f(2.97,2.23,1.51)*direct;
    if faces<=0. {return diffuse;}
    let glint=crystal_return(v,l,home,du,clamp(rough-.035,.54,.79),sun,dome);
    // Split the reflected fraction out of the EON return. Adding
    // the interface on top brightened even a uniform white furnace.
    return diffuse*(1.-faces*glint.w)+faces*glint.rgb;
}
fn slip_face_colour(p:vec3f,n:vec3f,v:vec3f,light:f32,fp:f32,uv:vec4f,
                    along:vec3f,dp:mat2x3f,du:mat2x2f,dome:vec4f,arrival:IncidentLight)->vec3f {
    let change=uv.zw;
    let home=uv.xy;
    let x=vec2f(.986,.167);
    let z=vec2f(-.167,.986);
    let down=vec3f(x,dot(home,x));
    let across=vec3f(z,dot(home,z));
    let drift=sand_relief(vec2f(.091*down.z,.137*across.z),mat2x2f(.091*x,.137*z),du,1975u);
    let broad=sand_relief(.21*home,mat2x2f(.21,0.,0.,.21),du,1961u);
    let channel=across+.97*drift+.41*broad;
    let rill=sand_relief(vec2f(.34*down.z,1.07*channel.z),mat2x2f(.34*x,1.07*channel.xy),du,476u);
    let line=channel+.115*rill;
    let trickle=sand_relief(vec2f(1.02*down.z,3.42*line.z),mat2x2f(1.02*x,3.42*line.xy),du,1703u);
    let fine=line+.042*trickle;
    let threads=sand_relief(vec2f(2.76*down.z,7.2*fine.z),mat2x2f(2.76*x,7.2*fine.xy),du,2145u);

    // Short banks of crosswind relief break up the long channels. At
    // collapse the loose rim rolls in arcs carried by the sliding cover.
    let wind=down+.29*across+1.41*broad+.56*drift+.16*rill;
    let rib=sand_relief(vec2f(2.36*wind.z,.71*line.z),mat2x2f(2.36*wind.xy,.71*line.xy),du,393u);
    let d=home-vec2f(-27.,0.);
    let radius=sqrt(dot(d,d)+.49);
    let arc=vec3f(d/radius,radius)+.86*broad+.54*drift+.23*rill;
    let ridge=sand_relief(vec2f(1.82*arc.z,.37*line.z),mat2x2f(1.82*arc.xy,.37*line.xy),du,2227u);
    let lip=arc+.14*ridge;
    let curl=sand_relief(vec2f(4.2*lip.z,1.12*wind.z),mat2x2f(4.2*lip.xy,1.12*wind.xy),du,1491u);
    let grains=mat2x2f(8.74,5.61,-5.61,8.74);
    let grit=sand_relief(transpose(grains)*home,grains,du,4177u);

    // Only a cut reveals the buried beds. At 24 fps the face moves
    // half a 12 Hz height increment between exposures.
    let cut=smoothstep(.09,1.62,-change.x);
    let falling=smoothstep(.009,.136,-change.y);
    let slip=smoothstep(.006,.26,distance(home,p.xz));
    let disturbed=max(slip,smoothstep(.013,.23,abs(change.x)));
    let roll=max(falling,disturbed);
    let front=max(falling,.44*slip)*(.38+.61*smoothstep(-.36,.37,rill.z+.58*trickle.z+.27*threads.z));
    let layer=p.y+.12*p.x+.053*p.z+.75*sand_band(vec3f(p.xz*.16,3.1),.16,fp);
    let span=max(fp,.5*abs(change.y));
    let bed=sand_band(vec3f(.213*p.x,1.24*layer,.13*p.z),1.76,span);
    let seam=sand_band(vec3f(.52*p.z,3.38*layer+.76*bed,.37*p.x),6.94,span);
    let base={{BANK_COLOUR}}(change.x)*(1.+cut*(.26*bed+.15*seam));
    let loose=mix(base,vec3f(.668,.371,.169),front*(1.-.43*cut));
    let pull=rest_differential(n,along,dp,du);
    let tangent=normalize(along-n*dot(n,along));
    let side=cross(tangent,n);
    let area=determinant(pull)/max(.12,n.y);
    let intact=smoothstep(.16,.68,area)*(1.-smoothstep(1.8,3.,area));
    let gain=wind_detail().x*intact*(1.-roll)*(1.-smoothstep(.39,.76,abs(n.x)));
    var waves=vec3f(0.);
    var missing=0.;
    if gain>0. {
        let bend=sand_relief(vec2f(.41*down.z,.64*across.z),
            mat2x2f(.41*x,.64*z),du,6197u);
        let u=down+.48*drift-.18*broad+.102*rill+.286*bend;
        let w=across+.60*drift+.24*broad-.102*rill-.115*bend;
        let cue=.53+.83*broad.z-.72*drift.z+.28*bend.z;
        let t=saturate(cue);
        let angle=1.5707963*t*t*(3.-2.*t);
        let ca=cos(angle);
        let sa=sin(angle);
        var a=vec4f(0.);
        var b=vec4f(0.);
        if t<1. {a=wind_patch(9.68*u+3.51*w,.93*u,.42*w,du,6147u)*vec4f(.042,.042,.042,.042*.042);}
        if t>0. {b=wind_patch(15.97*u-.82*w,1.31*u,.66*w,du,7219u)*vec4f(.025,.025,.025,.025*.025);}
        let chain=9.424778*t*(1.-t);
        let join=chain*(ca*b.z-sa*a.z)*(.83*broad.xy-.72*drift.xy+.28*bend.xy);
        waves=gain*(ca*a.xyz+sa*b.xyz+vec3f(join,0.));
        missing=gain*gain*(ca*ca*a.w+sa*sa*b.w);
    }
    let ribs=mix(.008*rib,.028*ridge+.013*curl,roll)+waves;
    // Wind sorts the resting surface into overlapping tongues of
    // coarse sand. When that cover starts to slide, shear connects
    // the tongues into downhill flutes. Follow material metres even
    // as the top of the slope folds under the rim.
    let sorted=smoothstep(-.28,.36,.62*drift.z-.43*broad.z+rill.z);
    let sweep=.82+.79*sorted;
    let grain=(.55+.52*sorted+.39*front)*mix(.32,1.,intact);
    let fold=.132*drift+.112*broad;
    // Graded ribs interrupt one another at every scale. Crest and
    // avalanche are competing histories, not two crossed gratings.
    let tongue=channel+.83*broad-.46*drift;
    let branch=sand_relief(vec2f(.74*wind.z,1.34*tongue.z),mat2x2f(.74*wind.xy,1.34*tongue.xy),du,5443u);
    let strand=wind+.33*branch;
    let fracture=sand_relief(vec2f(2.41*strand.z,3.38*tongue.z),mat2x2f(2.41*strand.xy,3.38*tongue.xy),du,5519u);
    let slip_height=.054*rill+.017*trickle+.009*threads+.066*branch+.031*fracture;
    let resting=.64*fold+.019*branch+.014*fracture+.012*rill+.005*trickle;
    let relief=sweep*ribs+mix(resting,grain*slip_height+.79*fold,roll)
        +(.0032+.0041*roll)*grit;
    var mobile=loose;
    let flow={{CONTACT_SILT}}().w;
    if flow>0. && roll>0. {
        // Slip reveals a fresher stratum in streaks. Both fields use
        // the measured cover's rest map and its projected footprint.
        // No motion from a clock, and no paint aligned to the screen.
        let washed=line+.098*branch+.029*trickle;
        let braid=sand_relief(vec2f(.41*strand.z,4.32*washed.z),
                              mat2x2f(.41*strand.xy,4.32*washed.xy),du,4079u);
        let stripping=saturate(.72*front+.34*slip+.28*cut)*flow;
        let lane=smoothstep(-.28,.46,rill.z+.52*trickle.z+.37*braid.z);
        let exposed=mix(loose*vec3f(.76,.68,.61),vec3f(.713,.429,.197),lane);
        mobile=mix(loose,exposed,stripping);
    }
    let sand=mobile*(1.+.096*broad.z+.084*drift.z+.36*relief.z+(.011+.024*roll)*threads.z+(.043+.033*roll)*grit.z);
    let transfer=transport();
    let strength=transfer.x*{{MINERAL_LIGHT}}();
    var mineral=sand;
    var g=relief.xy;
    if strength>0. {
        // A scarp exposes less iron-rich material under the crust.
        // Advect the mineral patches with the sand. Each frequency
        // knows the full post-warp footprint, including the screen tilt.
        let u=down+.22*drift+.047*branch;
        let w=across+.37*broad+.061*rill;
        let grains=sand_relief(vec2f(4.43*u.z,6.28*w.z),mat2x2f(4.43*u.xy,6.28*w.xy),du,3949u);
        let mica=sand_relief(vec2f(13.66*w.z,9.41*u.z),mat2x2f(13.66*w.xy,9.41*u.xy),du,7387u);
        let rock=strength*(.62+.38*intact)*(.63+.85*sorted);
        let tone=.19*grains.z+.27*mica.z+.091*grit.z;
        mineral*=1.+.83*rock*tone*vec3f(.84,1.,1.14);
        g+=rock*(.014*grains.xy+.0068*mica.xy);
    }
    let tilt=transpose(pull)*g;
    // Keep unusually compressed charts from inverting the bed.
    // An eroding scarp keeps its own fines at oblique incidence.
    let steep=smoothstep(.48,.82,1.-n.y)*cut;
    let loose_slope=tilt*inverseSqrt(1.+dot(tilt,tilt)/.49);
    var normal=normalize(n-tangent*loose_slope.x-side*loose_slope.y);
    if steep>0. {
        let w=vec2f(p.z,p.x)-vec2f(0.,-27.);
        let face=vec2f(w.y+.364*w.x,layer);
        let screen=mat2x2f(vec2f(dp[0].x+.364*dp[0].z,dot(dp[0],vec3f(.12,1.,.053))),
            vec2f(dp[1].x+.364*dp[1].z,dot(dp[1],vec3f(.12,1.,.053))));
        let scar=sand_relief(face*vec2f(2.06,1.11),mat2x2f(2.06,0.,0.,1.11),screen,321u);
        let wear=sand_relief(face*vec2f(6.2,2.7),mat2x2f(6.2,0.,0.,2.7),screen,322u);
        let clast=.16*scar.xy+.052*wear.xy;
        let raw=vec3f(clast.x,0.,.364*clast.x)+clast.y*vec3f(.12,1.,.053);
        normal=normalize(normal-steep*(raw-n*dot(n,raw)));
    }
    let sky=vec3f(.456,.285,.191)*(.83+.17*normal.y);
    let rough=clamp(.62+.105*roll+1.85*missing,.55,.88);
    var irradiance=sky*dome.w+dome.rgb;
    if strength>0. {
        let lightmap=arrival.field;
        let first=lightmap.ground.rgb+lightmap.body.rgb;
        let incoming=lightmap.sky.rgb+first*saturate(transfer.w);
        let ratio=incoming/max(vec3f(.0001),lightmap.sky.rgb+first);
        let tilt=normal-n*dot(n,normal);
        let shift=arrival.gradient*tilt*ratio;
        let corrected=incoming+.74*clamp(shift,-.69*incoming,.95*incoming);
        // Sky RGB has already integrated the opening. The second
        // bounce has no samples in the angular derivative.
        irradiance=mix(irradiance,corrected+lightmap.second.rgb*saturate(transfer.w-1.),strength);
    }
    let faces=strength*mix(.078,.255,sorted)*(.81+.19*intact)*(1.-.35*front);
    return dry_sand(clamp(mineral,vec3f(.025),vec3f(.91)),rough,normal,tangent,v,light,
                    irradiance,home,du,faces);
}
fn desert(p:vec3f,n:vec3f,v:vec3f,light:f32,fp:f32,uv:vec4f,
          along:vec3f,dp:mat2x3f,du:mat2x2f,dome:vec4f,arrival:IncidentLight)->vec3f {
    let amount={{DUST_CONTROLS}}().z;
    var fresh=vec3f(0.);
    if amount>0. {
        fresh=slip_face_colour(p,n,v,light,fp,uv,along,dp,du,dome,arrival);
        if amount>=1. {return fresh;}
    }
    let change=uv.zw;
    let l=key();
    let ripples=.5+.5*sin(19.*p.z+3.8*p.x+8.*grain3(.42*p)+1.5*grain3(1.07*p));
    let bank=.5+.5*grain3(p*.2);
    let lee=smoothstep(.5,.94,n.y);
    let wind=(1.-smoothstep(.045,.25,fp))*.17*lee*(ripples-.5)*select(1.,0.,wind_detail().z>.5);
    let local=length(p.xz);
    // Only the original upright pose has a permanent hole at the origin.
    let shade=select(mix(.41,1.,smoothstep(7.,20.,local)),1.,leaping());
    // A newly cut face has no old wind ripples. Deeper sand catches
    // less gold and the moving surface exposes thin darker beds.
    let cut=smoothstep(.06,2.4,-change.x);
    let mobile=smoothstep(.012,.18,abs(change.y));
    let new_grains=smoothstep(.025,.39,abs(change.x));
    let strata=sin(7.1*p.y+.36*p.z+.22*p.x+.44*grain3(p*.88));
    let under=mix(vec3f(.64,.32,.13),vec3f(.398,.149,.052)*(.93+.09*strata),cut);
    let sand=under*(bank+wind*(1.-new_grains)+.09*grain3(p*7.)+.045*mobile);
    let forward=pow(saturate(1.-dot(v,n)),4.);
    let key_light=vec3f(2.85,2.29,1.52)*max(0.,dot(n,l))*light;
    let dust=vec3f(.39,.245,.16)*(.8+.2*n.y)+vec3f(.072,.032,.01)*bank+vec3f(.09,.065,.032)*forward;
    let slope=.75+.25*dot(n,normalize(vec3f(.48,.8,.4)));
    let original=sand*(dust+key_light)*shade*slope;
    if amount<=0. {return original;}
    return mix(original,fresh,amount);
}
fn bright_seam(x:f32,w:f32,p:f32)->f32 {
    let width=sqrt(w*w+p*p/6.);
    let d=x/width;
    return w*exp(-d*d)/width;
}
{{FURROW}}
{{HIDE}}
struct Patina { finish:Tissue, through:vec3f, film:f32 }
fn mantle_finish(under:Tissue,map:SkinMap,n:vec3f,along:vec3f,front:vec2f,
                 inner:f32,lip:f32,depth:f32,amount:f32,seed:u32)->Patina {
    let k=continuum_hash(seed^0x53414c54u);
    let q=map.chart;
    let stock=mantle_grain(q,vec2i(11,7),k);
    let bend=mantle_grain(q,vec2i(37,21),k+1u);
    // Long draw in the direction of passage through the sand. Carry
    // both shears into the slope and the conservative filter width.
    let u=q+vec2f(.19*q.y+.92*stock.z+.17*bend.z,.64*stock.z-.23*bend.z);
    let j=transpose(mat2x2f(vec2f(1.,.19)+.92*stock.xy+.17*bend.xy,
                          vec2f(0.,1.)+.64*stock.xy-.23*bend.xy));
    let pull=transpose(j*map.inv);
    let fp=map.pitch*continuum_major_axis(dot(j[0],j[0]),dot(j[0],j[1]),dot(j[1],j[1]));
    let plate=mantle_grain(u,vec2i(23,57),k+3u);
    let draw=mantle_grain(u,vec2i(116,31),k+5u);
    let coarse=continuum_band_gain(fp,1.6,4.8);
    let medium=continuum_band_gain(fp,6.,14.);
    let fine=continuum_band_gain(fp,22.,41.);
    var chip=vec3f(0.);
    var thread=vec3f(0.);
    if medium>0. {chip=mantle_grain(u,vec2i(394,267),k+7u);}
    if fine>0. {thread=mantle_grain(u,vec2i(1207,193),k+11u);}
    let scale=saturate(inner+lip);
    let dry=1.-scale;
    // The leading face of each growth step sheds a 65 mm skin. Change
    // the exposure along the step, leaving continuous unbroken patches
    // between clusters of new fractures. The dark seam is on the bed
    // side of the cut, the burnished margin on the opposite side.
    let exposure=smoothstep(-.19,.32,stock.z+.62*bend.z+.34*front.x-.22*front.y);
    let fracture=coarse*(plate+.54*draw)+medium*.32*chip;
    let cut=fracture.z+.34*front.x+.21*bend.z-.23;
    let width=sqrt(.0081+.19*fp*fp*dot(fracture.xy,fracture.xy));
    let flake=exposure*coarse;
    let bed=flake*smoothstep(-width,width,cut);
    let edge=flake*bright_seam(cut+.071,.079,fp*length(fracture.xy));
    let seam=flake*bright_seam(cut-.087,.062,fp*length(fracture.xy));
    let slope=-.065*.75*flake*max(0.,1.-(cut/width)*(cut/width))/width;
    let polish=saturate(.71*edge+.56*front.x*exposure+.24*bed);
    let clay=under.base*vec3f(1.09,1.32,1.53)*(1.+.68*stock.z+.29*bend.z);
    let salt=vec3f(.49,.258,.137)*(1.+.37*plate.z*coarse+.58*medium*chip.z);
    let horn=mix(clay,salt,.58*bed+.41*edge)*(1.-.59*seam)*(1.-.38*front.y);

    // Under the rim the same drawn bundles are translucent. Small
    // vessels end as the parent bundle passes under a thicker fold.
    let stem=coarse*bright_seam(draw.z,.052,fp*length(draw.xy));
    let fork=medium*bright_seam(draw.z+.46*chip.z,.041,fp*length(draw.xy+.46*chip.xy));
    // A blood vessel follows the long pull. Suppress closed contour
    // ends across a stretched pad, retaining the darker root at depth.
    let stretched={{PATINA}}().z*inner*(1.-smoothstep(5.,13.,depth));
    let alignment=abs(draw.x)*inverseSqrt(.04+dot(draw.xy,draw.xy));
    let blood=saturate((.78*stem+.57*fork)*smoothstep(-.21,.25,bend.z+.32*plate.z))
              *(1.-stretched*(.89-.25*alignment));
    let thin=saturate(.72+.69*stock.z-.45*bend.z+.35*lip-.46*bed)
             *(1.-smoothstep(3.8,10.5,depth));
    var water=scale*saturate(lining_finish().w*finish_settings().y)
             *saturate(.18+.62*lip+.52*thin-.51*draw.z*coarse-.37*blood);
    let worn={{LIP_WEAR}}()*lip;
    let shelter=smoothstep(-.13,.30,-bend.z+.58*plate.z+.44*draw.z);
    water*=mix(1.,.17+.83*shelter,worn);
    let blush=mix(under.base,vec3f(.51,.117,.099),.27*thin+.21*lip);
    let living=blush*exp(-blood*vec3f(.49,1.07,.71))*(1.+.32*draw.z*coarse);
    let colour=mix(horn,living,scale)*(1.+(.16+.19*exposure)*fine*thread.z);
    // Alter only the light that crossed the wall. Thick tongues and
    // unlit gaps retain their shadow even next to a glassy wet fold.
    let through=mix(vec3f(1.),mix(vec3f(1.11,1.51,2.85),vec3f(1.,.97,.89),{{LIP_WEAR}}()),thin)
                *exp(-vec3f(.84,1.67,1.18)*blood);
    let t=normalize(along-n*dot(n,along));
    let b=cross(t,n);
    let prior=-vec2f(dot(under.n,t),dot(under.n,b))/max(.2,dot(n,under.n));
    let grip=(.19+.81*exposure)*dry+.38*scale;
    let relief=.082*coarse*draw.xy+.036*medium*chip.xy+.009*fine*thread.xy;
    let g=prior*(1.-amount*(.44*water+.27*dry*polish))
          +amount*pull*(dry*slope*fracture.xy+grip*relief);
    // A cubic cell with uniform heights has derivative variance 26/175
    // in each lattice axis. Fold only the newly rejected slope power
    // into the already filtered Continuum substrate.
    let lost=1.-vec3f(coarse,medium,fine)*vec3f(coarse,medium,fine);
    let variance=vec2f(dot(lost,vec3f(.194,.289,.221)*vec3f(.194,.289,.221)),
                       dot(lost,vec3f(.052,.196,.035)*vec3f(.052,.196,.035)));
    let power=(26./175.)*dot(variance,vec2f(dot(pull[0],pull[0]),dot(pull[1],pull[1])));
    let dry_rough=clamp(.47*under.rough+.336+.11*bed+.087*seam-.218*polish,.29,.86);
    let rough=mix(mix(dry_rough,under.rough,scale),.183,water);
    // The dry rim retains unresolved cuticle slopes even if the
    // water in a neighbouring fold has smoothed the coarse normal.
    let lip_wear=worn*(1.-water)*(.6+.4*(1.-shelter));
    let spread=continuum_fold_residual_variance(mix(under.rough,rough,amount),
        power*grip*grip*amount*amount+.026*lip_wear*amount*amount);
    let skin=Tissue(saturate(mix(under.base,colour,amount)),normalize(n-g.x*t-g.y*b),
                    min(1.,spread),max(under.moisture,amount*water));
    return Patina(skin,mix(vec3f(1.),through,amount*scale),amount*water);
}
// Put the first line on the moving return of the outer lip. Its metric
// is half the distance between the lips, which varies under compression.
fn rim_line(f:Fragment,drow:f32,width:f32,offset:f32)->f32 {
    if f.row<400. || f.row>416. {return 0.;}
    let x=240.*fract(f.uv.x/6.28318530718);
    let i=400u*241u+min(u32(x),239u);
    let a=mix(Shell[i].pos.xyz,Shell[i+1u].pos.xyz,fract(x));
    let b=mix(Shell[i+3856u].pos.xyz,Shell[i+3857u].pos.xyz,fract(x));
    let pitch=.09817477*distance(a,b);
    return bright_seam((f.row-408.)*pitch+offset,width,drow*pitch);
}
{{BAND}}
// The dark side of the pad absorbs the outgoing volume path. A glint
// on its wet surface has not travelled through this layer.
fn pad_transmission(q:f32,depth:f32,settings:vec4f)->vec3f {
    let h=depth-settings.w;
    let x=16.*sin(.5*(q-(settings.z+.28*h)/8.));
    let ellipse=vec2f(x/settings.y,h/3.2);
    let gate=smoothstep(.01,.44,cos(q))*smoothstep(.19,1.69,depth);
    let stops=gate*min(settings.x,dot(ellipse,ellipse));
    return exp2(-stops*vec3f(1.,1.21,1.46));
}
{{SAILCLOTH}}
{{RIG_LIGHT}}
{{MARKS}}
{{ENGRAVE}}
@fragment fn shade(f:Fragment,@builtin(front_facing) front:bool)->@location(0) vec4f {
    let c=camera();
    let p=f.pos.xyz;
    let view=normalize(camera_origin(c)-p);
    // Smooth normals can disagree with the triangle at a grazing angle.
    // Facing them towards the eye put ink-black dots on the dune crests.
    let outward=normalize(f.normal);
    let n=select(outward,faceForward(outward,-view,outward),f.pos.w>3.5);
    let dp=mat2x3f(dpdx(p),dpdy(p));
    let cover_dp=mat2x2f(dpdx(f.uv.xy),dpdy(f.uv.xy));
    let fp=max(length(dp[0]),length(dp[1]));
    let dh=fwidth(f.uv.z);
    let drow=fwidth(f.row);
    let da=fwidth(f.uv.x);
    if f.start==150721u && f.grit.x<0. {discard;}
    if channel_id()>=81. && channel_id()<=86. {return engrave(f,c,n,view,front);}
    if f.start>=209162u {return shade_skiff(f,p,n,view,fp);}
    if channel_id()==80. {
        let colour=select(vec3f(.28,.187,.143),vec3f(.116,.121,.156),f.start==150721u);
        return vec4f(colour*(.53+.47*max(0.,dot(n,key()))),1);
    }
    if channel_id()==69. {
        let offset=select(0.,f.uv.w,f.start==0u && f.row<257.);
        let muscle=select(vec3f(.158,.74,1.),vec3f(1.,.423,.092),offset>=0.);
        let ink=.24+.76*abs(dot(n,normalize(vec3f(.15,.75,.61))));
        let body=mix(vec3f(.055,.044,.041),vec3f(.24,.18,.126),smoothstep(-.26,.21,p.y));
        return vec4f(ink*mix(body,muscle,1.-exp(-3.1*abs(offset))),1.);
    }
    if channel_id()==68. {
        if f.start>=200322u {return vec4f(0,0,0,1);}
        if f.start==150721u {return vec4f(1,1,0,1);}
        if f.start>=139057u {return vec4f(0,0,1,1);}
        return select(vec4f(1,0,0,1),vec4f(0,1,0,1),f.pos.w<0.);
    }
    if channel_id()==74. {
        // Each eye ray ends at the skin. Read the bank vertically
        // above that point, even when the dune hides a second bend.
        let lift=p.y-triangle_height(p.xz);
        let light=normalize(vec3f(.456,.74,.482));
        let rim=pow(1.-saturate(abs(dot(view,n))),3.);
        let tone=.18+.64*saturate(dot(n,light))+.16*rim;
        let exposed=vec3f(1.,.58,.309);
        let buried=vec3f(.297,.533,.702);
        let smooth_m=clamp(fp,.035,.42);
        let contour=5.*abs(fract(lift*.2+.5)-.5);
        let hatch=1.-smoothstep(.014,.039+smooth_m,contour);
        let zero=1.-smoothstep(.072,.18+smooth_m,abs(lift));
        let pigment=select(buried,exposed,lift>0.);
        let edge=select(.096,.024,lift>0.);
        return vec4f(mix(pigment*(tone+edge*hatch),vec3f(1.,.863,.524),zero),1.);
    }
    if channel_id()>=61. && channel_id()<89. && f.start!=0u {return vec4f(0.,0.,0.,1.);}
    // Keep the enamel diagnostics local to the four tooth passes.
    if channel_id()>=93. && f.start!=0u {return vec4f(0.,0.,0.,1.);}
    if channel_id()>=89. && channel_id()<=92. && (f.start<139057u || f.start>=150721u) {return vec4f(0.,0.,0.,1.);}
    if channel_id()==73. {
        let station=band_station(f.uv.y,select(-12.,event_time(),stage_settings().x>.5));
        let amount=1.-station.y;
        let tone=select(vec3f(.18,.68,1.),vec3f(1.,.295,.061),amount>0.);
        let level=.28+.72*abs(dot(n,normalize(vec3f(.39,.76,.51))));
        let tissue=mix(vec3f(.209,.174,.137),tone,saturate(4.*abs(amount)));
        return vec4f(level*tissue*mix(.292,1.,smoothstep(-.5,.38,p.y)),1.);
    }
    if channel_id()==34. {
        if f.start<139057u || f.start>=150721u {return vec4f(vec3f(.026+.019*n.y),1.);}
        let row=(f.start-139057u)/3888u;
        return vec4f(array(vec3f(1,0,0),vec3f(0,1,0),vec3f(0,0,1))[row],1.);
    }
    if channel_id()==19. {
        let lift=f.uv.z;
        let amount=1.-exp(-1.26*abs(lift));
        let pigment=select(vec3f(.039,.242,.32),vec3f(.986,.34,.065),lift>0.);
        let step_m=abs(fract(lift*2.+.5)-.5);
        let line=1.-smoothstep(.014,.014+min(.37,2.*dh),step_m);
        let paint=mix(vec3f(.139,.115,.105),pigment,amount);
        return vec4f(paint*(.82+.18*n.y)+.35*line*amount,1);
    }
    if f.pos.w>3.5 {
        let vis=visibility(p,n)*high_beam(p);
        let speed=event_time()-.85*f.uv.y;
        let clumps=grain3(vec3f(2.5*cos(f.uv.x),2.5*sin(f.uv.x),19.*speed+11.*f.uv.z));
        let sand_grain=rnd(u32(f.clip.x)*971u+u32(f.clip.y));
        let broken=(.27+.44*clumps+.35*saturate(dot(n,view)))*(1.-.89*cloud_settings().x);
        if sand_grain>broken*smoothstep(4.,93.,f.uv.w) {discard;}
        let falling=.34+.36*clumps+.58*sand_grain;
        let light=.34+.73*saturate(dot(n,key()))*(.42+.58*vis);
        let cover=mix(1.,.08,smoothstep(.35,.84,f.uv.y));
        return vec4f(vec3f(.75,.39,.18)*falling*cover*light,1.);
    }
    let attenuation=mix(1.,light_at(p).z,cloud_settings().x)*high_beam(p);
    let tracing=transport();
    var lit:SurfaceLight;
    var light_gradient=mat3x3f();
    if tracing.x>0. {
        let sample_light=surface_field(f);
        lit=sample_light.field;
        light_gradient=sample_light.gradient;
        switch u32(round(channel_id())){
            case 23u:{return vec4f(vec3f(lit.ground.w),1.);}
            case 24u:{return vec4f(3.*lit.sky.rgb,1.);}
            case 25u:{return vec4f(1.1*lit.ground.rgb,1.);}
            case 26u:{return vec4f(4.*lit.body.rgb,1.);}
            case 27u:{return vec4f(7.*lit.second.rgb,1.);}
            case 28u:{return vec4f(2.*lit.through.rgb,1.);}
            case 29u:{return vec4f(vec3f(lit.sky.w),1.);}
            case 30u:{return vec4f(vec3f(.86,.69,.55)*lit.through.w*.236,1.);}
            default:{}
        }
    }
    if f.pos.w>2. && channel_id()==18. {
        let raking=max(0.,dot(n,key()))*ground_shadow(p,n);
        return vec4f(vec3f(.59,.51,.42)*(.19+.84*raking),1);
    }
    if f.pos.w>2. {
        let rig=studio_settings();
        if rig.x>0. {
            let sand=Tissue(vec3f(.64,.32,.13)*(.89+.23*grain3(7.*p)),n,.76,0.);
            return in_studio(p,c,view,dp,sand,rig,channel_id());
        }
        let fraction=saturate(lit.ground.w/max(.012,lit.body.w));
        var sun=fraction;
        if tracing.x<1. {sun=mix(ground_shadow(p,n)*attenuation,fraction,tracing.x);}
        let indirect=(lit.ground.rgb+lit.body.rgb)*saturate(tracing.w)
            +lit.second.rgb*saturate(tracing.w-1.);
        let dome=mix(vec4f(0.,0.,0.,1.),vec4f(indirect,saturate(lit.sky.w)),tracing.x);
        let ground=desert(p,n,view,sun,fp,f.uv,f.tangent,dp,cover_dp,dome,IncidentLight(lit,light_gradient));
        // The moving material already carries its own ripple phase.
        // A second world-locked train would leave a stationary grid.
        let transported={{DUST_CONTROLS}}().z;
        var surface=ground;
        if transported<1. {
            surface=mix(dunes(p,n,view,dp,ground,sun,f.uv.zw),ground,transported);
        }
        return vec4f(runner_marks(p,fp,surface),1);
    }
    let vis=visibility(p,n)*attenuation;
    let inner=smoothstep(.25,.95,-f.pos.w);
    let tooth=step(1.5,-f.pos.w);
    let lip=(1.-smoothstep(.04,1.26,f.uv.z))*(1.-tooth);
    let depth=max(0.,f.uv.z);
    let occlusion=mix(1.,.005,smoothstep(.6,10.8,depth)*inner);
    let l=key();
    let vn=saturate(dot(n,view));
    let ch=channel_id();
    if ch==1. || ch==18. {
        let light=.07+.13*(.5+.5*n.y)+.77*max(0.,dot(n,l))*vis;
        return vec4f(vec3f(.71,.63,.55)*light*occlusion+.035*pow(1.-vn,3.),1);
    }
    let control=finish_settings();
    let style=profiles();
    let shape=structure();
    let a=f.uv.x;
    let s=f.uv.y;
    let bearing=a-valve_settings().z;
    let pad_filter=pad_transmission(bearing,depth,{{PAD}}());
    if ch==75. {return vec4f(inner*pad_filter,1.);}
    if ch==76. {
        let uv=vec2f(cos(bearing),sin(bearing));
        return vec4f(inner*vec3f(.5+.5*uv,depth/24.),1.);
    }
    let rest=vec3f(cos(a)*8.,sin(a)*8.,s);
    let folds=rugae(a,s,depth,valve_settings().z);
    let flap=crescent(a,s,depth,valve_settings().z);
    let hood=hood_settings();
    let brim=hood_at(a,s,depth,valve_settings().z,hood);
    let sleeve=inner*(1.-tooth);
    let covered=sleeve*hood.y*(brim.back+.48*brim.shade);
    let scratched=sleeve*hood.w*brim.cut;
    let bead=sleeve*hood.y*brim.edge;
    if ch==54. {
        return vec4f(sleeve*saturate(cos(a-valve_settings().z)),sleeve*depth*.05,saturate(covered),1.);
    }
    if ch==55. {
        return vec4f(covered,bead,scratched,1.);
    }
    let chamber=shape.z*smoothstep(.16,.81,valve_settings().x);
    let arch=saturate(style.y);
    let wound=scar(a,s)*style.w*exp(-.5*depth);
    let flute=grain3(rest*vec3f(.8,.8,.32));
    let rub=grain3(rest*vec3f(2.2,2.2,1.6));
    let wear=smoothstep(.57,.98,f.uv.w+.23*(rub-.5))*(1.-inner)+.73*tooth;
    let soot=(1.-smoothstep(.015,.23,f.uv.w))*(1.-inner)*(1.-lip)*(1.-smoothstep(-2.,7.,s));
    let wax=mix(clamp((.86*inner+.42*lip)*control.y,0.,1.),.78,tooth);
    let fleck=grain3(rest*vec3f(4.6,4.6,1.3));
    let worn=smoothstep(.6,.88,.62*flute+.38*rub);
    let flush=smoothstep(-7.,4.,s);
    let dry=mix(vec3f(.136,.074,.045),vec3f(.391,.171,.062),.41*wear+.23*flute+.32*worn);
    let hide=mix(dry,vec3f(.37,.071,.022),.44*flush)*(1.-.18*saturate(style.z)*soot);
    let rake=.66+.34*flute+.24*fleck-.32*soot;
    let inset=depth-1.69-.23*sin(5.*a)-.06*cos(17.*a);
    let grip=exp(-inset*inset*5.4);
    let fold_phase=4.6*s+.9*sin(3.*a)+1.36*(rub-.5)+.41*sin(12.*a+.34*s);
    let fold=.5+.5*cos(fold_phase);
    let wrinkle=.5+.5*sin(27.*a+1.27*s+2.*flute);
    let furrow=smoothstep(.68,.99,.5+.5*sin(2.1*fold_phase+1.1*wrinkle+fleck));
    let base_gum=mix(vec3f(.20,.029,.016),vec3f(.53,.091,.027),.51*fold+.28*rub+.15*wrinkle);
    let organ=.26*folds.pad+.25*folds.ridge+.21*flute+.19*rub+.08*wrinkle;
    let deep_gum=mix(vec3f(.088,.016,.015),vec3f(.48,.069,.029),organ)*(1.-.42*folds.sulcus);
    let gum=mix(base_gum,deep_gum,arch);
    let blush=mix(vec3f(.51,.146,.055),vec3f(.31,.048,.024),saturate(.35*arch+.66*wound));
    let flesh=mix(mix(hide,gum,inner),blush,lip);
    let hard=mix(vec3f(.36,.16,.066),vec3f(.56,.31,.13),f.uv.w);
    let profile=dentition();
    let embedded=select(0.,tooth,profile.x>=0.);
    let calcium=profile.w*smoothstep(.04,.89,f.uv.w);
    let mineral=mix(hard,mix(gum,hard,calcium),embedded);
    let trough=inner*chamber*(.57*flap.groove+.32*flap.cuts);
    let faience=mix(flesh,mineral,tooth)*rake;
    let untreated=faience*(1.-saturate(trough))*(1.-.22*soot*saturate(shape.w));
    let hood_color=vec3f(.124,.041,.019)*(.71+.52*flute-.41*brim.seam);
    let shell_color=mix(untreated,hood_color,saturate(.87*covered));
    let horn=vec3f(.53,.168,.046)*(.61+.37*rub+.23*wrinkle);
    let pigment=mix(shell_color,horn,saturate(bead*.73))*(1.-saturate(.69*scratched));
    let map=skin_map(f,c,n,view);
    let chart=map.chart;
    let inv=map.inv;
    let foot=map.pitch;
    if ch==39. {return chart_ramp(chart);}
    if ch==40. {
        let roll=.66*acos(clamp(f.pos.w,-1.,1.));
        return chart_ramp(vec2f(f.uv.x*(48.*1.024/6.2831853),f.uv.y+roll));
    }
    if ch==41. {return chart_meter(chart);}
    if ch==42. {
        // The grazing crown measured 8.68 mm / pixel, beyond the old
        // two-byte chart. Keep 0.1 micrometre resolution in three bytes.
        let code=min(16777215u,u32(round(foot*10000000.)));
        return vec4f(vec3f(vec3u(code,code>>8u,code>>16u)&vec3u(255u))/255.,1.);
    }
    if ch==43. {
        let k=clamp(log2(max(.00001,foot)/.0001),-2.,9.);
        return vec4f(.08+.88*saturate(k/7.),.12+.71*map.minor/max(foot,1.e-10),.03+.73*saturate(1.-k/4.),1.);
    }
    // Same rounded input as donors(). The published bank is the read
    // dependency, freeing slot four for blockers on the posed mesh.
    let key_seed=u32(floor(control.z+.5));
    let seed=select(continuum_hash(key_seed^f.start),key_seed,f.start==0u);
    let patina={{PATINA}}().x*control.x*(1.-tooth);
    let substrate=tissue_finish(chart,foot,n,f.tangent,inv,wax,wear,pigment,control.x*(1.-.53*tooth),seed);
    var skin=substrate;
    var growth=vec2f(0.);
    var marks=vec3f(0.);
    let shell=cuticle_settings();
    let band_area=(1.-smoothstep(-2.6,.02,s))*select(0.,1.,f.row<400.);
    if shell.x*band_area>0. {
        let rings=growth_front(a,s,shell_rings(),style.z,ring_settings());
        let land=screw_ridge(a,s);
        if patina>0. {
            // Keep the short ledges under the longer winding. Blending
            // their phases would introduce a discontinuity at the seam.
            let crest=.5+.5*cos(rings.y+.54*sin(rings.y+.51));
            let raised=saturate(.57*crest*rings.w+.64*land.w*land.y);
            let root=bright_seam((fract(rings.y/6.2831853)-.5)*rings.z,.128,foot);
            growth=band_area*shell.x*vec2f(raised,root*saturate(rings.w));
        }
        // Different winding numbers. Blend the two finishes in the
        // collar, never their phase, or a whole ring snaps at half weight.
        let annulus=vec2f(rings.y/6.28318530718,rings.z);
        let spiral=vec2f(land.z,{{HELIX}}().y);
        let turn=mix(select(0.,1.,land.w>.5),smoothstep(.35,.65,land.w),patina);
        let strength=shell.x*band_area*control.x;
        var plate=continuum_scute(skin,chart,select(annulus,spiral,turn>=1.),
              foot,n,f.tangent,inv,strength,shell.y,seed);
        if turn>0. && turn<1. {
            let next=continuum_scute(skin,chart,spiral,foot,n,f.tangent,inv,strength,shell.y,seed);
            let u=plate.finish;
            let v=next.finish;
            plate.finish=Tissue(mix(u.base,v.base,turn),normalize(mix(u.n,v.n,turn)),
                                mix(u.rough,v.rough,turn),mix(u.moisture,v.moisture,turn));
            plate.marks=mix(plate.marks,next.marks,turn);
        }
        skin=plate.finish;
        // Sand polishes the high land and collects against its root.
        if land.w>0. {
            let high=smoothstep(.22,.91,land.y);
            let polish=land.w*band_area*control.x;
            let wear_tint=mix(vec3f(.706,.676,.645),vec3f(1.49,1.46,1.35),high);
            skin.base=clamp(skin.base*mix(vec3f(1.),wear_tint,polish),vec3f(0.),vec3f(1.));
            skin.rough=clamp(skin.rough+polish*(.052-.215*high),.11,1.);
        }
        marks=plate.marks;
    }
    if ch==66. {return vec4f(marks,1.);}
    if ch==67. {return vec4f(band_area,inner,lip,1.);}
    var mineral_mask=vec3f(0.);
    let hardness=tooth_finish();
    if tooth>0. && hardness.x>0. {
        let plate=continuum_enamel(substrate,chart-vec2f(.495,0.),vec2f(.99,.88),foot,n,f.tangent,inv,
            hardness.x*control.x,hardness.y,profile.w,seed);
        skin=plate.finish;
        mineral_mask=vec3f(plate.crown,plate.polish,plate.cut);
    }
    if ch==44. {return vec4f(mineral_mask,1.);}
    var seat:Backing;
    var transfer=vec3f(1.);
    var slab_transmission=vec3f(0.);
    let covered_gum=embedded>0. && hardness.z>0.;
    if covered_gum {
        seat=tooth_support(f);
        let k=vec3f(.385,1.49,5.68);
        let g=vec3f(5.7,5.1,3.9)*(.62+.81*calcium);
        let hook=f.pos.w<= -3.;
        let attached=select(1.,1.-smoothstep(.045,.32,f.uv.w),hook);
        // Only the collar has a backing. Once clear of the tissue,
        // light returns through the tapered mineral section alone.
        let thickness=mix(max(0.,-3.-f.pos.w),seat.thickness,attached)*hardness.z;
        var slab:DiffuseLayer;
        var reverse_r:vec3f;
        if hardness.w>0. || ch==89. {
            let id=(f.start-139057u)/81u;
            let phase=tooth_phase(f32(id/48u),f32(id%48u),{{REPLACEMENT}}().w);
            // A tooth can still be partly exposed as age wraps. Fade to
            // the same colour from both sides while it is withdrawing.
            let old=mix(.5,smoothstep(.28,.86,phase.x),phase.y);
            let root=1.-smoothstep(.235,.78,f.uv.w);
            let part=hardness.w*(.075+.52*root+.46*(1.-.45*root)*old);
            if ch==89. {return vec4f(phase.x,part,f32(id)/143.,1.);}
            let coat=two_flux(k,g,thickness*(1.-part));
            let core=two_flux(vec3f(.974,5.7,16.8),vec3f(4.19,2.97,2.21)*(.62+.81*calcium),thickness*part);
            slab=two_flux_over(coat,core);
            reverse_r=two_flux_over(core,coat).reflectance;
        }else{
            slab=two_flux(k,g,thickness);
            reverse_r=slab.reflectance;
        }
        let floor_color=attached*clamp(gum*rake*(1.-saturate(trough)),vec3f(0.),vec3f(.94));
        // The upward field includes repeated returns between the gum
        // and the bottom of the mineral. Count the first crossing once.
        transfer=slab.transmittance/max(vec3f(.0001),1.-floor_color*reverse_r);
        let both=slab.reflectance+floor_color*slab.transmittance*transfer;
        slab_transmission=slab.transmittance;
        transfer*=attached;
        if ch==90. {return vec4f(reverse_r,1.);}
        if ch==91. {return vec4f(floor_color,1.);}
        if ch==92. {return vec4f(both,1.);}
        if ch==57. {return vec4f(seat.thickness*4.,calcium,1.,1.);}
        if ch==58. {return vec4f(slab.reflectance,1.);}
        if ch==59. {return vec4f(slab.transmittance,1.);}
        if ch==60. {return vec4f(transfer,1.);}
        // Retain the micrometre relief from the prism bundles. Near
        // the edge let the layer thin all the way back to the membrane.
        let structure_tint=clamp((skin.base+.044)/(pigment+.044),vec3f(.46),vec3f(1.73));
        let finish=smoothstep(.002,.069,select(seat.thickness,thickness,hook));
        skin.base=saturate(both*mix(vec3f(1.),structure_tint,.38*finish));
        if hook {
            let collar=1.-smoothstep(.08,.361+.08*(flute-.5),f.uv.w);
            skin.base=mix(skin.base,gum*rake,.67*collar);
        }
    }
    if (ch>=57. && ch<=60.) || (ch>=89. && ch<=92.) {return vec4f(0.,0.,0.,1.);}
    let treatment=lining_finish()*control.x;
    var glands=vec3f(0.);
    var liquid=vec3f(0.);
    if tooth==0. && inner+lip>0. && any(treatment>vec4f(0.)) {
        let membrane=continuum_mucosa_filtered(skin,chart,foot,n,f.tangent,inv,inner,lip,treatment,seed,saturate({{SHELL_WEAR}}().z));
        skin=membrane.finish;
        glands=membrane.lobes;
        liquid=membrane.film;
    }
    if ch==45. {return vec4f(glands,1.);}
    if ch==46. {return vec4f(liquid,1.);}
    let pleat={{PLEAT}}();
    let oblique={{OBLIQUE}}();
    let mucosa_base=skin.base;
    // The flexing valve roll changes at every step. Anchor only the
    // phase of the small creases to its original material azimuth.
    if ch==78. || ch==79. {
        if f.row<416. || f.row>=576. {return vec4f(0.,0.,0.,1.);}
        let cell=floor(f.local-vec2f(0.,416.));
        let label=(cell+1.)/255.;
        let code=select(pow((label+.055)/1.055,vec2f(2.4)),label/12.92,label<=vec2f(.04045));
        let uv=material_address(cell+vec2f(.5,416.5),true).xy;
        let unit_map=mat2x2f(1.,0.,0.,1.);
        let tap=branching_pleats(uv,0.,unit_map,rest_valves().z,pleat,{{BREAKS}}(),{{FOLD_PROFILE}}(),seed,oblique);
        if ch==78. {return vec4f(code,.5*tap.trench,1.);}
        let fall=branching_pleats(uv,.48,unit_map,rest_valves().z,pleat,{{BREAKS}}(),{{FOLD_PROFILE}}(),seed,oblique);
        let spread=continuum_fold_residual_variance(.23,fall.lost)-.23;
        return vec4f(.5+.42*tap.slope,spread,1.);
    }
    let pleat_gate=control.x*sleeve*smoothstep(1.3,2.45,depth)*(1.-smoothstep(10.,15.,depth));
    let folded=saturate(pleat.x/.028)*pleat_gate;
    var hollow=0.;
    if folded>0. {
        let relief=branching_pleats(chart,foot,inv,rest_valves().z,pleat,{{BREAKS}}(),{{FOLD_PROFILE}}(),seed,oblique);
        skin=continuum_pleats(skin,n,f.tangent,inv,relief,pleat_gate);
        hollow=relief.trench;
        if ch==77. {return vec4f(pleat_gate*vec3f(.67*hollow,5.*relief.lost,.35+.91*relief.slope.y),1.);}
    }
    if ch==77. {return vec4f(0.,0.,0.,1.);}
    if ch==70. {return vec4f(f.grit.yzw,1.);}
    let before_coat=skin.base;
    var tissue_filter=vec3f(1.);
    if patina>0. {
        let coat=mantle_finish(skin,map,n,f.tangent,growth,inner,lip,depth,patina,seed);
        skin=coat.finish;
        liquid.x=max(liquid.x,coat.film);
        tissue_filter=coat.through;
    }
    let layers={{SHELL_WEAR}}();
    var shelter=0.;
    if layers.z>0. && f.start==0u {
        // Abrasion follows the free edges, fine residue the roots. Filter
        // out individual shields once a pixel spans most of a plate.
        var wear=growth;
        if {{SCUTES}}()>0. && map.chart.y<12.592201 {
            let ridge=scute_profile(map.chart);
            let strength={{SCUTES}}()*(1.-smoothstep(.26,1.48,map.pitch));
            wear=saturate(growth+strength*vec2f(.42*ridge.y+.15*ridge.w,.62*ridge.z));
        }
        let detail=dress_mantle(skin,map,n,f.tangent,view,wear,liquid.x,layers.z,{{PATINA}}().z,seed);
        skin=detail.skin;
        tissue_filter*=detail.filter_rgb;
        liquid.x=detail.film;
        shelter=detail.shelter;
        if ch==93. {return vec4f(detail.marks,1.);}
    }
    if ch==93. {return vec4f(0.,0.,0.,1.);}
    // Raised muscle presses on the painted fan. Colour the substrate
    // before applying the light, leaving the reflected sky untinted.
    let anatomy=saturate(layers.z);
    if anatomy>0. && style.y>1.5 && sleeve>0. {
        let fan=palatal_fan(bearing,s,depth);
        let dye=(style.y-1.5)*anatomy*sleeve;
        let pad=(.14*fan.x+.59*fan.y)*(.72+.4*folds.ridge);
        skin.base=mix(skin.base,vec3f(.52,.086,.039),saturate(dye*pad));
        skin.base*=1.-.38*fan.z*dye;
    }
    var coating=0.;
    var mat=skin;
    var binder=vec3f(0.);
    var particles=vec3f(0.);
    var dose=f.grit.x*(.65+.42*wax);
    var dry_load=f.grit.z;
    let rim_load={{DUST_CONTROLS}}().z*lip*smoothstep(390.,400.,f.row)*(1.-smoothstep(411.,416.,f.row));
    if rim_load>0. && f.start==0u && {{LIFT_DEPTH}}()<=0. {
        // The bed film ends at row 400. The roll turns back at 408, so
        // its crown minus the midpoint of both ends recovers the local
        // direction of advance even where the cleft bends sharply.
        let x=clamp(f.local.x,0.,240.);
        let col=min(u32(x),239u);
        let u=x-f32(col);
        let i=400u*241u+col;
        let j=408u*241u+col;
        let k=416u*241u+col;
        let outer=mix(Shell[i].pos.xyz,Shell[i+1u].pos.xyz,u);
        let tip=mix(Shell[j].pos.xyz,Shell[j+1u].pos.xyz,u);
        let lining=mix(Shell[k].pos.xyz,Shell[k+1u].pos.xyz,u);
        let axis=tip-.5*(outer+lining);
        let advance=axis*inverseSqrt(max(1.e-8,dot(axis,axis)));
        let rising=smoothstep(.07,.38,advance.y);
        let lift=max(0.,p.y-triangle_height(p.xz));
        if rising>0. && lift<13. {
            // At steady ascent the slip under gravity grows with lift².
            // Upper ledges hold longer. Wear stays on the rest chart.
            let up=smoothstep(-.48,.74,n.y);
            let leading=smoothstep(-.24,.81,dot(n,advance));
            let scuff=tissue_field(chart/49.152,vec2i(46,23),seed+2027u).z*(1.-smoothstep(.16,.6,foot));
            let fall=lift/((4.25+3.25*up)*(1.+.42*scuff));
            let held=exp(-fall*fall)*(1.-smoothstep(8.,13.,lift));
            let sand=rim_load*rising*(.46+.2*leading+.17*up)*held;
            dose+=sand;
            // Convert a display dose back to the same thickness
            // unit that turn_film stores before mixing wet fractions.
            let mass=-log(max(.001,1.-sand/max(.001,{{POWDER}}().x)))/9.43;
            dry_load+=mix(sand,mass,{{LIP_WEAR}}());
        }
    }
    if dose>0. {
        if f.grit.y+dry_load>0. {
            let wet=f.grit.y/(f.grit.y+dry_load);
            let clinging=continuum_silt(skin,chart,foot,n,f.tangent,inv,dose,wet,seed);
            coating=clinging.light.x;
            binder=clinging.light;
            particles=clinging.detail;
            mat=clinging.finish;
            liquid.x=mix(liquid.x,binder.y,coating);
        } else {
            coating=crust_mask(chart,foot,dose,seed);
            mat=tissue_crust(skin,chart,foot,n,f.tangent,inv,coating,seed);
        }
    }
    if ch==71. {return vec4f(binder,1.);}
    if ch==72. {return vec4f(particles*vec3f(1.,6.,1.),1.);}
    let N=mat.n;
    switch u32(ch) {
        case 2u:{return vec4f(mat.base,1);}
        case 3u:{return vec4f(.5+.5*N,1);}
        case 4u:{return vec4f(vec3f(mat.rough),1);}
        default:{}
    }
    let rig=studio_settings();
    if rig.x>0. && (ch==0. || ch>=35.) {return in_studio(p,c,view,dp,mat,rig,ch);}
    let refl=transpose(continuum_surface_frame(N));
    let nl=dot(N,l);
    let spec=continuum_smooth_ggx_lobe(refl*view,refl*l,mat.rough,vec3f(.032));
    // The measured film below already debits reflected energy. Apply
    // the full Smith GGX energy balance only to the uncoated response.
    var direct_change=vec3f(0.);
    if patina>0. {
        let f0=vec3f(mix(.041,.021,liquid.x));
        let balanced=3.14159265*continuum_fast_far_brdf(refl*view,refl*l,mat.base,mat.rough,f0);
        direct_change=patina*(balanced-mat.base-1.8*spec);
    }
    let wrap=smoothstep(-.28,.44,nl);
    let grazing=pow(1.-vn,3.);
    let sky=vec3f(.088,.099,.102)*(.6+.4*N.y);
    let bounce=vec3f(.118,.041,.014)*(.5-.5*N.y);
    let keylight=vec3f(2.97,2.23,1.51)*vis*max(0.,nl);
    // Broad wrap from the illuminated far valve, plus the thin rolled edge.
    let thin=exp(-depth*.31);
    let ear=pow(saturate(.5+.5*cos(a+2.22+.07*(flute-.5))),7.);
    let bounce_side=saturate(dot(l,normalize(vec3f(.87,.52,-.46))));
    let backing=inner*ear*(.18+.82*bounce_side)*(1.-.71*tooth);
    let translucency=backing*(.34+.31*flute+.16*wrinkle)*(.17+.83*smoothstep(.15,3.2,depth));
    let return_patch=exp(-.12*(depth-3.86)*(depth-3.86));
    let under=translucency*(.32+thin+.34*return_patch)*(.35+.65*fold)*(.53+.47*furrow);
    let fold_light=grip*inner*(.24+.76*ear)*(.33+.67*bounce_side)*(.25+.75*max(0.,dot(N,l)+.45));
    let edge_light=(.4+.6*saturate(dot(n,l)))*lip*(.26+.74*vis);
    let old=1.25*under+.31*edge_light+.23*vis*wrap*inner+.42*fold_light;
    let rad=transmitted_red(p,n);
    let throat=valve_settings().z;
    let inside=pow(saturate(.5+.5*cos(a-throat+.247+.125*(flute-.5))),8.);
    let dome=exp(-.076*(depth-4.56)*(depth-4.56));
    let alive=(.19+.59*flute+.33*folds.pad)*(.38+.58*folds.ridge)*(1.-.69*folds.sulcus);
    let stipple=(.36+.51*flute+.28*fleck)*(.84+.15*folds.ridge)*(1.-.76*flap.cuts);
    let velvet=mix(alive,stipple,saturate(chamber)*.89);
    let warm=inner*inside*(.14+.86*bounce_side)*(.086+.83*dome)*velvet;
    let crown=folds.hood*inner*(.24+.76*bounce_side)*(.16+.76*wrap);
    let live=(warm+.37*crown+.78*rad*(inner+.87*lip)+.22*edge_light+.13*vis*wrap*inner)
        *(1.-.87*tooth)*(1.-.55*saturate(wound));
    let caul=flap.ridge*chamber*inner*(.23+.77*wrap)*(.18+.82*bounce_side)*(.67+.34*rub);
    let deep=mix(old,live,arch)*(1.-saturate(.86*trough));
    let painted=vec3f(1.36,.052,.008)*deep+vec3f(1.04,.123,.016)*caul;
    let radiance=lighting();
    let field=returned(a,f.row);
    let received=field[1].xyz*saturate(radiance.w)+field[2].xyz*saturate(radiance.w-1.);
    let smooth_red=.87+.19*flute+.08*wrinkle;
    let texture_response=mix((.56+.43*flute+.22*wrinkle)*(1.-.51*folds.sulcus)*(1.-saturate(.76*trough)),smooth_red,folded);
    let through=vec3f(2.51,.146,.031)*field[0].w*texture_response;
    let transferred=through+mat.base*vec3f(5.26,3.4,2.43)*received*radiance.z;
    let lining_light=transferred*(1.-.91*tooth)+.23*vec3f(1.,.19,.041)*edge_light;
    let lit_enamel=embedded*(1.-.83*calcium)*(.68*warm+.117*fold_light);
    let red_return=mix(painted,lining_light,radiance.x*saturate(inner+.33*lip))+vec3f(1.32,.096,.017)*lit_enamel;
    // The extra layer must filter outgoing light as well. Diffusion
    // would otherwise fill the visor from the neighbouring cushion.
    // Once the small relief is visible the large folds should describe
    // volume. Absorbing on all three fields turns the pad into stripes.
    let cover=membrane_settings();
    var doubled=0.;
    if cover.w>0. && brim.line>0. && sleeve>0. {
        // The heavy fold doubles back under the translucent arch.
        // Only the light travelling through the pad crosses this
        // strip. Wet highlights and the outer rim stay unobstructed.
        let lap=smoothstep(.02,.46,brim.line)*(1.-smoothstep(.33*cover.w,cover.w,brim.line));
        doubled=cover.x*sleeve*brim.fall*lap;
    }
    let path_loss=exp(-3.24*(covered+doubled)-.98*scratched*(1.-.87*folded)-1.15*hood.y*brim.seam*sleeve
        -folded*min(3.,pleat.x*53.)*hollow*(1.-.36*oblique));
    let trans=control.w*red_return*(1.-.91*coating)*path_loss*tissue_filter;
    let glow=vec3f(1.47,.42,.076)*grazing*max(0.,dot(n,l)+.37)*vis;
    let indirect=sky+bounce+inner*vec3f(.23,.046,.022)*max(0.,N.y+.26);
    let sheen=vec3f(.17,.041,.018)*lip*(.18+.82*vn)*pow(saturate(.5+.5*N.y),3.);
    // A broad reflection of dusty sky follows the soft, damp underside.
    let r=reflect(-view,N);
    let strip=exp(-29.*(r.y-.087)*(r.y-.087))*smoothstep(.21,.78,r.z);
    let damp=(.006+.074*pow(1.-vn,2.))*arch*strip*mat.moisture*(.28+.72*fleck);
    let sheen_wet=vec3f(1.,.68,.38)*damp*(.62+.41*inner)*(1.-.35*tooth);
    var beauty=(mat.base*(indirect+keylight)+spec*keylight*1.8+trans+glow+sheen+sheen_wet)*occlusion*(1.-.22*soot);
    if patina>0. {beauty+=direct_change*keylight*occlusion*(1.-.22*soot);}
    if tracing.x>0. {
        let fraction=saturate(lit.ground.w/max(.008,lit.body.w));
        let change=max(0.,nl)-max(0.,dot(n,l));
        let area=max(0.,lit.ground.w+fraction*change);
        let direct=vec3f(2.97,2.23,1.51)*area;
        let scatter=(lit.ground.rgb+lit.body.rgb)*saturate(tracing.w)+lit.second.rgb*saturate(tracing.w-1.);
        var broad=lit.sky.rgb+radiance.z*scatter;
        if layers.w>0. && f.start==0u {
            // Angular response of sky + first bounce. The derivative
            // carries their unscaled sum. Apply the local channel gain
            // and keep the (already very broad) second bounce fixed.
            let first=lit.body.rgb+lit.ground.rgb;
            let arriving=lit.sky.rgb+radiance.z*saturate(tracing.w)*first;
            let fraction=arriving/max(vec3f(.0001),lit.sky.rgb+first);
            let shift=light_gradient*(N-n*dot(n,N))*fraction;
            let change=clamp(shift,-.69*arriving,.95*arriving);
            let access=1.-.29*shelter*(1.-coating);
            if ch==94. {return vec4f(.5+.46*change/max(vec3f(.001),arriving),1.);}
            broad=mix(broad,(broad+change)*access,layers.w);
        }
        if ch==94. {return vec4f(.5,.5,.5,1.);}
        let source_path=select(lit.through.rgb,seat.through,covered_gum);
        let coming=control.w*vec3f(2.17,.98,.48)*source_path*texture_response*(1.-.91*coating);
        let rim=vec3f(1.47,.42,.076)*grazing*max(0.,dot(n,l)+.37)*fraction;
        var subsurface=coming;
        var cheek=vec3f(0.);
        var soft:mat3x4f;
        let amount=stain().w;
        if amount>0. && inner>0. {
            if covered_gum {
                soft=mat3x4f(seat.source,seat.blurred,vec4f(0.));
            }else{
                soft=soft_light(f);
            }
            let cuts=(1.-.76*folds.sulcus)*(1.-.79*flap.cuts);
            let cushion=mix((.53+.44*flute+.33*folds.ridge)*cuts*(1.-saturate(.58*trough)),smooth_red,folded);
            let contour=smoothstep(.16,1.97,depth)*(1.-smoothstep(9.,15.,depth));
            let veneer=mix(.217,cushion*(1.-.72*calcium),embedded);
            let exitant=inner*contour*select(mix(cushion,veneer,tooth),cushion,covered_gum)*(1.-.92*coating);
            let path=control.w*amount*exitant*soft[1].rgb;
            cheek=vec3f(1.21,.73,.43)*path;
            subsurface=coming*(1.-.85*saturate(amount)*soft[0].w);
        }
        if ch==31. {return vec4f(2.*soft[0].rgb,1.);}
        if ch==32. {return vec4f(2.*soft[1].rgb,1.);}
        if ch==33. {return vec4f(cheek,1.);}
        let film=gloss_map();
        let coated=saturate(inner+lip+tooth);
        // A pleat darkens the incident light and lengthens the
        // transmission path. Do not apply its pigment again at exit.
        // Both coatings have their own filter for the transmitted ray.
        // Including their surface albedo here traced a second dark loop.
        let exit_pigment=mix(mat.base,before_coat,anatomy);
        let exit_base=mix(exit_pigment,mucosa_base,oblique*pleat_gate*(1.-coating));
        let outward_path=exit_layer(exit_base,pigment,glands.y+.41*glands.z,film.z*coated*(1.-tooth));
        let emerging=(subsurface+cheek)*outward_path*path_loss*transfer*mix(vec3f(1.),pad_filter,inner)*tissue_filter;
        let substrate_light=mat.base*(broad+direct)+emerging;
        var measured=substrate_light+spec*direct*1.8+rim+(sheen+sheen_wet)*sqrt(max(0.,lit.sky.w));
        if patina>0. {measured+=direct_change*direct;}
        if ch==52. {return vec4f(.47*outward_path,1.);}
        if ch==53. {return vec4f(emerging,1.);}
        if film.x>0. || (ch>=47. && ch<=51.) {
            var reflected:ReflectedLight;
            var direct_gloss=vec3f(0.);
            // A rough dry dielectric still returns the dune and the
            // visible sky. A wet patch displaces this interface. Adding
            // two mirrors on top of the same diffuse exit doubled its rim.
            let horn=select(0.,{{PATINA}}().y*(1.-coated)*(1.-.89*coating),f.start==0u);
            let coverage=coated+horn;
            let share=horn/max(.000001,coverage);
            if coverage>0. {
                let ng=cross(dp[0],dp[1]);
                let geom=normalize(select(ng,-ng,dot(ng,view)<0.));
                let rot=fract(.754877666*f.clip.x+.569840296*f.clip.y);
                let phase=fract(film.w+.49*rot+.618033989*(ViewFrame[5].z-1.));
                // T08 lipid/water interface estimate for the exposed
                // enamel. The throat and upper lip keep their own film.
                let wet=select(0.,{{WET_ENAMEL}}(),f.pos.w<= -3.);
                let wet_f0=mix(mix(.032,.021,liquid.x),.0301,wet);
                let f0=mix(wet_f0,.042,share);
                reflected=reflect_mesh(p,geom,N,view,mat.rough,f0,max(1u,u32(round(film.y))),phase);
                direct_gloss=finite_sun(refl,view,l,tracing.z,mat.rough,f0)*fraction;
            }
            let mirror=reflected.sky+reflected.body+reflected.ground;
            switch u32(ch){
                case 47u:{return vec4f(4.*reflected.sky,1.);}
                case 48u:{return vec4f(4.*reflected.body,1.);}
                case 49u:{return vec4f(4.*reflected.ground,1.);}
                case 50u:{return vec4f(4.*mirror,1.);}
                case 51u:{return vec4f(reflected.fraction,1.);}
                default:{}
            }
            let layered=substrate_light*(1.-reflected.albedo)+mirror*max(1.,film.x)+direct_gloss+rim*(1.-share);
            measured=mix(measured,layered,saturate(film.x)*coverage);
        }
        let margins=margin_settings();
        if ch==64. {
            if f.row<400. || f.row>416. {return vec4f(0.,0.,0.,1.);}
            return vec4f((1.+240.*fract(a/6.2831853))/255.,(f.row-400.)/16.,lit.sky.w,1.);
        }
        if ch>=61. || any(margins.xyw>vec3f(0.)) || cover.x>0. {
            let width=margins.z;
            let scratch=.078*(rub-.5)+.052*(flute-.5);
            let outer_line=rim_line(f,drow,width,scratch)*(1.-tooth);
            let inner_line=sleeve*saturate(hood.y)*brim.fall*bright_seam(brim.line+.207+scratch,width,dh+1.76*da);
            let hair=saturate(.52+.56*rub+.32*fleck-.33*wound-.31*brim.seam);
            let bleed=.136*saturate(covered)*(.31+.73*flute);
            let warm_edge=vec3f(2.61,.486,.131)*outer_line*margins.x;
            var warm_brow=(vec3f(3.51,.723,.248)*inner_line+vec3f(2.85,.379,.085)*bleed)*margins.y;
            var direct_cover=vec3f(0.);
            if cover.x>0. && sleeve>0. && brim.line<0. {
                // Distance from the moving arch is measured on the return
                // of the lip. Leave the strip below the ridge in shadow.
                let band=smoothstep(.04,.63,depth)*(1.-smoothstep(-.98,-.05,brim.line));
                let woven=smoothstep(.54,.86,cos(bearing-.097))*saturate(hood.y);
                let fraction=cover.x*band*woven*sleeve;
                let path_m=cover.y*(.78+.45*flute+.84*brim.seam+.37*brim.shelf);
                let layer=two_flux(vec3f(.63,15.,37.),vec3f(1.9,3.4,4.1),path_m);
                // Split the two paths at the lit face of the fold.
                let transmission=vec3f(2.97,2.23,1.51)*layer.transmittance;
                let backing=vec3f(2.85,.379,.085)*bleed*margins.y;
                warm_brow+=fraction*(transmission-backing);
                direct_cover=fraction*transmission*(lit.second.w-lit.outgoing.w);
            }
            // The low tongue sees almost no sun at the portrait angle.
            // Its upper surface sees the sky even at the bottom of the cleft.
            let wet_width=width*clamp(.42+1.12*flute,.68,1.32);
            let band=rim_line(f,drow,wet_width,.037+scratch*2.36);
            let polish=saturate(.56+1.16*(rub-.42)+.71*(fleck-.45)-.49*wound);
            let sky_edge=1.52*lit.sky.r*lit.sky.w*lit.sky.w;
            let stain_light=vec3f(1.35,.206,.062)*sky_edge*band*polish*margins.w*(1.-.96*coating);
            let returned_light=((warm_edge+warm_brow)*lit.outgoing.w+direct_cover)*hair*(1.-.89*coating)+stain_light;
            if ch==61. {return vec4f(vec3f(lit.outgoing.w),1.);}
            if ch==62. {return vec4f(outer_line,inner_line,bleed*5.,1.);}
            if ch==63. {return vec4f(returned_light,1.);}
            if ch==65. {return vec4f(stain_light*2.,1.);}
            measured+=returned_light*tissue_filter;
        }
        let flags={{FLANK}}();
        if any(flags.xyz>vec3f(0.)) || ch>=87. {
            // The left reflector is the lit part of the bank. Weight its
            // measured colour by a broad, low virtual bounce card. Keep the
            // back of the tongue and the gloss on the wet edge independent.
            let envelope=band_area*(1.-lip)*(1.-inner);
            let lift=max(0.,p.y-triangle_height(p.xz));
            let low=exp(-lift/9.8);
            let facing=saturate(dot(n,normalize(vec3f(-l.x,-.31,l.z)))+.31);
            let reflector=(.21+.79*facing)*(.13+.87*low);
            let reflected=lit.ground.rgb*vec3f(1.27,.91,.63)*mat.base*reflector;
            let side=1.-smoothstep(.09,.63,area);
            let block=envelope*(.53+.47*side);
            let scaled=measured*exp2(-flags.x*block);
            measured=scaled+reflected*flags.y*envelope;
            if ch==87. {return vec4f(envelope*lit.ground.r,block,4.*reflected.r*envelope,1.);}
            if (flags.z>0. || ch==88.) && envelope>0. {
                let axis=normalize(vec3f(-.64*l.x,.78,-.64*l.z));
                let facing_bank=pow(saturate(dot(across_ring(f),axis)),5.);
                let airborne=exp(-lift/flags.w);
                let shine=envelope*facing_bank*airborne;
                let powder_light=mix(mat.base,vec3f(.592,.284,.094),.16);
                let grain_light=.83+.17*lit.sky.w+.20*(flute-.5)+.14*(rub-.5);
                measured+=vec3f(2.12,1.136,.69)*powder_light*grain_light*flags.z*shine;
                if ch==88. {return vec4f(shine,coating,.28*airborne,1.);}
            }
            if ch==88. {return vec4f(0.,0.,0.,1.);}
        }
        var throat_mask=1.-.965*inner*smoothstep(6.,16.,depth);
        if f.pos.w<= -3. {
            // The socket sees the diffuse red lining. Reduce access at
            // the root and carry a broad highlight toward the free tip.
            let opening=smoothstep(.076,.51+.093*(flute-.5),f.uv.w);
            let exposed=(.24+.76*opening)*(.39+.61*wrap);
            let bow=pow(saturate(dot(N,normalize(view+l))),15.);
            let edge=pow(1.-vn,3.)*smoothstep(-.39,.64,nl);
            let chamber_light=vec3f(.76,.526,.311)*mat.base*(.48+.52*wrap);
            let salt=vec3f(.52,.318,.163)*(.58*bow+.39*edge);
            let old=measured*(.41+.59*opening)+exposed*(chamber_light+salt);
            // The mesh has already supplied sky, ground and two diffuse
            // bounces. Extend the last term geometrically through the
            // red lining, without charging for those paths a second time.
            let access=saturate(lit.sky.w);
            let ratio=(.78*(1.-access))*vec3f(.42,.09,.08);
            let remaining=radiance.z*lit.second.rgb*saturate(tracing.w-1.)*ratio/(vec3f(1.)-ratio);
            let clear=1.-smoothstep(.08,.87,-3.-f.pos.w);
            let tip=clear*opening*pow(saturate(.5-.5*nl),2.);
            let cavity=mat.base*remaining+slab_transmission*tip*(direct+broad)*vec3f(.78,.48,.24);
            let wet=measured*(.54+.46*opening)+cavity+exposed*(.62*chamber_light+.28*salt);
            measured=mix(old,wet,{{WET_ENAMEL}}());
            throat_mask=1.-.969*smoothstep(6.8,16.8,depth);
        }
        let fill={{BOUNCE}}();
        if fill>0. {
            // The moving pad reflects the horizon at +82 and +97
            // degrees on the two portrait marks. Keep the card fixed
            // in world metres so the reflection travels with the fold.
            let box=Rectangle(vec3f(-8.,46.,58.),vec3f(24.,0.,0.),vec3f(0.,2.5,0.),
                              vec3f(0.,0.,1.),fill*vec3f(1.,.72,.43));
            let face=cross(dp[0],dp[1]);
            let geom=normalize(select(face,-face,dot(face,view)<0.));
            let wet=saturate(inner+lip+tooth);
            let f0=mix(.042,mix(.032,.021,liquid.x),wet);
            let card=rectangular_area(box,p,geom,N,view,mat.rough,mat.base,vec3f(f0),2u);
            measured+=attenuation*(card.diffuse+card.glossy);
        }
        beauty=mix(beauty,measured*(1.-.22*soot)*throat_mask,tracing.x);
    }
    if stage_settings().x>5.5 {
        // A thin veneer of the launch face tears along the moving
        // surface. Gravity exposes the top first and leaves low pockets.
        let t=frame.eye.w;
        let edge=.46*(rub-.5)+.13*(fleck-.5)+.12*cos(6.*a+.71*s);
        let strip=1.-smoothstep(2.17,3.11,t+edge+.014*(p.y-31.));
        // A traced sand film already follows this part of the roll.
        let cover=strip*(1.-.65*inner)*(1.-smoothstep(3.,8.,depth)*inner)
            *(1.-{{LIP_WEAR}}()*saturate(inner+lip));
        if wind_detail().z>.5 {
            // Dust caught on the skin inherits the existing irradiance.
            beauty=mix(beauty,beauty*vec3f(1.18,.92,.72),cover);
        }else{
            beauty=mix(beauty,vec3f(.71,.319,.136)*(.49+.43*wrap+.37*rub+.16*fleck),cover);
        }
    }
    if style.y>1.5 && inner>0. && anatomy<1. {
        let fan=palatal_fan(bearing,s,depth);
        // Flat plates used a painted ivory return. On the curved crown
        // that swamped both the dark sockets and the lit cutting edge.
        let amount=(style.y-1.5)*(1.-anatomy)*inner*(1.-coating)*select(1.,0.,f.pos.w<= -3.);
        let rim=pow(1.-vn,3.);
        let gold=vec3f(1.,.47,.16);
        let blood=vec3f(.68,.036,.017);
        let tissue=blood*(.14*fan.x+.59*fan.y)*(.72+.4*folds.ridge);
        let glisten=gold*(.16*fan.y*fan.y+.45*rim*fan.x);
        let ivory=vec3f(.49,.29,.133)*(.58+.42*wrap)*select(1.,1.72,stage_settings().x>5.5);
        let bounce=(1.-smoothstep(6.,15.,depth))*(.46+.54*wrap);
        beauty=beauty*(1.-amount*.74*fan.z)+amount*bounce*mix(tissue+glisten,ivory,tooth);
    }
    switch u32(ch) {
        case 5u:{return vec4f(vec3f(vis),1);}
        case 6u:{return vec4f(inner,lip,tooth,1);}
        case 7u:{return vec4f(vec3f(occlusion),1);}
        case 8u:{
            let area=clamp(abs(determinant(inv)),.04,3.);
            let ratio=log2(area);
            let colour=mix(vec3f(.27),select(vec3f(.19,.43,.82),vec3f(.85,.26,.05),ratio>0.),saturate(abs(ratio)));
            return vec4f(colour,1);
        }
        case 9u:{return vec4f(trans*occlusion,1);}
        case 10u:{return vec4f(vec3f(rad),1);}
        case 11u:{return vec4f(inner*folds.hood,inner*folds.pad,saturate(wound),1);}
        case 12u:{return vec4f(coating,.43*coating,.21*max(0.,f.grit.x-coating),1);}
        case 13u:{return vec4f(inner*vec3f(flap.ridge,flap.groove,flap.cuts),1);}
        case 14u:{return vec4f(inner*through,1);}
        case 15u:{return vec4f(5.*inner*field[1].xyz,1);}
        case 16u:{return vec4f(16.*inner*field[2].xyz,1);}
        case 17u:{return vec4f(vec3f(inner*field[1].w),1);}
        default:{return vec4f(beauty,mix(1.,.06,inner*smoothstep(1.,7.,depth)));}
    }
}
