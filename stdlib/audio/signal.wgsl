// Four little-endian f32 words match the public AudioSignal row:
//   (rumble_signal, roar_peak_signal, impact_shock, hf_crackle).
// CurrentAudio[0] = linearly interpolated signal at clock();
// CurrentAudio[1] = temporal derivative d(signal)/dt (units/sec).
@group(1) @binding(0) var<storage, read> AudioSignals: array<vec4f>;
@group(2) @binding(0) var<storage, read_write> CurrentAudio: array<vec4f>;

@compute @workgroup_size(1)
fn sample_audio() {
  let raw_t = {{CLOCK}}();
  let t = select(raw_t, max(frame.eye.w, 0.0), raw_t < 0.0);
  let hz = f32({{HZ}});
  let tick = t * hz;
  let n = arrayLength(&AudioSignals);
  var row = vec4f(0.0);
  var deriv = vec4f(0.0);
  // Snap tiny roundoff at exact frame boundaries; seeks outside the clip return silence.
  if tick >= 0.0 && n > 0u {
    let base = floor(tick + 0.00001);
    let i0 = u32(max(0.0, base));
    if i0 < n {
      let frac = clamp(tick - base, 0.0, 1.0);
      let i1 = min(i0 + 1u, n - 1u);
      let s0 = AudioSignals[i0];
      let s1 = AudioSignals[i1];
      row = mix(s0, s1, frac);
      if i1 > i0 {
        deriv = (s1 - s0) * hz;
      }
    }
  }
  CurrentAudio[0] = row;
  if arrayLength(&CurrentAudio) > 1u {
    CurrentAudio[1] = deriv;
  }
}
