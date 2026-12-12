{{STONE_PBR}}
{{GLASS}}
{{CORE}}
{{CUT}}
{{MATERIAL}}
{{MOLTEN}}
{{SOCKET_CUT}}
{{PART}}
{{BSDF}}
{{RIG}}
{{RAY_BOUNDS}}

struct VolCell { d: f32 }

@group(1) @binding(0) var<storage,read> VolField: array<VolCell>;
@group(1) @binding(1) var<storage,read> RayGrid: array<RayCell>;
@group(2) @binding(0) var StoneHdr: texture_2d<f32>;
@group(2) @binding(1) var vis_tex: texture_2d<u32>;

const FAR = 80.;
const FLOOR_Y = -.441;
const PATH_VERTICES = 3u;
const HEAD_CENTER = vec3f(-.06,2.08,.73);

struct Hit { t: f32, id: u32 }
struct SurfaceHit {
  p: vec3f,
  n: vec3f,
  cavity: f32,
  wear: f32,
  id: u32,
}

@vertex fn vs_transport(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
  let p = array(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3));
  return vec4f(p[i],0.,1.);
}

fn head_cell(i: vec3i) -> f32 {
  let p = vec3u(clamp(i,vec3i(0),vec3i(127)));
  return VolField[p.x+128u*(p.y+128u*p.z)].d;
}

fn head_corners(i: vec3i) -> mat2x4f {
  return mat2x4f(
    vec4f(head_cell(i),head_cell(i+vec3i(1,0,0)),head_cell(i+vec3i(0,1,0)),head_cell(i+vec3i(1,1,0))),
    vec4f(head_cell(i+vec3i(0,0,1)),head_cell(i+vec3i(1,0,1)),head_cell(i+vec3i(0,1,1)),head_cell(i+1))
  );
}

fn head_chart(p: vec3f) -> vec3f {
  // Identical centred trilinear chart to vc_sample in the primary volume draw.
  return (p-HEAD_MIN)/(HEAD_MAX-HEAD_MIN)*128.-.5;
}

fn head_distance(p: vec3f) -> f32 {
  let q = head_chart(p);
  let c = head_corners(vec3i(floor(q)));
  let w = fract(q);
  let a = mix(c[0].xz,c[0].yw,w.x);
  let b = mix(c[1].xz,c[1].yw,w.x);
  let yz = mix(a,b,w.z);
  return mix(yz.x,yz.y,w.y);
}

fn head_gradient(p: vec3f) -> vec3f {
  let q = head_chart(p);
  let c = head_corners(vec3i(floor(q)));
  let w = fract(q);
  let x0 = mix(c[0].xz,c[0].yw,w.x);
  let x1 = mix(c[1].xz,c[1].yw,w.x);
  let yz = mix(x0,x1,w.z);
  let dx = mix(c[0].yw-c[0].xz,c[1].yw-c[1].xz,w.z);
  let dz = x1-x0;
  return vec3f(mix(dx.x,dx.y,w.y),yz.y-yz.x,mix(dz.x,dz.y,w.y))/(HEAD_MAX-HEAD_MIN);
}
fn span(o: vec3f, inv: vec3f, lo: vec3f, hi: vec3f) -> vec2f {
  let a = (lo-o)*inv;
  let b = (hi-o)*inv;
  let entry = min(a,b);
  let exit = max(a,b);
  return vec2f(max(entry.x,max(entry.y,entry.z)),min(exit.x,min(exit.y,exit.z)));
}

fn body_distance(p: vec3f, ignore: u32) -> Hit {
  let cell = vec3u(clamp(floor((p-GRID_MIN)/CELL_SIZE),vec3f(0),vec3f(GRID_SIZE-1)));
  let data = RayGrid[grid_index(cell)];
  let lower = select(data.distance,data.runner_up,data.nearest==ignore)-distance(p,cell_center(cell));
  if lower > .016 { return Hit(lower,MISS); }
  var nearest = Hit(NEAR_LIMIT,MISS);
  let masks = vec3u(data.mask0,data.mask1,data.mask2);
  for (var group = 0u; group < 3u; group++) {
    var mask = masks[group];
    if ignore>>5u == group { mask &= ~(1u << (ignore&31u)); }
    while mask != 0u {
      let id = group*32u+firstTrailingBit(mask);
      mask &= mask-1u;
      var d = geometry_distance(p,id);
      // Removal can only shrink the occupied volume, so the original grid
      // masks and exterior lower bounds still cover every carved hit.
      if carving() && id<LEFT_EYE && d<.0005 {
        d = fracture_step(d,1.,rock_cut(p,id).height);
      }
      if d < nearest.t { nearest = Hit(d,id); }
    }
  }
  return nearest;
}

fn ray_hit(o: vec3f, d: vec3f, start: f32, limit: f32, floor_visible: bool, ignore: u32) -> Hit {
  var result = Hit(limit,MISS);
  if floor_visible && d.y < -1e-5 {
    let t = (FLOOR_Y-o.y)/d.y;
    if t >= start && t < limit { result = Hit(t,FLOOR); }
  }
  let inv = 1./select(vec3f(1e-9),d,abs(d)>vec3f(1e-9));
  let hull = span(o,inv,GRID_MIN,GRID_MIN+CELL_SIZE*vec3f(GRID_SIZE));
  let head = span(o,inv,HEAD_MIN+HEAD_PAD,HEAD_MAX-HEAD_PAD);
  let end = min(hull.y,result.t);
  let cut_on = carving();
  var t = max(start,hull.x);
  for (var step = 0u; step < select(104u,512u,cut_on) && t < end; step++) {
    let p = o+t*d;
    let body = body_distance(p,ignore);
    var advance = body.t;
    var id = body.id;
    var cell_limit = FAR;
    if head.x < head.y {
      if t < head.x {
        advance = min(advance,max(head.x-t,.0003));
      } else if t < head.y {
        var field = head_distance(p);
        if cut_on {
          // Each partial of a trilinear interpolant is a convex combination
          // of four edge slopes. The cell bound applies only to its exit.
          let q = head_chart(p);
          let i = floor(q+sign(d)*.000015);
          let c = head_corners(vec3i(i));
          let dx = max(abs(c[0].yw-c[0].xz),abs(c[1].yw-c[1].xz));
          let dy = max(abs(c[0].zw-c[0].xy),abs(c[1].zw-c[1].xy));
          let dz = abs(c[1]-c[0]);
          let slope = 128.*vec3f(max(dx.x,dx.y),max(dy.x,dy.y),max(max(dz.x,dz.y),max(dz.z,dz.w)))/(HEAD_MAX-HEAD_MIN);
          let lip = max(1.,length(slope));
          field = fracture_step(field,lip,rock_cut(p,HEAD).height);
          let exit_t = (i+select(vec3f(0),vec3f(1),d>vec3f(0))-q)*(HEAD_MAX-HEAD_MIN)*inv/128.;
          let exits = select(vec3f(FAR),exit_t,abs(d)>vec3f(1e-9));
          cell_limit = max(.000001,min(exits.x,min(exits.y,exits.z)));
        }
        if field < advance { advance = field; id = HEAD; }
      }
    }
    if advance < select(.00065,.000095,cut_on) && id != MISS { return Hit(t,id); }
    // The analytic pieces are unit Lipschitz. The sampled head follows the
    // original volume tracer's conservative scale through edited voxels.
    if cut_on {
      t += min(cell_limit,max(.000001,advance));
      continue;
    }
    t += max(advance*select(.92,.55,id==HEAD),.00033);
  }
  return result;
}

struct FieldGradient { d: f32, g: vec3f }

fn plane_gradient(q: vec3f, plane: vec4f) -> FieldGradient {
  let projection = dot(q,plane.xyz);
  return FieldGradient(abs(projection)-plane.w,select(-plane.xyz,plane.xyz,projection>0.));
}

fn choose_max(a: FieldGradient, b: FieldGradient) -> FieldGradient {
  if a.d >= b.d { return a; }
  return b;
}

fn smooth_max_gradient(a: FieldGradient, b: FieldGradient, k: f32) -> FieldGradient {
  let w = saturate(.5+.5*(a.d-b.d)/k);
  return FieldGradient(mix(b.d,a.d,w)+k*w*(1.-w),mix(b.g,a.g,w));
}

fn block_gradient(p: vec3f, id: u32) -> vec3f {
  let row = RayBlocks[id];
  let q = p-row.center_radius.xyz;
  let flat = choose_max(plane_gradient(q,row.planes[0]),
                         choose_max(plane_gradient(q,row.planes[1]),plane_gradient(q,row.planes[2])));
  let chamfer = choose_max(choose_max(plane_gradient(q,row.planes[3]),plane_gradient(q,row.planes[4])),
                            choose_max(plane_gradient(q,row.planes[5]),plane_gradient(q,row.planes[6])));
  let flanks = choose_max(plane_gradient(q,row.planes[7]),plane_gradient(q,row.planes[8]));
  let corners = choose_max(plane_gradient(q,row.planes[9]),plane_gradient(q,row.planes[10]));
  let k = row.width.x;
  let surface = smooth_max_gradient(smooth_max_gradient(flat,chamfer,k),smooth_max_gradient(flanks,corners,k),k);
  let radius = length(q);
  return choose_max(surface,FieldGradient(radius-row.center_radius.w,q/max(radius,1e-6))).g;
}

fn surface_gradient(p: vec3f, id: u32) -> vec3f {
  if id < LEFT_EYE { return block_gradient(p,id); }
  if id == HEAD { return head_gradient(p); }
  let k = array(vec3f(1,-1,-1),vec3f(-1,-1,1),vec3f(-1,1,-1),vec3f(1,1,1));
  var g = vec3f(0);
  for (var i=0u; i<4u; i++) { g += k[i]*geometry_distance(p+.0014*k[i],id); }
  return g;
}

fn world_surface(o: vec3f, d: vec3f, hit: Hit) -> SurfaceHit {
  let p = o+hit.t*d;
  if hit.id >= FLOOR { return SurfaceHit(p,vec3f(0,1,0),0.,0.,hit.id); }
  if carving() && (hit.id<LEFT_EYE || hit.id==HEAD) {
    let e = vec2f(.00015,0);
    let grad_cut = vec3f(rock_cut(p+e.xyy,hit.id).height-rock_cut(p-e.xyy,hit.id).height,
                         rock_cut(p+e.yxy,hit.id).height-rock_cut(p-e.yxy,hit.id).height,
                         rock_cut(p+e.yyx,hit.id).height-rock_cut(p-e.yyx,hit.id).height)/(2.*e.x);
    var base: f32;
    var ng: vec3f;
    if hit.id==HEAD { base = head_distance(p); ng = 128.*head_gradient(p); }
    else { base = block_distance(p,hit.id); ng = block_gradient(p,hit.id); }
    let g = ng+grad_cut;
    return SurfaceHit(p,select(-d,normalize(g),dot(g,g)>1e-10),max(0.,-base),0.,hit.id);
  }
  let g = surface_gradient(p,hit.id);
  let n = select(-d,normalize(g),dot(g,g)>1e-10);
  var cavity = .16;
  if hit.id == HEAD { cavity = saturate((.047-head_distance(p+.047*n))/.047); }
  return SurfaceHit(p,n,cavity,.24,hit.id);
}
fn unpack_normal(a: vec2f) -> vec3f {
  let v = a*2.-1.;
  let z = 1.-abs(v.x)-abs(v.y);
  let xy = select(v,(1.-abs(v.yx))*select(vec2f(-1),vec2f(1),v>=vec2f(0)),z<0.);
  return normalize(vec3f(xy,z));
}

fn primary_id(id: u32) -> u32 {
  if id == MISS { return MISS; }
  if id == 0x77770001u { return HEAD; }
  switch id>>24u {
    case 0u: { return id&0xffffffu; }
    case 1u: { return LEFT_EYE+(id&0xffffffu); }
    default: { return DAIS; }
  }
}

fn fire_seams(p: vec3f, n: vec3f, id: u32) -> f32 {
  if id == HEAD {
    let a = p-vec3f(-.06,2.08,.73);
    let y = a.y-.067*a.x;
    let z = a.z-.085*a.x;
    let slit = abs(a.x+.067*a.y+.19*y-.076);
    return (1.-smoothstep(.009,.018,slit))*smoothstep(.323,.371,y)*smoothstep(.16,.24,z);
  }
  let x = abs(p.x);
  let y = p.y+.43*x+.12*p.z;
  let seam = min(abs(y-1.947),min(abs(y-1.641),abs(y-1.345)));
  return smoothstep(.26,.40,x)*(1.-smoothstep(.57,.73,x))
         *smoothstep(.23,.38,p.z)*(1.-smoothstep(.44,.52,p.z))
         *(1.-smoothstep(.005,.029,seam))*smoothstep(-.12,.28,n.y);
}

fn part_random(key: u32) -> f32 { return f32(continuum_hash(key)>>8u)/16777216.; }

fn part_offset(seed: u32) -> vec3f {
  return 2.7*(vec3f(part_random(seed+1u),part_random(seed+2u),part_random(seed+3u))-.5);
}

fn head_frame() -> mat3x3f {
  let x = normalize(vec3f(1,.067,.085));
  let z = normalize(cross(x,vec3f(0,1,0)));
  let pitch = {{SIGNALS}}().z;
  let up = vec3f(0,cos(pitch),-sin(pitch));
  let front = vec3f(0,sin(pitch),cos(pitch));
  return mat3x3f(vec3f(1,0,0),up,front)*mat3x3f(x,cross(z,x),z);
}

struct RockFrame { center: vec3f, radius: f32, axes: mat3x3f }
fn rock_frame(id: u32) -> RockFrame {
  if id==HEAD { return RockFrame(HEAD_CENTER,.46,head_frame()); }
  let row = RayBlocks[id];
  let x = normalize(row.planes[0].xyz);
  let b = row.planes[1].xyz;
  let y = normalize(b-x*dot(b,x));
  let z = cross(x,y);
  return RockFrame(row.center_radius.xyz,.5*(row.planes[0].w+row.planes[2].w),
                   mat3x3f(x,y,z*sign(dot(z,row.planes[2].xyz))));
}
fn carving() -> bool {
  return round({{PRESET}}())==9. || {{VOLUME_CONTROLS}}().x>.5 && round({{PRESET}}())==6. && {{CONTROLS}}().y==2.;
}
fn cut_scale(radius: f32) -> f32 { return clamp(.90*radius,.090,.52); }
fn rock_cut(p: vec3f,id: u32) -> FractureCut {
  let rock = rock_frame(id);
  let seed = u32({{CONTROLS}}().x)^continuum_hash(id*2654435761u+17u);
  let local = transpose(rock.axes)*(p-rock.center);
  if id==HEAD && round({{PRESET}}())==9. {
    let side = u32(local.x>0.);
    let origin = transpose(rock.axes)*({{EMBER_CENTER}}(side)-rock.center);
    return socket_cut(local,origin);
  }
  return fracture_cut(local,cut_scale(rock.radius),seed);
}

fn material(hit: SurfaceHit, cone_w: f32, view: vec3f, variant: u32, primary: bool) -> StoneSurface {
  let p = hit.p;
  let n = hit.n;
  let footprint = continuum_fp_from_cone(cone_w,n,view);
  let fp = sqrt(footprint.width_m*footprint.min_axis_m);
  if hit.id == LEFT_EYE || hit.id == RIGHT_EYE {
    let side = hit.id-LEFT_EYE;
    let q = p-{{EMBER_CENTER}}(side);
    var emit = 1.9*{{EYE_EMISSION}}(q);
    if round({{PRESET}}())==6. && !carving() { emit = smoothstep(0.,.20,{{LAVA_FILL}}())*molten_eye(q,fp,{{LAVA_FILL}}(),side); }
    if round({{PRESET}}())==9. {
      let signal = {{SIGNALS}}();
      let pitch = signal.z;
      let rest = vec3f(q.x,cos(pitch)*q.y-sin(pitch)*q.z,sin(pitch)*q.y+cos(pitch)*q.z);
      emit = socket_ember(rest,fp,side,signal.xy);
      return StoneSurface(vec3f(.0034,.0041,.0051),n,.12,0.,.50,0.,0.,emit,1.,vec3f(0));
    }
    return StoneSurface(vec3f(0),n,1.,0.,0.,0.,0.,emit,1.,vec3f(0));
  }
  if hit.id == FLOOR || hit.id == DAIS {
    var cuts = 1.;
    if hit.id == DAIS { cuts = {{CUTS}}(p,p); }
    let grain = grain3(p*16.)+.36*grain3(p*47.)*bl_octave_weight(47.,fp,1.);
    let slab = mix(vec3f(.088,.092,.096),vec3f(.139,.140,.142),grain*.76);
    let ground = mix(vec3f(.046,.050,.057),vec3f(.086,.090,.096),grain*.75);
    let mortar = mix(vec3f(.042,.049,.057),vec3f(.066,.070,.075),grain);
    let ash = select(1.,.46,round({{PRESET}}())==6.);
    let base = ash*mix(mortar,select(ground,slab,hit.id==DAIS),smoothstep(.001,.031,cuts));
    let norm = normalize(n+.022*vec3f(sin(53.*p.x+sin(12.*p.z)),0,sin(42.*p.z+sin(14.*p.x))));
    return StoneSurface(base,norm,.83,0.,.38,0.,0.,vec3f(0),1.,vec3f(0));
  }
  if round({{PRESET}}()) >= 6. {
    let ctl = {{CONTROLS}}();
    // Keep all 32 seed bits: a float control would alias distinct histories.
    // Only the rest-space lookup changes; every stone reads the same two donors.
    let rock_seed = u32(ctl.x)^continuum_hash(hit.id*2654435761u+17u);
    let rock = rock_frame(hit.id);
    let radius = rock.radius;
    let frame_ws = rock.axes;
    let center = rock.center;
    let local = transpose(frame_ws);
    let local_fp = MaterialFootprint(local*footprint.dx_m,local*footprint.dy_m,
                                     footprint.width_m,footprint.min_axis_m);
    var surface = part_surface(local*(p-center),local*n,local*vec3f(0,-1,0),
                               local_fp,ctl,rock_seed,radius,hit.id==HEAD,select(-1.,hit.cavity,carving()));
    surface.normal = frame_ws*surface.normal;
    surface.flake = frame_ws*surface.flake;
    return surface;
  }
  let fire = select(0.,fire_seams(p,n,hit.id),variant==4u);
  let site = StoneSite(p,n,fp,.6,hit.cavity,hit.wear,0.,0.,fire);
  return volcanic_surface(site,variant,primary);
}

fn ray_origin(hit: SurfaceHit, d: vec3f) -> vec3f {
  if carving() { return hit.p+hit.n*.00055+d*.00012; }
  let bump = select(.0029,.0052,hit.id==HEAD);
  return hit.p + hit.n*bump + d*.0008;
}

fn departed_block(hit: SurfaceHit, d: vec3f) -> u32 {
  // The planes, spherical cap and smooth maxima form a convex intersection.
  // An outward ray cannot return to its own slab, even when sliding past a
  // long nearly parallel face; other slabs and the concave head still test.
  return select(MISS,hit.id,!carving() && hit.id<LEFT_EYE && dot(hit.n,d)>.035);
}

fn reflectance(s: StoneSurface) -> vec3f {
  return vec3f(.08*s.specular);
}

// Gel the overhead softbox and rake for tumbled glass only. Both light
// sampling and reflected rays must see the same angular transmission.
fn studio_gel(d: vec3f) -> vec3f {
  if round({{PRESET}}()) != 6. { return vec3f(1.); }
  return mix(vec3f(.86,.94,1.),vec3f(.36,.49,.66),smoothstep(.32,.87,d.y));
}

fn direct_studio(hit: SurfaceHit, s: StoneSurface, wo: vec3f, xi: vec4f, fp: f32, primary: bool, rough_host: bool) -> vec3f {
  // These probabilities are proportional to box radiance times chart area
  // with a floor for the narrow rim and fill strip.
  var i = 0u;
  var probability = .37;
  if xi.w >= .37 { i = 1u; probability = .49; }
  if xi.w >= .86 { i = 2u; probability = .06; }
  if xi.w >= .92 { i = 3u; probability = .08; }
  let box = softbox(i);
  let uv = (2.*xi.yz-1.)*box.aperture;
  let unnormalized = box.axis+uv.x*box.across+uv.y*box.up;
  let l = normalize(unnormalized);
  let nl = max(0.,dot(s.normal,l));
  if (nl == 0. && dot(s.flake,l) <= 0.) || dot(hit.n,l) <= 0. { return vec3f(0); }
  let light = studio_gel(l)*box_radiance(box,l);
  let cos_theta = dot(box.axis,l);
  let inv_pdf = (4.*box.aperture.x*box.aperture.y/probability)*cos_theta*cos_theta*cos_theta;
  if ray_hit(ray_origin(hit,l),l,0.,FAR,false,departed_block(hit,l)).id != MISS { return vec3f(0); }
  let f = op_schlick(reflectance(s),nl);
  var brdf = s.albedo*(1.-f)*.318309886;
  if rough_host {
    // A broad basalt lobe sees the entire softbox. Sampling its solid angle
    // resolves pitted grain without rare bright panel hits in the matte rind.
    let local = transpose(openpbr_frame(s.normal,vec3f(.8,.22,-.17)));
    let v = local*normalize(wo+s.normal*max(.035-dot(wo,s.normal),0.));
    brdf += eval_multiscatter_ggx(v,local*l,vec2f(s.roughness*s.roughness),reflectance(s),vec3f(1));
  } else if round({{PRESET}}()) >= 7. {
    // A wide wood or stone highlight subtends several softboxes. Use
    // their sampled apertures for this portion of the same GGX integral.
    let basis = transpose(openpbr_frame(s.normal,vec3f(.8,.22,-.17)));
    brdf += smoothstep(.10,.35,s.roughness)*continuum_smooth_ggx_lobe(basis*wo,basis*l,s.roughness,reflectance(s));
  }
  if primary && s.scatter > 0. {
    // A sparse mica lobe uses the same window visibility as the base.
    let basis = transpose(openpbr_frame(s.normal,vec3f(.8,.19,-.3)));
    let h = normalize(wo+l);
    if dot(h,s.normal) > .955 {
      let flakes = glint_eval(GlintParams(.24,14.,.13,vec3f(.28)),basis*wo,basis*l,hit.p.xz+.78*hit.p.yy,fp);
      brdf += s.scatter*.010*min(flakes,vec3f(.45));
    }
  }
  if all(s.flake==vec3f(0)) { return light * brdf * (nl*inv_pdf); }
  let host = brdf*nl;
  let response = studio_flake_direct(host,s.flake,reflectance(s),wo,l);
  return light*response*inv_pdf;
}

struct PathResult { light: vec3f, hits: u32 }

fn integrate(first: SurfaceHit, surface: StoneSurface, v: vec3f, fp: f32,
             sample_id: u32, count: u32, key: u32, variant: u32) -> PathResult {
  var hit = first;
  var stone = surface;
  var wo = v;
  var cone_w = fp;
  var spread = fp/max(distance(first.p,frame.eye.xyz),1e-5);
  var energy = vec3f(1);
  var result = vec3f(0);
  var hits = 0u;
  var found_emit = false;
  var found_reflection = false;
  let audit_mode = {{LAVA_AUDIT}}();
  let audit = audit_mode>.5;
  var specular_head_path = false;
  var lava = vec3f(0);
  for (var vertex = 0u; vertex < PATH_VERTICES; vertex++) {
    let xi = strata(sample_id,count,hash_u(key+0x97532acbu*vertex));
    // Shift the BSDF samples per pixel. Share the direct-light sequence
    // across the image so unoccluded matte surfaces do not acquire static.
    let light_xi = strata(sample_id,count,hash_u(0x537e9a17u*(vertex+1u))).wyzx;
    result += energy*stone.emission;
    if audit {
      // Isolate the existing path terms before bloom and display mapping.
      let contribution = energy.r*stone.emission.r;
      if vertex==0u {
        if hit.id==HEAD { lava.r = contribution; }
        if hit.id==LEFT_EYE || hit.id==RIGHT_EYE { lava.g = contribution; }
      } else if specular_head_path && (audit_mode<1.5 || hit.id==HEAD) {
        lava.b += contribution;
      }
    }
    // The composite sockets contain cooled glass that still reflects at rest.
    let terminal_eye = (hit.id==LEFT_EYE || hit.id==RIGHT_EYE) && round({{PRESET}}())!=9.;
    if vertex+1u == PATH_VERTICES || terminal_eye { break; }
    let rough_host = round({{PRESET}}())==6. && {{CONTROLS}}().y==2. &&
                     (hit.id<LEFT_EYE || hit.id==HEAD) && stone.roughness>=.49;
    if rough_host || op_luma(energy*stone.albedo) > .00018 {
      result += energy*direct_studio(hit,stone,wo,light_xi,cone_w,vertex==0u,rough_host);
    }
    let sample = studio_sample_layered(hit.n,stone.normal,stone.albedo,stone.roughness,stone.flake,reflectance(stone),wo,xi);
    if vertex==0u { specular_head_path = hit.id==HEAD && sample.specular; }
    energy *= sample.weight;
    if max(energy.r,max(energy.g,energy.b)) < .000075 { break; }
    let o = ray_origin(hit,sample.d);
    let next = ray_hit(o,sample.d,0.,FAR,true,departed_block(hit,sample.d));
    if next.id == MISS {
      // The panel portion of the diffuse integral uses next-event sampling.
      // The complementary bounce estimator owns the dim continuous fill.
      // The rough host or wide stone/wood lobe already integrated the panel lobe above.
      // Its BSDF ray still owns continuous fill and every subsequent surface bounce.
      if sample.specular {
        if rough_host {
          result += energy*env_fill(sample.d);
        } else {
          let area_weight = select(0.,smoothstep(.10,.35,sample.roughness),round({{PRESET}}())>=7.);
          result += energy*mix(env_fill(sample.d),env_radiance(sample.d),(1.-area_weight)*studio_gel(sample.d));
        }
      }
      else { result += energy*env_fill(sample.d); }
      break;
    }
    hits += 1u << (6u*vertex);
    hit = world_surface(o,sample.d,next);
    wo = -sample.d;
    // Propagate the perpendicular cone before projecting it onto the next face.
    let width = select(1.,sample.roughness,sample.specular);
    cone_w = continuum_advance_cone(cone_w,next.t,spread,width);
    spread += 2.*width*width;
    stone = material(hit,cone_w,wo,variant,false);
    found_emit = found_emit || any(stone.emission > vec3f(1e-4));
    found_reflection = found_reflection || (sample.specular && hit.id != DAIS && hit.id != FLOOR);
  }
  return PathResult(select(result,lava,audit),hits+(u32(found_emit)<<12u)+(u32(found_reflection)<<18u));
}

@fragment fn fs_transport(@builtin(position) px: vec4f) -> @location(0) vec4f {
  let pixel = vec2i(px.xy);
  let packed = textureLoad(StoneHdr,pixel,0);
  if {{AOV_MODE}}u == 1u || round({{PRESET}}()) < 5. { return packed; }
  let h = textureLoad(vis_tex,pixel,0).xy;
  let id = primary_id(h.x);
  let ray = loft_ray(px.xy);
  let t = bitcast<f32>(h.y);
  let variant = u32(clamp(round({{VARIANT}}()),0.,4.));
  let count = 4u*u32(clamp(round({{SAMPLES}}()*.25),1.,8.));
  let audit = {{LAVA_AUDIT}}()>.5;
  let center = frame.eye.xyz+ray*t;
  let n = unpack_normal(packed.xy);
  let view_size = vec2i(textureDimensions(vis_tex));
  let offsets = array(vec2i(-1,0),vec2i(1,0),vec2i(0,-1),vec2i(0,1));
  var edge = id == LEFT_EYE || id == RIGHT_EYE;
  for (var i=0u; i<4u; i++) {
    let q = clamp(pixel+offsets[i],vec2i(0),view_size-1);
    edge = edge || textureLoad(vis_tex,q,0).x != h.x;
  }
  let key = hash_u(u32(pixel.x)+u32(view_size.x)*u32(pixel.y));
  let aa = array(vec2f(-.375,-.125),vec2f(.125,-.375),vec2f(-.125,.375),vec2f(.375,.125));
  var color = vec3f(0);
  var hits = 0u;
  // The capture schedule may take just one original path per submission.
  // Its camera stratum and low-discrepancy sequence still use the full count.
  let batch = u32(round({{PATH_SAMPLE}}()));
  let tap_begin = select(0u,(batch-1u)%4u,batch>0u);
  let tap_end = select(4u,tap_begin+1u,batch>0u);
  let tap_weight = f32(select(count/4u,1u,batch>0u));
  for (var tap=tap_begin; tap<tap_end; tap++) {
    let d = loft_ray(px.xy+aa[tap]);
    var first: SurfaceHit;
    if edge || carving() {
      // Edge taps recast both the etched geometry and the volume, so coverage
      // comes from visibility rather than filtering neighbouring shaded pixels.
      let hit = ray_hit(frame.eye.xyz,d,0.,FAR,true,MISS);
      first = world_surface(frame.eye.xyz,d,hit);
    } else if id == MISS {
      let tf = (FLOOR_Y-frame.eye.y)/min(d.y,-1e-6);
      let surface_id = select(MISS,FLOOR,d.y<0. && tf<FAR);
      first = SurfaceHit(frame.eye.xyz+tf*d,vec3f(0,1,0),0.,0.,surface_id);
    } else {
      // Inside a visible patch the four camera taps meet the same surface.
      // Differentials use the tangent plane and the canonical centre depth.
      let tn = dot(n,ray);
      let denom = dot(n,d);
      let td = t*tn/select(denom,-.02,denom>-.02);
      let p = frame.eye.xyz+clamp(td,t-.025,t+.025)*d;
      let masks = u32(packed.z*1024.);
      first = SurfaceHit(p,n,f32(masks>>5u)/31.,f32(masks&31u)/31.,id);
    }
    let channel = u32(round({{VOLUME_CONTROLS}}().y));
    if carving() && channel>0u && !(channel==6u && round({{PRESET}}())==9.) {
      if first.id<LEFT_EYE || first.id==HEAD {
        var aov = vec3f(0.);
        switch channel {
          case 1u: { aov = vec3f(first.cavity/.096); }
          case 2u: { aov = .5+.5*first.n; }
          case 3u: {
            let cut = rock_cut(first.p,first.id);
            if first.cavity>.0005 { aov[cut.cause] = 1.; }
          }
          case 4u: {
            let l = normalize(vec3f(-.91,.23,.35));
            aov = vec3f(f32(dot(first.n,l)>0. && ray_hit(ray_origin(first,l),l,0.,FAR,false,MISS).id==MISS));
          }
          case 7u: {
            if first.id==HEAD {
              // Independent uncut host field, sampled at the visible carved hit.
              let recess = -head_distance(first.p);
              let fp = distance(frame.eye.xyz,first.p)/(f32(frame.size.y)*abs(frame.view_proj[1][1]));
              let emitter = material(first,fp,-d,variant,true);
              // XOR before AA prevents equal coverage from hiding exchanged taps.
              let lit = any(emitter.emission>vec3f(0));
              aov = vec3f(max(0.,recess)/.040,f32(recess>.001),f32(lit!=(recess>.001)));
            }
          }
          default: { aov = vec3f(1); }
        }
        color += aov*tap_weight;
      }
      continue;
    }
    if first.id == MISS {
      if !audit && channel==0u { color += studio_backdrop(d)*tap_weight; }
      continue;
    }
    var backdrop = 0.;
    if first.id == FLOOR { backdrop = smoothstep(10.,33.,distance(frame.eye.xyz,first.p)); }
    if backdrop >= 1. {
      if !audit && channel==0u { color += studio_backdrop(d)*tap_weight; }
      continue;
    }
    let fp = 2.*distance(frame.eye.xyz,first.p)/(f32(frame.size.y)*abs(frame.view_proj[1][1]));
    // Four primary strata cover a quarter pixel area each. Carry their
    // half-width cone into both the donor lookup and subsequent bounces.
    let tap_width = fp*select(1.,.5,round({{PRESET}}())>=7.);
    let surface = material(first,tap_width,-d,variant,true);
    if channel==6u && round({{PRESET}}())==9. {
      if first.id<LEFT_EYE || first.id==HEAD { color += surface.albedo*tap_weight; }
      continue;
    }
    for (var i=select(tap,batch-1u,batch>0u); i<select(count,batch,batch>0u); i+=4u) {
      if {{LAVA_AUDIT}}()>3.5 {
        let lit = any(surface.emission>vec3f(0));
        color += vec3f(f32(lit && first.id==HEAD),f32(lit && (first.id==LEFT_EYE || first.id==RIGHT_EYE)),f32(lit && first.id<LEFT_EYE));
        continue;
      }
      if {{LAVA_AUDIT}}()>2.5 {
        // Linear emitter RGB / 128 preserves the roar headroom in an sRGB PNG.
        color += surface.emission/128.;
        continue;
      }
      let path = integrate(first,surface,-d,tap_width,i,count,key,variant);
      color += select(mix(path.light,studio_backdrop(d),backdrop),path.light,audit);
      hits += path.hits;
    }
  }
  // Alpha packs four six-bit sample counters for direct HDR readback.
  return vec4f(color/f32(select(count,1u,batch>0u)),f32(hits));
}
