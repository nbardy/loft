// The brooch fixes the neck opening. Weight runs from the held elbow into the opposite train.
struct ClothStroke { start:vec4f, end:vec4f, tool:vec4f, config:vec4f }
@group(1) @binding(0) var<storage,read> VolSculptOps:array<ClothStroke>;

fn bell(q:f32)->f32 { return exp(-q*q); }
fn tear_at(a:f32,center:f32,width:f32)->f32 {
  return 1.-smoothstep(0.,width,abs(a-center));
}
fn cut_mantle(u:f32,pattern_v:f32)->vec3f {
  let cut={{DRAPE}}(); let reach=cut.x;
  let a=mix(-.94,TAUC-1.18,u);
  let s=sin(a); let c=cos(a);
  // Cutting warp threads short removes material along its sloping grain, including its depth.
  let split=.19*tear_at(a,3.86,.20)+.255*tear_at(a,4.38,.14)+.17*tear_at(a,4.78,.16)
      +.115*tear_at(a,4.99,.085)+.115*tear_at(a,-.76,.090)+.076*tear_at(a,-.42,.16)
      +.083*tear_at(a,2.77,.14)+.048*tear_at(a,.83,.21)+.052*tear_at(a,3.28,.13);
  let nick=split+.010*(1.+sin(17.*a+2.3*sin(5.*a)))+.005*(1.+sin(41.*a-.9));
  let v=pattern_v-nick*pow(max(0.,pattern_v),5.);
  let across=.5-.5*sin(a+.08);
  let staff=pow(max(0.,1.-across),3.0);
  let free=pow(max(.0,.5+.5*cos(a-4.56)),3.8);
  let back=.5-.5*c; let spread=smoothstep(0.,.36,v);
  let tail=free*reach;
  let hanging=.255+.043*back+.074*free-.124*staff;
  // Two gravity folds descend from one pinch. The lip rolls over a much narrower hollow.
  let shoulder=.235+.42*across+.237*sin(PIC*across)+.20*staff;
  let bias=.5-.5*sin(a-.22);
  let lap=.395+.49*bias+.213*sin(PIC*bias)+.16*staff;
  let f=(v-shoulder)/(.068+.053*across);
  let g=(v-lap)/(.092+.085*across);
  let front=.36+.64*smoothstep(-.89,.66,c);
  let bend=.61+.39*smoothstep(.06,.83,across);
  let upper=.022*bell(f*mix(.72,1.55,smoothstep(-.28,.70,f)))-.008*bell((f-1.03)*1.22);
  let flank=g*mix(.76,1.37,smoothstep(-.32,.75,g));
  let lower=.028*(.63*bell(flank)+.37*bell(flank*flank))-.0067*bell((g-1.13)*1.15);
  let emerge=.39+.61*smoothstep(.012,.38,across);
  let relief=front*emerge*(upper*(1.-.45*free)+lower*bend);
  let drop=front*(.006*bell(f-.32)+.009*bell(g-.36));
  let selvedge=smoothstep(.47,1.,v);
  let flutes=selvedge*(.004+.008*free)*(sin(4.*a+2.2*v)+.42*sin(8.*a-1.4*v));
  let radial=relief+flutes;
  let caught=.023*staff*bell((v-.55)/.25);
  let drag=pow(max(v,0.),2.1);
  let sweep=.031*v*v+.112*tail*drag;
  var x=s*(.061+.025*spread+.023*v*v+radial)+caught-sweep;
  var z=c*(.039+.015*spread+.011*v*v+radial)-.009+tail*.115*drag-.035*back*v*v;
  let extended=.054*(reach-.62)*free;
  let y=.096+.010*c-v*(hanging+extended)-drop+.018*staff*bell((v-.41)/.23)
        +.006*free*drag*sin(6.5*a+4.*v);
  // The last portion turns onto the dais where the heavy cloth runs out of drop.
  let near_floor=max(0.,-.270-y);
  x-=near_floor*1.18*free; z+=near_floor*.65*free;
  let floor_y=-.277+.0025*sin(7.*a);
  let contact=.5*(y+floor_y+sqrt((y-floor_y)*(y-floor_y)+.000016));
  return vec3f(x,contact+min(near_floor,.014)*.12,z);
}

fn cloth_normal(uv:vec2f)->vec3f {
  // Called on the unbrushed pattern. Its normal gives the direction for surface brushes.
  let du=vec2f(.0012,0); let dv=du.yx;
  let pu=cut_mantle(uv.x+du.x,uv.y)-cut_mantle(uv.x-du.x,uv.y);
  let pv=cut_mantle(uv.x,uv.y+dv.y)-cut_mantle(uv.x,uv.y-dv.y);
  return safe_unit(cross(pv,pu),vec3f(0,0,1));
}
fn cloth_after_brush(uv:vec2f,p:vec3f)->vec3f {
  var q=p;
  // The head and habit share this table. Only strokes whose support touches the cloth contribute.
  for (var i=0u;i<arrayLength(&VolSculptOps);i++) {
    let row=VolSculptOps[i]; if row.config.w<.5 {break;}
    let op=u32(round(row.tool.w));
    if row.start.y>.143 || row.start.w<=0. || (op!=3u && op!=5u && op!=7u){continue;}
    let ab=row.end.xyz-row.start.xyz; let rel=q-row.start.xyz;
    if op==7u {
      let t=dot(rel,rel)/(row.start.w*row.start.w);
      if t<1. {q+=ab*(1.-t)*(1.-t)*row.end.w;}
    } else {
      let k=clamp(dot(rel,ab)/max(1e-9,dot(ab,ab)),0.,1.);
      let sep=length(rel-k*ab)/row.start.w;
      if sep<1. {
        let core=1.-sep*sep;
        var push=row.end.w*core*core;
        if op==3u {push=-row.end.w*(core*core*core-.26*bell((sep-.58)/.34));}
        // An offset along a tightly curled lip can reverse its local curvature.
        // Project the broad cloth brush onto the elliptical torso envelope at the same seam angle.
        let theta=mix(-.94,TAUC-1.18,uv.x);
        let outward=normalize(vec3f(.72*sin(theta),.07,cos(theta)));
        q+=outward*push;
      }
    }
  }
  return q;
}
fn mantle(u:f32,v:f32)->vec3f {
  let uv=vec2f(u,v); return cloth_after_brush(uv,cut_mantle(u,v));
}

// The selvedge turns through a half-round edge into a 5 mm facing on the reverse.
fn mantle_facing(uv:vec2f)->vec3f {
  let v=1.-.019*smoothstep(.44,1.,uv.y);
  let n=cloth_normal(vec2f(uv.x,v));
  let edge=mantle(uv.x,v);let t=clamp(uv.y/.58,0.,1.)*PIC;
  let down=safe_unit(cut_mantle(uv.x,1.)-cut_mantle(uv.x,.993),vec3f(0,-1,0));
  return edge+down*.0016*sin(t)-n*(.00135*(1.-cos(t)));
}

struct ClothGeom { h:f32, axis:vec3f, residual:f32, anisotropy:f32 }
fn principal_forms(p:vec3f,u0:vec3f,u1:vec3f,v0:vec3f,v1:vec3f,cross_diff:vec3f,e:f32,n:vec3f,residual:f32)->ClothGeom {
  let U=(u1-u0)/(2.*e);let V=(v1-v0)/(2.*e);
  let I=vec3f(dot(U,U),dot(U,V),dot(V,V));
  let mixed=cross_diff/(4.*e*e);
  let II=vec3f(dot(n,u1-2.*p+u0)/(e*e),dot(n,mixed),dot(n,v1-2.*p+v0)/(e*e));
  let det=max(1e-12,I.x*I.z-I.y*I.y);
  let h=.5*(I.z*II.x-2.*I.y*II.y+I.x*II.z)/det;
  let delta=sqrt(max(0.,h*h-(II.x*II.z-II.y*II.y)/det));
  let k=h+select(-delta,delta,h>=0.);
  let m=II-k*I; let ta=vec2f(-m.y,m.x);let tb=vec2f(-m.z,m.y);
  let dir=select(ta,tb,dot(tb,tb)>dot(ta,ta));
  let axis=safe_unit(U*dir.x+V*dir.y,safe_unit(V,vec3f(0,-1,0)));
  return ClothGeom(h,axis,residual,delta);
}
fn cloth_geometry(uv:vec2f)->ClothGeom {
  // First and second fundamental forms on the sewn surface, with coordinates in metres.
  let e=.0032;let c=clamp(uv,vec2f(e),vec2f(1.-e));
  let p=mantle(c.x,c.y);let u0=mantle(c.x-e,c.y); let u1=mantle(c.x+e,c.y);
  let v0=mantle(c.x,c.y-e);let v1=mantle(c.x,c.y+e);
  let cross_diff=(mantle(c.x+e,c.y+e)-mantle(c.x+e,c.y-e)-mantle(c.x-e,c.y+e)+mantle(c.x-e,c.y-e));
  let n=safe_unit(cross(v1-v0,u1-u0),vec3f(0,0,1));
  let residual=dot(p-cut_mantle(c.x,c.y),cloth_normal(c));
  return principal_forms(p,u0,u1,v0,v1,cross_diff,e,n,residual);
}

fn mantle_silk(uv:vec2f, id:u32, n:vec3f, warp:vec3f, v:vec3f, l:vec3f,
               sh:f32, pitch:f32, braid:f32, lining:bool)->vec3f {
  // The laid cord follows the cut hem. Scale its millimetre chart along the narrow stole separately.
  let width=select(.72,.046,id==3u);
  let mm=vec2f(uv.x*width*1000.,(uv.y-.91)*280.);
  // Undo the study chart's shear so the embroidery stays at the hem all around the garment.
  let border_chart=vec2f(mm.x-.18*mm.y,.22*mm.x+mm.y)/1.0396;
  let border=cs_border(border_chart,pitch*1000.);
  let gold=max(border.gold,braid);
  let frame_local=transpose(openpbr_frame(n,warp));
  let wo=frame_local*v;
  let wi=frame_local*l;
  let fill=frame_local*normalize(vec3f(.46,.63,.62));
  let float_phase=(mm.x/.38-mm.y/.34)/3.;
  let resolved=1.-smoothstep(.16,.50,pitch/.34e-3);
  let mask=.57+.27*cos(OP_TAU*float_phase)*resolved;
  var yarn=woven_defaults();
  yarn.warp_color=vec3f(.032,.081,.21);
  yarn.weft_color=vec3f(.142,.037,.126);
  if lining {
    yarn.warp_color=vec3f(.071,.029,.061);
    yarn.weft_color=vec3f(.143,.057,.080);
  }
  yarn.sheen_color=vec3f(.13,.17,.24);
  let sky=vec3f(.019,.028,.064)*(.65+.35*n.y);
  let silk=sky+min(vec3f(2),woven_eval(yarn,wo,wi,mask))*max(wi.z,0.)*sh*vec3f(1.68,2.,2.26)
              +min(vec3f(2),woven_eval(yarn,wo,fill,mask))*max(fill.z,0.)*vec3f(.91,.84,.95);
  let refl=reflect(-v,n);
  let bank=smoothstep(-.37,.68,refl.y);
  let metal=op_f82_fresnel(vec3f(.81,.43,.107),vec3f(.98,.77,.42),saturate(dot(n,v)));
  return mix(silk,metal*(.26+.73*bank)+sh*pow(saturate(dot(n,safe_unit(l+v,n))),24.)*.9,gold);
}
