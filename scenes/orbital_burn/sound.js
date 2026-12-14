function rise(a, b, t) {
  const s = Math.min(1, Math.max(0, (t - a) / (b - a)));
  return s * s * (3 - 2 * s);
}

// Independent turbulence on each side. Two integrators roll the top
// octave off the jet. Subtract slow drift so noise never becomes thrust.
function band(seed, low, high) {
  const dt = 2*Math.PI/48000, exp = Math.exp;
  const a = 1 - exp(-dt * low), b = 1 - exp(-dt * high);
  const level = Math.sqrt(12 / b);
  let bass = 0, top = 0, body = 0;
  return () => {
    seed = (Math.imul(1664525, seed) + 1013904223) >>> 0;
    top += b * (seed / 2147483648 - 1 - top);
    body += b * (top - body);
    bass += a * (body - bass);
    return (body - bass) * level;
  };
}

// One stereo fracture. Keep the attack and spray identical in the
// seekable film and the live chamber, including at a 44.1 kHz output.
function emberGrain(L, R, onset, seed, hot, pan, level) {
  const rate = 48000;
  const grit = (seed >>> 9)/8388608;
  const spray = band(seed, 1300 + 1200*grit, 6200 + 2800*hot + 1600*grit);
  const gain = level*(.45 + grit*grit + .45*hot);
  const cool = Math.exp(-1/(rate*(.005 + .004*hot + .003*grit)));
  const snap = cool**6;
  let tail = 1, edge = 1;
  for (let i = 0; i < .04*rate; i++) {
    const grain = gain*spray()*rise(0,12,i)*(.43*tail + edge)*(1-rise(.034*rate,.04*rate,i));
    L[onset+i] += grain*(1-pan);
    R[onset+i] += grain*(1+pan);
    tail *= cool;
    edge *= snap;
  }
}

// Ten light readings per second already travel with the GPU meters.
// Spread the grains over that interval so the meter never becomes a beat.
function liveCrackle(ctx, light, sequence) {
  const clip = ctx.createBuffer(2, 6720, 48000);
  const L = clip.getChannelData(0), R = clip.getChannelData(1);
  const load = Math.min(1, 2.8*light);
  const n = Math.ceil(22*load);
  for (let k=0; k<n; k++) {
    const seed = Math.imul(k, 0x9e3779b1) ^ Math.imul(sequence, 0x85ebca6b);
    const onset = Math.floor(4800*(k + (seed & 1023)/1024)/n);
    const pan = ((seed >>> 10 & 1023)/512 - 1)*.64;
    emberGrain(L, R, onset, seed, 0, pan, .076*Math.sqrt(load/n));
  }
  return clip;
}

// One seekable render, on the picture clock. The listener is coupled to the
// drive through the hull. The distant return is a musical cue for the wave.
function bakeScore(ctx) {
  const rate = 48000, count = 18 * rate, tau = 2 * Math.PI, dt = tau / rate;
  const score = ctx.createBuffer(2, count, rate);
  const L = score.getChannelData(0), R = score.getChannelData(1);
  const { sin, cos, exp } = Math;
  // Glass responds to groups. A crest needs two nearby earlier
  // onsets, then competes with the other groups for 125 ms on either side.
  const sample = typeof module === "undefined" ? driveAt : require("./fireflies.js")();
  const replies = [], flashes = new Uint32Array(13*96);
  let previous = sample(0);
  for (let frame = 1; frame < 12.42*96; frame++) {
    const t = frame/96, state=sample(t), {motes,pressure,ids}=state;
    // Compare identities across removals, never the voice that happened
    // to occupy the same array slot before an older spark expired.
    let prev=0;
    for (let j = 0; j < motes.length; j += 8) {
      const id=ids[j/8];
      while(prev<previous.ids.length && previous.ids[prev]<id) prev++;
      if (motes[j+3]<.65 || (previous.ids[prev]===id && previous.motes[8*prev+3]>=.65)) continue;
      const x = motes[j], y = motes[j+1], z = motes[j+2], hot = motes[j+7];
      const radius = .245 + .34*hot;
      let strength = 0;
      for (let k = replies.length-1; k >= 0 && t-replies[k].t < .105; k--) {
        const a = replies[k];
        if (a.t === t) continue;
        const d2 = (x-a.x)**2 + (y-a.y)**2 + (z-a.z)**2;
        if (d2 < radius*radius) strength += 1 - .5*d2/(radius*radius);
      }
      flashes[frame]++;
      replies.push({frame,id,t,x,y,z,hot,pressure,strength});
    }
    previous = state;
  }
  const glass = band(4423, 730, 5700);
  for (let k = 0; k < replies.length; k++) {
    const {frame,id,t,x,y,z,hot,pressure,strength} = replies[k];

    // Hull pickup, oriented with the lens. Pull the glass back on the wide shot.
    const roll = -.17 + .32*t/3.0;
    const arc = (t-3.0)/3.0;
    const yaw = t < 104/24 ? -.19-.57*(t-3) : t < 6 ? .64 + 1.369*arc + .072*sin(Math.PI*arc) :
                t < 10.625 ? -1.635 - .694*(t-6)/4.625 : -2.014 - .231*rise(10,13.42,t);
    const side = t < 3.0 ? -x*cos(roll) + y*sin(roll) : x*cos(yaw) - (z+1.79)*sin(yaw);
    const pan = .66*Math.tanh(3.6*side);
    const focus = t < 3.0 ? 1 : t < 6 ? .24 : .74;
    const pickup = focus/(1 + Math.max(0,-z-2.45));
    const begin = Math.round(rate*t);

    // Spread simultaneous fractures inside the simulation tick. Hash the
    // ember and tick so a missing neighbor cannot shift the entire sequence.
    const seed = Math.imul(id, 0x9e3779b1) ^ Math.imul(frame, 0x85ebca6b);
    const onset = begin + Math.floor((seed & 511)*500/512);
    // Share excitation energy over a wave without ducking the motor or glass.
    let nearby = 0;
    for (let n = Math.max(1,frame-2); n <= frame+2; n++) nearby += flashes[n];
    emberGrain(L, R, onset, seed, hot, pan, .024*pickup/Math.sqrt(1 + .22*nearby));

    if (strength < 1.55 || replies.some((a,i) => Math.abs(t-a.t) < .125 &&
        (a.strength > strength || (a.strength === strength && i < k)))) continue;
    const level = .016*pickup*Math.min(1.45, strength/3);
    // A short turbulent discharge excites two inharmonic modes of the
    // loaded glass. Outside the throat the ring dies into a hotter spray.
    const pitch = 1 + .18*pressure + .23*(z+1.79) + .10*y;
    const w = dt*1093*pitch, v = dt*2681*pitch;
    const decay = exp(-(21 + 56*hot)/rate), top = exp(-(43 + 78*hot)/rate);
    const a = 2*decay*cos(w), b = 2*top*cos(v);
    let lo1 = 0, lo2 = 0, hi1 = 0, hi2 = 0;
    for (let i = 0; i < .26*rate; i++) {
      const u = i/rate;
      const gas = glass()*rise(0,.004,u)*exp(-(67-32*hot)*u);
      const lo = a*lo1 - decay*decay*lo2 + .048*sin(w)*gas;
      const hi = b*hi1 - top*top*hi2 + .034*sin(v)*gas;
      lo2 = lo1; lo1 = lo; hi2 = hi1; hi1 = hi;
      const f = level*(lo + hi + (.34 + .91*hot)*gas)*(1-rise(.21,.26,u));
      L[begin+i] += f*(1-pan);
      R[begin+i] += f*(1+pan);
    }
  }

  // Each opposing pair unlocks, strokes under load, then meets the stop.
  // The common pitch sag and ringing fasteners tie both clicks to one part.
  const steel = band(850, 980, 8400);
  function latch(start, pan, pitch, weight) {
    const begin = Math.round(start * rate);
    for (let i = 0; i < .47 * rate; i++) {
      const t = i / rate, p = tau * t * pitch;
      const tap = .078 * steel() * exp(-142 * t);
      const knock = .146 * sin(147*p + 1.7*(1-exp(-130*t))) * exp(-32*t);
      const ring = .057 * sin(623*p) * exp(-23*t) + .021 * sin(1837*p) * exp(-17*t);
      const f = weight * rise(0, .0016, t) * (tap + knock + ring);
      L[begin+i] += f * (1 - pan);
      R[begin+i] += f * (1 + pan);
    }
  }
  for (let k = 0; k < 4; k++) {
    const start = 7.404 + .116*k, stop = 9.782 + .15*k;
    const pan = [-.48, .42, -.22, .29][k], pitch = 1 + k*.051;
    latch(start, pan, pitch, .72);
    latch(stop, pan, .84*pitch, 1);
    let phase = 0;
    for (let i = Math.round(start*rate); i < Math.round(stop*rate); i++) {
      const t = i / rate, travel = (t - start) / (stop - start);
      const speed = rise(0, .23, travel) * (1 - rise(.7, 1, travel));
      phase += dt * pitch * (66 + 36*speed + 3*sin(tau*travel) + .7*sin(44*t));
      const motor = .012*sin(phase) + .008*sin(4*phase + .8*sin(phase));
      const oil = .005*steel() * (1 + .37*sin(phase*.193));
      const f = (motor + oil) * speed;
      L[i] += f * (1 - pan);
      R[i] += f * (1 + pan);
    }
  }

  const rumble = band(483, 23, 109), gust = band(193, 82, 630);
  const airL = band(631, 300, 3000), airR = band(942, 300, 3000);
  let engine = 0, turbine = 0, coil = 0, shock = 0, leave = 0;
  for (let i = 0; i < count; i++) {
    const t = i / rate, low = rumble(), mid = gust(), a = airL(), b = airR();
    if (t < 12.65) {
      const breath = .5 + .5*cos(tau*(t - .85)/2.1);
      const close = rise(2.8, 6.6, t), open = rise(7.4, 10.25, t);
      const power = rise(9, 12.56, t), load = power * power;
      const flyby = exp(-1.6*(t-4.97)*(t-4.97));
      engine += dt * (36.71 + 1.12*breath + .57*close + 8*load + .06*low);
      turbine += dt * (110.3 + 2.5*breath + 3.9*open + 17*load);
      coil += dt * (73.4 + 280*load*load + .9*low);
      const coupling = .29 + .36*close + .47*breath + .54*power;
      const vapor = breath*breath*(1-power);
      const glow = .019*vapor*(sin(5*engine + .7*sin(2.2*t)) + .57*sin(10*engine + .5*sin(engine)));
      const chime = .027*power*(sin(.5*coil + .2*sin(6*t)) + sin(1.5*coil + .4*sin(8*t)) + .43*sin(3.01*coil));
      const motor = .098*sin(engine) + .046*sin(2*engine + .44*sin(engine))
                  + .027*sin(turbine) + .012*sin(2.01*turbine + .76*sin(engine));
      const hiss = .002 + .008*vapor + .006*open + .015*load + .007*flyby;
      const core = glow + chime + coupling*(motor + .026*low) + mid*(.006 + .011*open + .019*flyby)
                 + power*(.036*sin(coil) + .018*sin(2*coil) + .016*sin(4.01*coil));
      const pan = .46*sin(.77*t - 1.6);
      L[i] += core + hiss*a + .021*flyby*(1-pan)*mid;
      R[i] += core + hiss*b + .021*flyby*(1+pan)*mid;
    }
    // Sustain a fifth through the orbit. An upper ninth, spread by tenths of
    // a hertz, comes back alone after the ship has gone.
    const bed = .015 + .011*sin(1.37*t) + .023*rise(13.8, 15, t);
    const chord = .7*sin(tau*146.83*t + .38*sin(1.4*t)) + .45*sin(tau*220*t);
    L[i] += bed*(chord + .45*sin(tau*329.48*t) + .19*sin(tau*440.33*t));
    R[i] += bed*(chord + .45*sin(tau*329.87*t) + .19*sin(tau*439.68*t));
    if (t < 13) continue;

    const u = t - 13;
    // Pressure front, then a descending fundamental under a moving jet.
    shock += dt * (32.9 + 44*exp(-8*u) + 85*exp(-103*u) + .8*low);
    const flare = rise(0, .003, u) * exp(-24*u);
    const boom = rise(0, .009, u) * exp(-1.64*u);
    const pass = rise(.02, .39, u) * (1 - rise(.9, 1.34, u));
    const warp = rise(.8, 1.27, u);
    leave += dt*(53 + 70*rise(0, .98, u) - 91*warp + 1.7*mid);
    const front = flare*(.166*mid + .076*steel()) + .043*mid*boom;
    const sub = boom*(.42*sin(shock) + .15*sin(2*shock + .3) + .083*low);
    const jet = pass*(.114*sin(leave) + .054*sin(3*leave + 1.3*sin(leave)) + .047*mid);
    const wave = rise(.07, .265, u)*exp(-2.4*(u-.265));
    const halo = .057*wave + .022*pass;
    const crack = .049*rise(1.21, 1.235, u)*exp(-12*(u-1.235));
    const wake = rise(1.16,1.23,u)*exp(-1.63*(u-1.23));
    L[i] += wake*(.046*sin(tau*293.66*t) + .018*sin(tau*440.65*t));
    R[i] += wake*(.046*sin(tau*293.66*t) + .018*sin(tau*439.42*t));
    L[i] += front + sub + jet*(1.12 - .45*warp) + halo*a + crack*(a + mid);
    R[i] += front + sub + jet*(.88 + .45*warp) + halo*b + crack*(b + mid);
  }

  // Cross-coupled diffuse returns. The hush is applied *after* the returns
  // and released just before ignition so that no echo masks the first edge.
  let lpL = 0, lpR = 0, dcL = 0, dcR = 0, peak = 0;
  const dl = new Float32Array(4201), dr = new Float32Array(6337);
  for (let i = 0; i < count; i++) {
    const t = i/rate, l = i%dl.length, r = i%dr.length;
    lpL += .23*(dl[l] - lpL);
    lpR += .23*(dr[r] - lpR);
    const hold = .48 + .22*rise(12.97, 13.57, t);
    const cut = 1 - rise(12.42, 12.55, t) + rise(12.967, 13, t);
    dl[l] = cut*(L[i] + hold*lpR);
    dr[r] = cut*(R[i] - hold*lpL);
    const gain = (.009 + .991*cut) * rise(0, .51, t) * (1-rise(15.5, 17.99, t));
    const left = L[i] + .25*lpL, right = R[i] + .25*lpR;
    dcL += .00145*(left-dcL);
    dcR += .00145*(right-dcR);
    L[i] = gain*(left-dcL);
    R[i] = gain*(right-dcR);
    peak = Math.max(peak, Math.abs(L[i]), Math.abs(R[i]));
  }
  if (!(peak > 0 && Number.isFinite(peak))) throw Error("Invalid drive score");
  const scale = .825 / peak;
  for (let i = 0; i < count; i++) {
    L[i] *= scale;
    R[i] *= scale;
  }
  return score;
}

if (typeof module !== "undefined" && module.exports && typeof require === "function") {
  module.exports = bakeScore;
  if (require.main === module) {
    const dest = process.argv[2];
    if (!dest) throw Error("Usage: node sound.js FILE.wav");
    const channels = [];
    bakeScore({
      createBuffer(n, frames) {
        for (let i=0; i<n; i++) channels.push(new Float32Array(frames));
        return { getChannelData: i => channels[i] };
      }
    });
    const count = channels[0].length, data = Buffer.alloc(44 + count*4);
    data.write("RIFF",0);
    data.writeUInt32LE(data.length - 8,4);
    data.write("WAVEfmt ",8);
    data.writeUInt32LE(16,16);
    data.writeUInt16LE(1,20);
    data.writeUInt16LE(2,22);
    data.writeUInt32LE(48000,24);
    data.writeUInt32LE(192000,28);
    data.writeUInt16LE(4,32);
    data.writeUInt16LE(16,34);
    data.write("data",36);
    data.writeUInt32LE(count*4,40);
    for (let i=0; i<count; i++) {
      data.writeInt16LE(Math.round(channels[0][i]*32767),44+4*i);
      data.writeInt16LE(Math.round(channels[1][i]*32767),46+4*i);
    }
    require("node:fs").writeFileSync(dest === "-" ? 1 : dest, data);
  }
}
