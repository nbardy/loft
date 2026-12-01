// Requires grad_deriv.wgsl. Frequencies are nominal cycles per coordinate unit.
// At two pixels/cycle the octave disappears. This is a practical octave
// prefilter; compact-support interpolation kernels have small spectral tails.
fn bandlimit_weight(frequency: f32, footprint: f32) -> f32 {
    return 1.0-smoothstep(0.25,0.5,frequency*footprint);
}
// Musgrave recurrence. gain controls transfer from the previous weighted ridge,
// hurst controls the amplitude falloff, and offset sets the ridge shoulder.
fn ridged_mf(p: vec2f, octaves: u32, hurst: f32, gain: f32, offset: f32, footprint: f32) -> f32 {
    var x = p;
    var frequency = 1.0;
    var weight = 1.0;
    var sum = 0.0;
    for (var i=0u; i<octaves; i++) {
        let fade = bandlimit_weight(frequency,footprint);
        if fade==0 { break; }
        let ridge = offset-abs(2.0*noised2(x).x-1.0);
        let signal = ridge*ridge*weight;
        sum += fade*signal*pow(frequency,-hurst);
        weight = clamp(gain*signal,0.0,1.0);
        frequency *= 2.03;
        x = 2.03*NOISE_ROT*x+vec2f(6.19,1.23);
    }
    return sum;
}
// x = pink, y = white, signed. In a 1-D transect, equal octave power
// approximates 1/f density; doubling octave power approximates flat density.
// Fixed normalization preserves the loss of unresolved energy on minification.
fn micro_grit(p: vec2f, footprint: f32) -> vec2f {
    var x = p;
    var frequency = 1.0;
    var result = vec2f(0);
    for (var i=0; i<5; i++) {
        let fade = bandlimit_weight(frequency,footprint);
        if fade==0 { break; }
        let signal = 2.0*noised2(x).x-1.0;
        result += fade*signal*vec2f(0.2,sqrt(frequency)/11.36);
        frequency *= 2.0;
        x = 2.0*NOISE_ROT*x+vec2f(13.5,8.2);
    }
    return result;
}
