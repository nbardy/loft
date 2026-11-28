let sun = normalize(frame.sun.xyz);
  let hi = max(vec2<i32>(frame.size.xy) - vec2<i32>(1, 1), vec2<i32>(0, 0));
  let p0 = clamp(vec2<i32>(px), vec2<i32>(0, 0), hi);
  let p_n = clamp(p0 + vec2<i32>(0, -1), vec2<i32>(0, 0), hi);
  let p_s = clamp(p0 + vec2<i32>(0, 1), vec2<i32>(0, 0), hi);
  let p_w = clamp(p0 + vec2<i32>(-1, 0), vec2<i32>(0, 0), hi);
  let p_e = clamp(p0 + vec2<i32>(1, 0), vec2<i32>(0, 0), hi);
  let v_c = textureLoad(vis_tex, p0, 0).x != LOFT_EMPTY;
  let v_n = textureLoad(vis_tex, p_n, 0).x != LOFT_EMPTY;
  let v_s = textureLoad(vis_tex, p_s, 0).x != LOFT_EMPTY;
  let v_w = textureLoad(vis_tex, p_w, 0).x != LOFT_EMPTY;
  let v_e = textureLoad(vis_tex, p_e, 0).x != LOFT_EMPTY;
  if !(v_c || v_n || v_s || v_w || v_e) {
    return vec4<f32>({{FILM}}({{SKY}}(loft_ray(pos.xy), sun)), 1.0);
  }
  var p5 = array<vec2<i32>, 5>(p0, p_n, p_s, p_w, p_e);
  var v5 = array<u32, 5>(select(0u, 1u, v_c), select(0u, 1u, v_n), select(0u, 1u, v_s), select(0u, 1u, v_w), select(0u, 1u, v_e));
  var ldr5: array<vec3<f32>, 5>;
  var lum5: array<f32, 5>;
  let luma_w = vec3<f32>(0.299, 0.587, 0.114);
  for (var i = 0u; i < 5u; i++) {
    let q = p5[i];
    var hdr_c = vec3<f32>(0.0);
    if v5[i] != 0u {
      hdr_c = textureLoad(hdr_tex, q, 0).rgb;
    } else {
      hdr_c = {{SKY}}(loft_ray(vec2<f32>(q) + 0.5), sun);
    }
    let ldr = {{FILM}}(hdr_c);
    ldr5[i] = ldr;
    lum5[i] = dot(sqrt(max(ldr, vec3<f32>(0.0))), luma_w);
  }
  let l_c = lum5[0];
  let l_n = lum5[1];
  let l_s = lum5[2];
  let l_w = lum5[3];
  let l_e = lum5[4];
  let l_min = min(l_c, min(min(l_n, l_s), min(l_w, l_e)));
  let l_max = max(l_c, max(max(l_n, l_s), max(l_w, l_e)));
  let l_range = l_max - l_min;
  if l_range < max(0.0312, l_max * 0.125) {
    return vec4<f32>(ldr5[0], 1.0);
  }
  var d_off = array<vec2<i32>, 4>(
    vec2<i32>(-1, -1), vec2<i32>(1, -1), vec2<i32>(-1, 1), vec2<i32>(1, 1)
  );
  var lum_d: array<f32, 4>;
  for (var i = 0u; i < 4u; i++) {
    let q = clamp(p0 + d_off[i], vec2<i32>(0, 0), hi);
    var hdr_c = vec3<f32>(0.0);
    if textureLoad(vis_tex, q, 0).x != LOFT_EMPTY {
      hdr_c = textureLoad(hdr_tex, q, 0).rgb;
    } else {
      hdr_c = {{SKY}}(loft_ray(vec2<f32>(q) + 0.5), sun);
    }
    let ldr = {{FILM}}(hdr_c);
    lum_d[i] = dot(sqrt(max(ldr, vec3<f32>(0.0))), luma_w);
  }
  let l_nw = lum_d[0];
  let l_ne = lum_d[1];
  let l_sw = lum_d[2];
  let l_se = lum_d[3];
  let l_ns = l_n + l_s;
  let l_we = l_w + l_e;
  let l_n_corners = l_nw + l_ne;
  let l_s_corners = l_sw + l_se;
  let l_w_corners = l_nw + l_sw;
  let l_e_corners = l_ne + l_se;
  let edge_h = abs(-2.0 * l_w + l_w_corners) + abs(-2.0 * l_c + l_ns) * 2.0 + abs(-2.0 * l_e + l_e_corners);
  let edge_v = abs(-2.0 * l_n + l_n_corners) + abs(-2.0 * l_c + l_we) * 2.0 + abs(-2.0 * l_s + l_s_corners);
  let is_horiz = edge_h >= edge_v;
  let l_avg = (2.0 * (l_ns + l_we) + l_n_corners + l_s_corners) * (1.0 / 12.0);
  let sub_raw = clamp(abs(l_avg - l_c) / l_range, 0.0, 1.0);
  let sub_s = (-2.0 * sub_raw + 3.0) * sub_raw * sub_raw;
  let sub_blend = sub_s * sub_s * 0.75;
  let l_neg = select(l_w, l_n, is_horiz);
  let l_pos = select(l_e, l_s, is_horiz);
  let g_neg = abs(l_neg - l_c);
  let g_pos = abs(l_pos - l_c);
  let steep_neg = g_neg >= g_pos;
  let grad_scaled = 0.25 * max(g_neg, g_pos);
  let l_edge = 0.5 * (l_c + select(l_pos, l_neg, steep_neg));
  let perp_step = select(
    select(vec2<i32>(1, 0), vec2<i32>(-1, 0), steep_neg),
    select(vec2<i32>(0, 1), vec2<i32>(0, -1), steep_neg),
    is_horiz
  );
  let ldr_perp = select(
    select(ldr5[4], ldr5[3], steep_neg),
    select(ldr5[2], ldr5[1], steep_neg),
    is_horiz
  );
  let tang_step = select(vec2<i32>(0, 1), vec2<i32>(1, 0), is_horiz);
  let l_ta_n = select(l_n, l_w, is_horiz);
  let l_tb_n = select(select(l_ne, l_nw, steep_neg), select(l_sw, l_nw, steep_neg), is_horiz);
  let l_ta_p = select(l_s, l_e, is_horiz);
  let l_tb_p = select(select(l_se, l_sw, steep_neg), select(l_se, l_ne, steep_neg), is_horiz);
  var l_end_n = 0.5 * (l_ta_n + l_tb_n) - l_edge;
  var l_end_p = 0.5 * (l_ta_p + l_tb_p) - l_edge;
  var done_n = abs(l_end_n) >= grad_scaled;
  var done_p = abs(l_end_p) >= grad_scaled;
  var dist_n = 1.0;
  var dist_p = 1.0;
  var step_d = array<i32, 4>(2, 3, 5, 8);
  for (var k = 0u; k < 4u; k++) {
    if done_n && done_p { break; }
    let sd = step_d[k];
    if !done_n {
      dist_n = f32(sd);
      let qa = clamp(p0 - tang_step * sd, vec2<i32>(0, 0), hi);
      let qb = clamp(qa + perp_step, vec2<i32>(0, 0), hi);
      var la = 0.0;
      for (var j = 0u; j < 2u; j++) {
        let q = select(qb, qa, j == 0u);
        var hc = vec3<f32>(0.0);
        if textureLoad(vis_tex, q, 0).x != LOFT_EMPTY {
          hc = textureLoad(hdr_tex, q, 0).rgb;
        } else {
          hc = {{SKY}}(loft_ray(vec2<f32>(q) + 0.5), sun);
        }
        la += dot(sqrt(max({{FILM}}(hc), vec3<f32>(0.0))), luma_w);
      }
      l_end_n = 0.5 * la - l_edge;
      done_n = abs(l_end_n) >= grad_scaled;
    }
    if !done_p {
      dist_p = f32(sd);
      let qa = clamp(p0 + tang_step * sd, vec2<i32>(0, 0), hi);
      let qb = clamp(qa + perp_step, vec2<i32>(0, 0), hi);
      var lb = 0.0;
      for (var j = 0u; j < 2u; j++) {
        let q = select(qb, qa, j == 0u);
        var hc = vec3<f32>(0.0);
        if textureLoad(vis_tex, q, 0).x != LOFT_EMPTY {
          hc = textureLoad(hdr_tex, q, 0).rgb;
        } else {
          hc = {{SKY}}(loft_ray(vec2<f32>(q) + 0.5), sun);
        }
        lb += dot(sqrt(max({{FILM}}(hc), vec3<f32>(0.0))), luma_w);
      }
      l_end_p = 0.5 * lb - l_edge;
      done_p = abs(l_end_p) >= grad_scaled;
    }
  }
  let is_near_n = dist_n < dist_p;
  let dist_min = min(dist_n, dist_p);
  let l_end_near = select(l_end_p, l_end_n, is_near_n);
  let good_span = (l_end_near < 0.0) != (l_c - l_edge < 0.0);
  let span_len = dist_n + dist_p;
  let edge_blend = select(0.0, 0.5 - dist_min / span_len, good_span);
  let blend = max(edge_blend, sub_blend);
  return vec4<f32>(mix(ldr5[0], ldr_perp, blend), 1.0);