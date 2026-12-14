// Portable 48 kHz companion to spatial/propagation.loft for PCM and Web Audio.
// trajectory(seconds since emission started) returns [right, up, forward] in
// metres and optionally a fourth component, obstruction in [0,1]. Pass a
// constant tuple for a stationary source. Each voice can start at any sample.
function mixSpatial(left, right, dry, start, trajectory, reference) {
  const rate = 48000, moving = typeof trajectory === 'function'
  if (!(Number.isFinite(reference) && reference > 0 && Number.isFinite(start)) ||
      left.length !== right.length) throw RangeError('Invalid stereo path or reference distance')
  function knot(i) {
    const [x,y,z,wall=0] = moving ? trajectory(i/rate) : trajectory
    const d = Math.hypot(x,y,z), side = x/Math.max(.175,d)
    if (!Number.isFinite(d) || !(wall>=0 && wall<=1)) throw RangeError('Invalid emitter position or obstruction')
    // Woodworth delay is shared around the head centre, preserving the
    // arrival of the wavefront there. Use the same near field as Loft.
    const offset = .04375*(Math.asin(side)+side)
    const r = Math.max(.001,reference)
    const gain = (1-.58*wall)*r/Math.sqrt(r*r+d*d)
    const cutoff = 17000/(1+.017*d+13*wall*wall)
    const pole = 1-Math.exp(-2*Math.PI*cutoff/rate)
    const rear = 1-.28*Math.max(0,-z/Math.max(.175,d))
    return {l:(d+offset)*rate/343, r:(d-offset)*rate/343, gain, pole,
            hl:rear*(.77-.49*side), hr:rear*(.77+.49*side)}
  }

  // Invert emission -> arrival separately per ear. Even gaps of a fraction
  // of a sample between adjacent intervals sound like ticks on a fly-by.
  const history = new Float64Array(6)
  function ear(dst, state, first, last, a, b, delay, shadow) {
    const begin = start+first+a[delay], end = start+last+b[delay]
    if (!(end > begin)) throw RangeError('Nonmonotone arrival. Split cuts or supersonic paths into separate voices.')
    const inv = 1/(end-begin), stop = Math.min(dst.length,Math.ceil(end))
    let lp = history[state], wall = history[state+1], glass = history[state+2]
    for (let j=Math.ceil(begin); j<stop; j++) {
      const u = (j-begin)*inv, p = first+u*(last-first)
      const k = Math.floor(p), x = p-k
      const s0=dry[k-1]??0, s1=dry[k]??0, s2=dry[k+1]??0, s3=dry[k+2]??0
      const source = s1+.5*x*(s2-s0+x*(2*s0-5*s1+4*s2-s3+x*(3*(s1-s2)+s3-s0)))
      const pole = a.pole+u*(b.pole-a.pole)
      wall += pole*(source-wall)
      glass += pole*(wall-glass)
      // Low frequencies wrap around the head while high frequencies are
      // attenuated on the far side. History survives every control knot.
      lp += .145*(glass-lp)
      if (j>=0 && j>=start) dst[j] += (a.gain+u*(b.gain-a.gain)) *
          (lp+(glass-lp)*(a[shadow]+u*(b[shadow]-a[shadow])))
    }
    history[state]=lp; history[state+1]=wall; history[state+2]=glass
  }
  let a = knot(0)
  // The first sample may itself be an impulse. Give the cubic kernel its
  // two samples of leading zero padding, or the near ear can miss the
  // onset entirely when the true arrival falls just after a sample.
  ear(left,0,-2,0,a,a,'l','hl')
  ear(right,3,-2,0,a,a,'r','hr')
  // Carry filter decay into silence, holding the last spatial position.
  for (let i=0; i<dry.length+128;) {
    const end = moving && i<dry.length ? Math.min(i+128,dry.length) : dry.length+128
    const b = moving && i<dry.length ? knot(end) : a
    ear(left,0,i,end,a,b,'l','hl')
    ear(right,3,i,end,a,b,'r','hr')
    a=b; i=end
  }
}
if (typeof module!=='undefined') module.exports=mixSpatial
