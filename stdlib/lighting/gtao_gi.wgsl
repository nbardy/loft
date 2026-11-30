@group(2) @binding(0) var hdr_tex: texture_2d<f32>;
@group(2) @binding(1) var vis_tex: texture_2d<u32>;

@vertex
fn vs_gtao(@builtin(vertex_index) i: u32) -> @builtin(position) vec4<f32> {
  let p = array(vec2<f32>(-1,-1), vec2<f32>(3,-1), vec2<f32>(-1,3));
  return vec4<f32>(p[i], 0, 1);
}

// w holds ray distance in metres. Zero marks missing or legacy visibility.
fn gtao_sample(px: vec2<i32>) -> vec4<f32> {
  let hit = textureLoad(vis_tex, px, 0).xy;
  let d = bitcast<f32>(hit.y);
  if hit.x == LOFT_EMPTY || !(d > 0.0 && d < 1e5) { return vec4<f32>(0); }
  return vec4<f32>(frame.eye.xyz + loft_ray(vec2<f32>(px) + 0.5) * d, d);
}

fn gtao_tangent(p: vec3<f32>, px: vec2<i32>, stride: vec2<i32>, limit: vec2<i32>) -> vec3<f32> {
  let l = gtao_sample(clamp(px - stride, vec2<i32>(0), limit));
  let r = gtao_sample(clamp(px + stride, vec2<i32>(0), limit));
  let dl = p - l.xyz;
  let dr = r.xyz - p;
  let left = l.w > 0.0 && all(px - stride >= vec2<i32>(0));
  let right = r.w > 0.0 && all(px + stride <= limit);
  if left && (!right || dot(dl, dl) < dot(dr, dr)) { return dl; }
  return select(vec3<f32>(0), dr, right);
}

fn gtao_arc(h: f32, n: f32) -> f32 {
  return 0.25 * (-cos(2.0*h-n) + cos(n) + 2.0*h*sin(n));
}

fn gtao_color(pos: vec4<f32>) -> vec4<f32> {
  let limit = vec2<i32>(textureDimensions(hdr_tex)) - 1;
  let px = clamp(vec2<i32>(pos.xy), vec2<i32>(0), limit);
  let hdr = textureLoad(hdr_tex, px, 0);
  if {{AOV_MODE}}u == 1u { return hdr; }
  let center = gtao_sample(px);
  if center.w <= 0.0 { return hdr; }
  let p = center.xyz;
  let rd = loft_ray(pos.xy);
  let view = -rd;
  let cr = cross(gtao_tangent(p, px, vec2<i32>(1,0), limit), gtao_tangent(p, px, vec2<i32>(0,1), limit));
  var n = view;
  if dot(cr, cr) >= 1e-18 { n = normalize(cr) * select(-1.0, 1.0, dot(cr, view) >= 0.0); }
  let ray_dx = loft_ray(pos.xy + vec2<f32>(1,0)) - rd;
  let right = normalize(ray_dx - view * dot(ray_dx, view));
  let up = normalize(cross(view, right));
  let radius = max(f32({{RADIUS}}), 1e-3);
  let rad_px = clamp(radius / max(length(ray_dx)*center.w, 1e-5), 3.0, 32.0);
  let ign = fract(52.9829189 * fract(dot(vec2<f32>(px), vec2<f32>(0.06711056, 0.00583715))));
  let jitter = fract(52.9829189 * fract(dot(vec2<f32>(px) + vec2<f32>(17.0, 31.0), vec2<f32>(0.06711056, 0.00583715))));
  var ao_sum = 0.0;
  var ao_norm = 0.0;
  var bent = vec3<f32>(0);
  for (var s = 0u; s < 3u; s++) {
    let phi = (ign + f32(s) * 0.33333334) * 3.14159265;
    let dir = vec2<f32>(cos(phi), sin(phi));
    let tangent = right*dir.x - up*dir.y;
    let ortho = normalize(cross(view, tangent));
    let proj = n - ortho*dot(n, ortho);
    let weight = max(length(proj), 1e-5);
    let angle = select(-1.0, 1.0, dot(proj,tangent) >= 0.0) * acos(clamp(dot(proj,view)/weight,-1.0,1.0));
    var horizon = vec2<f32>(-1);
    for (var side = 0u; side < 2u; side++) {
      let sign_dir = select(-dir, dir, side == 1u);
      for (var k = 0u; k < 4u; k++) {
        let u = (f32(k) + 0.45 + 0.35*jitter)*0.25;
        let q = gtao_sample(clamp(px + vec2<i32>(round(sign_dir * max(1.0, u*u*rad_px))), vec2<i32>(0), limit));
        let delta = q.xyz - p;
        let d = length(delta);
        if q.w == 0.0 || d < 1e-4 || d > radius*1.15 { continue; }
        let f = clamp((radius*1.15-d)/max(radius*0.70,1e-4), 0.0, 1.0);
        horizon[side] = max(horizon[side], mix(-1.0, dot(delta/d,view), f*f));
      }
    }
    // Small 2.3-degree angular bias suppresses ray-march iso-contour self-occlusion on smooth surfaces.
    let h = acos(clamp(horizon, vec2<f32>(-1), vec2<f32>(1))) + vec2<f32>(0.04);
    let h1 = max(-h.x, angle-1.57079633);
    let h2 = min(h.y, angle+1.57079633);
    // Normalize by exact unoccluded slice integral (cos(n) + n*sin(n)) to prevent grazing-angle darkening and 2-slice variance.
    let unocc = max(cos(angle) + angle*sin(angle), 1e-5);
    ao_sum += weight * max(gtao_arc(h1,angle) + gtao_arc(h2,angle), 0.0);
    ao_norm += weight * unocc;
    let mid = (h1+h2)*0.5;
    bent += weight*(view*cos(mid) + tangent*sin(mid));
  }
  let ao = clamp(ao_sum / max(ao_norm, 1e-5), 0.06, 1.0);
  if length(bent) > 1e-4 { n = normalize(mix(n,normalize(bent),0.72)); }
  let hdr_pos = max(hdr.rgb, vec3<f32>(0));
  let hot = smoothstep(1.2, 3.0, dot(hdr_pos,vec3<f32>(0.2126,0.7152,0.0722)));
  let visibility = mix(mix(1.0,ao,clamp(f32({{STRENGTH}}),0.0,1.0)),1.0,hot);
  let sky = vec3<f32>(f32({{SKY_R}}),f32({{SKY_G}}),f32({{SKY_B}}));
  let ground = vec3<f32>(f32({{GROUND_R}}),f32({{GROUND_G}}),f32({{GROUND_B}}));
  let gi = mix(ground,sky,0.5+0.5*n.y)*(0.28+0.72*visibility)*(1.0-hot);
  let albedo = hdr_pos / (1.0+hdr_pos);
  return vec4<f32>(max(hdr.rgb*visibility + albedo*gi*max(f32({{GI_BOUNCE}}),0.0), vec3<f32>(0)), hdr.a);
}

@fragment fn fs_gtao(@builtin(position) pos: vec4f) -> @location(0) vec4f {return gtao_color(pos);}
