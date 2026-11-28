  let t = bitcast<f32>({{DISTANCE_BITS}});
  let p = frame.eye.xyz + rd * t;
  let pl = loft_xf_pt(xf, p);
  // Normal (i < 4), multi-scale normalized AO (4 <= i < 9), and soft local contact shadow (9 <= i < 15).
  // One loop, one call site: Metal inlines every call site of the field, and compile time follows (phase1.md).
  let e = 5e-4 * max(1.0, 0.25 * t);
  let sun_l = normalize(loft_xf_vec(xf, normalize(frame.sun.xyz)));
  var ao_h = array<f32, 5>(0.025, 0.075, 0.18, 0.42, 0.90);
  var g = vec3<f32>(0.0);
  var nl = vec3<f32>(0.0, 1.0, 0.0);
  var occ = 0.0;
  var w = 1.0;
  var t_s = 0.025;
  var contact = 1.0;
  for (var i = 0u; i < 15u; i++) {
    var q = pl + LOFT_TETRA[min(i, 3u)] * e;
    var h = 0.0;
    if i >= 4u && i < 9u {
      if i == 4u { nl = normalize(g); }
      h = ao_h[i - 4u];
      q = pl + nl * h;
    } else if i >= 9u {
      if i == 9u && dot(nl, sun_l) <= 0.0 { break; }
      q = pl + nl * max(0.004, 2.0 * e) + sun_l * t_s;
    }
    let d = q_trace(row, q);
    if i < 4u {
      g += LOFT_TETRA[i] * d;
    } else if i < 9u {
      occ += clamp((h - d) / h, 0.0, 1.0) * w;
      w *= 0.72;
    } else {
      contact = min(contact, clamp(8.0 * d / t_s, 0.0, 1.0));
      t_s += clamp(d, 0.015, 0.14);
      if d < 1e-4 || t_s > 0.65 { break; }
    }
  }
  let ao = clamp(1.0 - 0.75 * occ, 0.0, 1.0);
  let loft_contact_shadow = contact;
  let n = normalize(loft_xf_vec(pose, nl));
  let b = q_material(row, pl, nl);
