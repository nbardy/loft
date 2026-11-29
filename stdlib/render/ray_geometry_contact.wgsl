  let t = bitcast<f32>({{DISTANCE_BITS}});
  let p = frame.eye.xyz + rd * t;
  let pl = loft_xf_pt(xf, p);
  // Normal (i < 4), normalized micro-to-macro multi-scale AO (4 <= i < 9), and smooth quadratic penumbra contact shadow (9 <= i < 19).
  // One loop, one call site: Metal inlines every call site of the field, and compile time follows (phase1.md).
  let e = 4e-4 * max(1.0, 0.22 * t);
  let sun_l = normalize(loft_xf_vec(xf, normalize(frame.sun.xyz)));
  var ao_h = array<f32, 5>(0.008, 0.022, 0.058, 0.150, 0.380);
  var g = vec3<f32>(0.0);
  var nl = vec3<f32>(0.0, 1.0, 0.0);
  var occ = 0.0;
  var w = 1.0;
  var w_sum = 0.0;
  var t_s = 0.010;
  var contact = 1.0;
  for (var i = 0u; i < 17u; i++) {
    var q = pl + LOFT_TETRA[min(i, 3u)] * e;
    var h = 0.0;
    if i >= 4u && i < 9u {
      if i == 4u {
        let gl = length(g);
        nl = select(vec3<f32>(0.0, 1.0, 0.0), g / gl, gl > 1e-6);
      }
      h = ao_h[i - 4u];
      q = pl + nl * h;
    } else if i >= 9u {
      if i == 9u && dot(nl, sun_l) <= 0.0 { break; }
      q = pl + nl * max(0.003, 2.0 * e) + sun_l * t_s;
    }
    let d = q_trace(row, q);
    if i < 4u {
      g += LOFT_TETRA[i] * d;
    } else if i < 9u {
      occ += clamp((h - d) / h, 0.0, 1.0) * w;
      w_sum += w;
      w *= 0.72;
    } else {
      contact = min(contact, clamp(10.0 * max(d, 0.0) / max(t_s, 0.005), 0.0, 1.0));
      t_s += clamp(d, 0.010, 0.12);
      if d < 1e-4 || t_s > 0.70 { break; }
    }
  }
  // Properly normalized AO in [0.14, 1.0] — creamy sculpted shadow crevices, NEVER unnormalized 0.0 charcoal blotches!
  let ao = clamp(1.0 - 0.86 * (occ / max(w_sum, 1e-4)), 0.14, 1.0);
  let loft_contact_shadow = contact;
  let n = normalize(loft_xf_vec(pose, nl));
  let b = q_material(row, pl, nl);
