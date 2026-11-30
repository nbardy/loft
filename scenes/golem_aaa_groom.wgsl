// The stock cubic and transported frame keep visible and shadow geometry identical.
{{STOCK_LOCKS}}

// A guide carries a ridged core, four offset blades of felt and eighteen fine ends.
// All sections are closed. The same vertex positions feed visibility and the shadow map.
const CORE_VERTS = 16u*16u*6u;
const BLADE_VERTS = 16u*8u*6u;
const END_VERTS = 8u*4u*6u;
const PER_GUIDE = CORE_VERTS+4u*BLADE_VERTS+18u*END_VERTS;
const ALL_GUIDES = 128u*PER_GUIDE;

// A sagging dorsal lock spreads into a flat lap before its tip pulls away under gravity.
// The shoots use this same section so their roots stay on the compressed felt.
fn mantle_section(id:u32,t:f32)->vec2f {
  if (id<23u || id>=49u) && (id<65u || id>=69u) {return vec2f(1.);}
  let seed=f32(id)*2.39996;
  let bend=.44+.13*sin(seed);
  let x=(t-bend)/.26;
  let lap=exp(-x*x);
  let y=(t-bend-.24)/.13;
  let neck=exp(-y*y);
  return vec2f(1.+.24*lap-.19*neck,1.-.28*lap+.13*neck);
}
fn tuft(vid:u32,casting:bool)->VhlVert {
  let id=vid/PER_GUIDE;
  let row=VolHairLocks[id];
  if row.p0_rx.w<=0. || (casting && row.p3_cfg.w<0.) {
    return VhlVert(vec4f(0.,0.,2.,1.),vec3f(0.),vec3f(0.),vec3f(0.),vec2f(0.),0.,id);
  }
  var local=vid%PER_GUIDE;
  var child=0u;
  var sides=16u;
  var bands=16u;
  if local>=CORE_VERTS+4u*BLADE_VERTS {
    local-=CORE_VERTS+4u*BLADE_VERTS;
    child=5u+local/END_VERTS;
    local%=END_VERTS;
    sides=4u;
    bands=8u;
  } else if local>=CORE_VERTS {
    local-=CORE_VERTS;
    child=1u+local/BLADE_VERTS;
    local%=BLADE_VERTS;
    sides=8u;
  }
  let corner=local%6u;
  let quad=local/6u;
  let ring=quad/sides+select(0u,1u,corner==2u||corner>=4u);
  let side=quad%sides+select(0u,1u,corner==1u||corner==2u||corner==4u);
  let local_t=f32(ring)/f32(bands);
  let seed=f32(id)*1.618+f32(child)*2.39996;
  // Most fine fibres break out of the felt along its length. Only the longest reach the hem.
  let broken=child>=10u;
  let start=(id*7u+child*3u)%9u;
  let step=select(ring*(VHL_SEGS/bands),start+ring,broken);
  let t=f32(step)/f32(VHL_SEGS);
  let phi=VHL_TAU*f32(side)/f32(sides);
  let b=vhl_bishop(row,step);
  let curl=sin(4.5*t+seed);
  let az=f32(child)*2.39996+f32(id)*.83+.51*t+(.12+.15*t)*curl
         +select(0.,.37*sin(3.14159*local_t)*cos(seed),broken);
  let polar=vec2f(cos(az),sin(az));
  let section=mantle_section(id,t);
  // At a rock fissure the whole family emerges together, including the offset child centres.
  let beard=id>=92u && id<105u;
  let emergence=select(1.,.18+.82*smoothstep(.025,.36+.055*sin(f32(id)),t),beard);
  let w=row.p0_rx.w*section.x*emergence;
  let thick=row.p1_ry.w*section.y*emergence;
  let envelope=(.52+.48*smoothstep(0.,.20,t))*(1.-smoothstep(.38,.99,t));
  let split=smoothstep(.30,.95,t);
  var center=b.p;
  var tube=envelope;
  var vane=1.;
  if child>0u {
    let fine=child>4u;
    let seat=select(.73,.96,fine)*envelope;
    let tip_spread=select(.56,1.08,fine)*split;
    center+=(b.u*w*polar.x+b.v*thick*polar.y)*(seat+tip_spread);
    center+=b.t*w*split*(select(.60,1.26,fine)*sin(seed)+.28);
    let root=select(.42,.10,fine)*(.78+.22*sin(2.3*seed));
    tube=root*(.48+.52*smoothstep(0.,.23,t))*(1.-smoothstep(.40+.14*sin(seed),1.,t));
    vane=select(.78,1.12,fine);
  }
  if broken {
    let lift=.33*sin(3.14159*local_t)*(.65+.35*sin(seed));
    center=b.p+(b.u*w*polar.x+b.v*thick*polar.y)*(envelope*(.94+lift)+.22*local_t);
    tube=(.055+.028*sin(seed))*(.28+.72*sin(3.14159*local_t))*(1.-smoothstep(.58,1.,local_t));
  }
  let twist=.45*sin(t*4.+seed)*t+.08*sin(seed);
  let a=phi+twist;
  // Tilt the geometric normal down the taper; the fibres catch light as the cross-section narrows.
  let flutes=select(3.,5.,child==0u);
  let relief=.072+.036*t;
  let rr=1.+relief*cos(flutes*a+seed+2.1*t);
  let derivative=-flutes*relief*sin(flutes*a+seed+2.1*t);
  let p=center+(b.u*(w*cos(a))+b.v*(thick*vane*sin(a)))*(tube*rr);
  let cross_n=b.u*((rr*cos(a)+derivative*sin(a))*thick*vane)+b.v*((rr*sin(a)-derivative*cos(a))*w);
  let run=max(length(row.p3_cfg.xyz-row.p0_rx.xyz),.08);
  let bevel=select(.22,.42,child==0u)*w/run*smoothstep(.43,.94,t);
  let n=normalize(normalize(cross_n)+bevel*b.t);
  let tint=abs(row.p3_cfg.w)*select(1.,.85+.22*cos(seed),child>0u);
  return VhlVert(frame.view_proj*vec4f(p,1.),p,n,b.t,vec2f(t,a),tint,id);
}
// Bog myrtle and a few fern croziers break the long downstroke of the coat.
const ROOTS = array<vec4f,9>(
  vec4f(-.78,3.235,-.49,.46),vec4f(-1.22,2.914,-.43,.28),
  vec4f(.94,2.748,-.25,.32),vec4f(-.28,2.686,.56,.18),
  vec4f(-1.57,1.665,.14,.20),vec4f(1.84,.057,.53,.21),
  vec4f(-1.88,.064,.60,.27),vec4f(-.73,.044,1.22,.13),vec4f(1.47,.06,-.74,.24));
fn stem(root:vec3f,dir:vec3f,len:f32,u:f32)->vec3f {
  return root+dir*len*(.34*u+.67*u*u)+vec3f(0.,len*(1.52*u-.93*u*u),0.);
}
fn fern(vid:u32)->VhlVert {
  let q=vid/24u;
  let cluster=q/120u;
  let frond=(q/30u)%4u;
  let knot=(q/3u)%10u;
  let leaf=q%3u;
  let u=f32(knot)/10.;
  let r=ROOTS[cluster];
  let phi=f32(frond)*2.39996+f32(cluster)*1.71;
  let dir=normalize(vec3f(cos(phi)-.30,0.,sin(phi)));
  let across=vec3f(-dir.z,0.,dir.x);
  let height=r.w*(.78+.30*sin(phi*2.0));
  let start=stem(r.xyz,dir,height,u);
  let end=stem(r.xyz,dir,height,u+.105);
  let ladder=select(-1.,1.,leaf==2u);
  let blade=height*(.10+.29*sin(3.14159*pow(max(u,.001),.71)))*(1.-.50*u);
  let tip=select(end,start+across*ladder*blade+dir*blade*.56+vec3f(0.,blade*.38,0.),leaf!=0u);
  let width=select(max(.002,height*.011)*(1.-.64*u),blade*.132,leaf!=0u);
  let axis=normalize(tip-start);
  let flank=normalize(cross(axis,vec3f(0.,1.,0.)))*width;
  let up=normalize(cross(flank,axis));
  let mid=mix(start,tip,.41);
  let ring=array<vec3f,4>(mid+flank,mid+up*width*.49,mid-flank,mid-up*width*.22);
  let face=(vid%24u)/3u;
  let corner=vid%3u;
  let upper=face<4u;
  let i=face%4u;
  let pole=select(tip,start,upper);
  let b=ring[select((i+1u)%4u,i,upper)];
  let c=ring[select(i,(i+1u)%4u,upper)];
  let p=select(select(c,b,corner==1u),pole,corner==0u);
  let n=normalize(cross(b-pole,c-pole));
  return VhlVert(frame.view_proj*vec4f(p,1.),p,n,axis,vec2f(u,0.),.66+.22*sin(phi),128u+cluster);
}
// Small overlapping, keeled leaves grow in colonies on the exposed surface of the older folds.
const FERN_VERTS = 9u*120u*24u;
const LEAF_VERTS = 24u;
const SHOOTS = 9u;
const LEAVES = 7u;
fn moss_leaf(vid:u32)->VhlVert {
  let leaf = vid/LEAF_VERTS%LEAVES;
  let shoot = vid/(LEAF_VERTS*LEAVES)%SHOOTS;
  let guide = vid/(LEAF_VERTS*LEAVES*SHOOTS);
  let row = VolHairLocks[guide];
  let seed = f32(guide)*1.3709+f32(shoot)*2.401;
  let colony = sin(f32(guide)*1.19)+.58*cos(f32(guide)*.42);
  if row.p0_rx.w<=0. || colony<.08 || (guide>=92u && guide<105u) {
    return VhlVert(vec4f(0.,0.,2.,1.),vec3f(0.),vec3f(0.,1.,0.),vec3f(1.,0.,0.),vec2f(0.),0.,guide);
  }
  let ring = 5u+(shoot*3u+guide/3u)%10u;
  let t = f32(ring)/16.;
  let b = vhl_bishop(row,ring);
  let outward = normalize(vec3f(b.p.x*.55,.74,(b.p.z+.10)*.70));
  let az = atan2(dot(outward,b.v),dot(outward,b.u))+.58*sin(seed);
  let section = mantle_section(guide,t);
  let w = row.p0_rx.w*section.x;
  let height = row.p1_ry.w*section.y;
  let envelope = 1.-smoothstep(.38,.99,t);
  let seat = b.p+(w*b.u*cos(az)+height*b.v*sin(az))*envelope*1.12;
  let normal = normalize(b.u*cos(az)/w+b.v*sin(az)/height);
  let side = normalize(cross(b.t,normal));
  let size = .040+.038*(.5+.5*cos(seed*1.73));
  let level = f32(leaf)/f32(LEAVES);
  let curl = seed+f32(leaf)*2.39996;
  let stalk = normalize(normal*.85-b.t*.36+vec3f(0.,.21,0.));
  let dir = normalize(stalk*(.43+.62*level)+side*cos(curl)+b.t*sin(curl));
  let root = seat+level*size*.72*stalk;
  let tip = root+dir*size*(.74-.27*level);
  let mid = mix(root,tip,.45);
  let lateral = normalize(cross(dir,stalk));
  let crest = normalize(cross(lateral,dir));
  let width = size*(.14-.04*level);
  let rim = array<vec3f,4>(mid+width*lateral,mid+.47*width*crest,mid-width*lateral,mid-.32*width*crest);
  let face = (vid%LEAF_VERTS)/3u;
  let i = face%4u;
  let c = vid%3u;
  let pole = select(tip,root,face<4u);
  let a = rim[select((i+1u)%4u,i,face<4u)];
  let e = rim[select(i,(i+1u)%4u,face<4u)];
  let pos = select(select(e,a,c==1u),pole,c==0u);
  let n = normalize(cross(a-pole,e-pole));
  return VhlVert(frame.view_proj*vec4f(pos,1.),pos,n,dir,vec2f(level,t),.66+.28*sin(seed),256u+guide);
}
@group(1) @binding(1) var<storage,read> VolField:array<f32>;
fn jaw_cell(ix: i32, iy: i32, iz: i32) -> f32 {
  let cx = u32(clamp(ix, 0, 128 - 1));
  let cy = u32(clamp(iy, 0, 128 - 1));
  let cz = u32(clamp(iz, 0, 128 - 1));
  return VolField[cx + cy * 128u + cz * 128u * 128u];
}

fn jaw_distance(p: vec3<f32>) -> f32 {
  let bmin = vec3f(-.76,1.39,.12);
  let bmax = vec3f(.66,2.84,1.43);
  let uvw = (p - bmin) / max(bmax - bmin, vec3<f32>(1e-5));
  let g = uvw * 128.0 - vec3<f32>(0.5);
  let i0 = vec3<i32>(floor(g));
  let f = fract(g);

  let x00 = mix(jaw_cell(i0.x, i0.y, i0.z), jaw_cell(i0.x + 1, i0.y, i0.z), f.x);
  let x10 = mix(jaw_cell(i0.x, i0.y + 1, i0.z), jaw_cell(i0.x + 1, i0.y + 1, i0.z), f.x);
  let x01 = mix(jaw_cell(i0.x, i0.y, i0.z + 1), jaw_cell(i0.x + 1, i0.y, i0.z + 1), f.x);
  let x11 = mix(jaw_cell(i0.x, i0.y + 1, i0.z + 1), jaw_cell(i0.x + 1, i0.y + 1, i0.z + 1), f.x);
  return mix(mix(x00, x10, f.y), mix(x01, x11, f.y), f.z);
}

// A few filaments split along each fissure and rejoin their own guide below the stone.
const GARDEN_END=ALL_GUIDES+FERN_VERTS+128u*SHOOTS*LEAVES*LEAF_VERTS;
const ROOT_VERTS=5u*4u*6u;
fn jaw_normal(p:vec3f)->vec3f {
  let e=vec2f(.011,0.);
  return vhl_unit_or(vec3f(jaw_distance(p+e.xyy)-jaw_distance(p-e.xyy),
                           jaw_distance(p+e.yxy)-jaw_distance(p-e.yxy),
                           jaw_distance(p+e.yyx)-jaw_distance(p-e.yyx)),vec3f(0.,0.,1.));
}
fn jaw_fibre(vid:u32)->VhlVert {
  let blade=vid/ROOT_VERTS;
  let id=92u+blade/6u;
  let lock=VolHairLocks[id];
  if lock.p0_rx.w<=0. {return VhlVert(vec4f(0.,0.,2.,1.),vec3f(0.),vec3f(0.),vec3f(0.),vec2f(0.),0.,id);}
  let seed=f32(blade)*2.39996;
  let stone_n=jaw_normal(lock.p0_rx.xyz);
  let direction=vhl_unit_or(lock.p1_ry.xyz-lock.p0_rx.xyz,vec3f(0.,-1.,0.));
  let along=vhl_unit_or(direction-stone_n*dot(direction,stone_n),vec3f(0.,-1.,0.));
  let side=vhl_unit_or(cross(stone_n,along),vec3f(1.,0.,0.));
  let spread=sin(seed*1.37);
  let base=lock.p0_rx.xyz-along*(.016+.026*(.5+.5*cos(seed)))+side*spread*.024;
  let n=jaw_normal(base);
  let root=base-n*(jaw_distance(base)+.005);
  let step=3u+(blade*7u)%4u;
  let seat=vhl_bishop(lock,step);
  let end=seat.p+seat.u*(lock.p0_rx.w*.18*spread);
  let stalk=base+along*(.034+.030*(.5+.5*sin(seed)))+side*(.012*spread);
  let surface=stalk-jaw_normal(stalk)*jaw_distance(stalk);
  let ctrl=surface+n*(.012+.005*cos(seed));
  let corner=vid%6u;
  let q=(vid%ROOT_VERTS)/6u;
  let t=f32(q/4u+select(0u,1u,corner==2u||corner>=4u))*.2;
  let a=1.5707963*f32(q%4u+select(0u,1u,corner==1u||corner==2u||corner==4u))+seed;
  let arc=mix(mix(root,ctrl,t),mix(ctrl,end,t),t);
  // Seat the short tributary under the surface at the source and let it skim the rock to the guide.
  let clearance=mix(-.003,.0035,smoothstep(0.,.28,t));
  let center=arc+n*(clearance-jaw_distance(arc))*(1.-smoothstep(.24,.72,t));
  let tangent=vhl_unit_or(mix(ctrl-root,end-ctrl,t),along);
  let u=vhl_unit_or(cross(tangent,n),side);
  let v=cross(u,tangent);
  let radius=(.0036+.00095*sin(seed*1.58))*sin(3.14159265*t);
  let pos=center+(u*cos(a)+v*.59*sin(a))*radius;
  let normal=vhl_unit_or(u*.59*cos(a)+v*sin(a),n);
  return VhlVert(frame.view_proj*vec4f(pos,1.),pos,normal,tangent,vec2f(t*.31,a),lock.p3_cfg.w,512u+id-92u);
}
fn garden_vertex(vid:u32,casting:bool)->VhlVert {
  if vid<ALL_GUIDES {return tuft(vid,casting);}
  if vid<ALL_GUIDES+FERN_VERTS {return fern(vid-ALL_GUIDES);}
  if vid<GARDEN_END {return moss_leaf(vid-ALL_GUIDES-FERN_VERTS);}
  return jaw_fibre(vid-GARDEN_END);
}
@vertex fn vs_mantle(@builtin(vertex_index) vid:u32)->VhlVert {return garden_vertex(vid,false);}
@vertex fn vs_mantle_shadow(@builtin(vertex_index) vid:u32)->VhlVert {return garden_vertex(vid,true);}

@fragment fn fs_mantle(in:VhlVert)->VhlFrag {
  let t=in.uv.x;
  let a=in.uv.y;
  let seed=f32(in.id)*2.39996;
  let phase=9.*a+.82*sin(8.*t+seed);
  let barbs=cos(phase)*(1.-smoothstep(.55,2.65,fwidth(phase)));
  let geom=normalize(in.n);
  let tan=normalize(in.tangent);
  let sun=normalize(frame.sun.xyz);
  let view=normalize(frame.eye.xyz-in.p);
  // The shared PCF uses a radial geometric normal for thin blades; face the bias outward.
  let bias_n=select(-geom,geom,dot(geom,sun)>=0.);
  let sh=vol_shadow_map_pcf(in.p,bias_n,sun,.001,in.clip.xy,VHL_CONFIG.shadow_soft);
  let look={{LOOK}}();
  // Only the windward frontal shoulder and elbow receive this rain exposure.
  let rain={{SOAK}}()*smoothstep(.54,1.16,-in.p.x)*smoothstep(-.54,-.02,in.p.z)*smoothstep(.65,1.25,in.p.y);
  if in.id>=128u && in.id<512u {
    let vis=vec2u(0x77050000u+in.id-128u,0u);
    if VHL_CONFIG.aov==1u {return VhlFrag(vec4f(geom*.5+.5,1.),vis);}
    let blade=mix(vec3f(.043,.093,.027),vec3f(.238,.286,.079),t)*in.tint;
    let transmit=.20+.80*abs(dot(geom,sun));
    let edge=max(dot(geom,normalize(vec3f(.46,.45,-.78))),0.);
    let leaf=blade*(vec3f(.34,.56,.74)+look.z*vec3f(2.04,1.48,.78)*transmit*sh+edge*vec3f(.13,.25,.28)*look.w);
    return VhlFrag(vec4f(leaf*mix(vec3f(1.),vec3f(.58,.66,.65),rain),1.),vis);
  }
  let vis=vec2u(select(0x77780000u|in.id,0x77770005u,in.id>=512u),0u);
  let n=normalize(geom+cross(tan,geom)*(.055*barbs));
  if VHL_CONFIG.aov==1u {return VhlFrag(vec4f(n*.5+.5,1.),vis);}
  let p=in.p;
  let coarse={{NOISE}}(p*2.85+vec3f(7.,11.,1.9));
  let bloom={{NOISE}}(p*10.7+vec3f(4.,8.7,12.));
  let nap={{NOISE}}(p*39.+vec3f(seed*.17,2.9,5.2));
  let individual=.5+.5*sin(seed*1.37);
  let wet=look.x*clamp(.94-.49*t+.28*(coarse-.5),0.,1.);
  let beard=(in.id>=92u && in.id<105u) || in.id>=512u;
  let root=smoothstep(.035+.11*individual,select(.48,.72,beard),t);
  let olive=smoothstep(.48,.72,.52*coarse+.27*bloom+.14*individual+.07*nap+.16*t)
           *smoothstep(.25,.70,t)*look.y*select(1.,.34,beard);
  let bleach=smoothstep(.54,.84,bloom*.66+nap*.34)*smoothstep(.57,.95,t);
  let peat=mix(vec3f(.034,.036,.031),vec3f(.018,.026,.027),wet);
  let umber=mix(vec3f(.069,.052,.040),vec3f(.169,.147,.111),.55*coarse+.45*clamp(in.tint-.28,0.,1.));
  let tips=mix(vec3f(.071,.110,.037),vec3f(.251,.274,.112),.36*bloom+.64*bleach);
  let mid=mix(umber,umber*vec3f(.56,.70,.68),select(0.,1.,beard));
  let pigment=mix(mix(peat,mid,root),tips,min(olive,1.))*(.86+.22*nap+.06*barbs);
  let sunlit=clamp((dot(n,sun)+.11)/1.11,0.,1.);
  let wrap=normalize(vec3f(.46,.45,-.78));
  let rim=pow(max(1.-max(dot(n,view),0.),.001),2.3)*max(dot(n,wrap),0.);
  let sky=(.62+.38*n.y)*vec3f(.36,.55,.78);
  let rough=mix(12.,51.,wet*(.50+.50*bloom));
  let glint=vhl_lobe(tan,n,normalize(view+sun),mix(-.08,.16,bloom),rough)
            *smoothstep(.48,.86,coarse*.62+bloom*.38)*sunlit*sh;
  let felt=(.64+.36*root)*(.84+.16*coarse);
  let light=sky+vec3f(.11,.12,.13)+vec3f(2.45,1.65,.96)*sunlit*sh*look.z;
  let col=pigment*light*felt+vec3f(.074,.074,.061)*glint*wet*look.z
        +vec3f(.026,.054,.081)*rim*look.w*(.49+.51*root);
  let clear_tip=smoothstep(.57,.82,.54*coarse+.31*bloom+.15*individual)*smoothstep(.56,.91,t);
  let wet_body=mix(vec3f(.45,.52,.56),vec3f(.77,.82,.78),bloom*.52);
  let quiet=pigment*(sky+vec3f(.13,.13,.12)+vec3f(2.45,1.65,.96)*sunlit*sh*look.z*.62)*wet_body*felt
           +vec3f(.018,.040,.061)*rim*look.w+vec3f(.034,.036,.032)*glint*wet*look.z;
  return VhlFrag(vec4f(mix(col,mix(quiet,col,clear_tip),rain),1.),vis);
}
