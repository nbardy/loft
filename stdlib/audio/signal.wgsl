// Four little-endian f32 words match the public AudioSignal row.
@group(1) @binding(0) var<storage, read> AudioSignals: array<vec4f>;
@group(2) @binding(0) var<storage, read_write> CurrentAudio: array<vec4f>;

@compute @workgroup_size(1)
fn sample_audio() {
  let tick = frame.eye.w * f32({{HZ}});
  // Snap roundoff at frame boundaries; seeks outside the clip return silence.
  let i = u32(max(0., floor(tick + 0.00001)));
  var row = vec4f(0.);
  if tick >= 0. && i < arrayLength(&AudioSignals) { row = AudioSignals[i]; }
  CurrentAudio[0] = row;
}
