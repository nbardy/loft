// Round 3 of the stars study: continuum dust. `node study.cjs round3` renders,
// measures and publishes ~/git/loft/out/serenity-studies/stars-round3/.
// Everything is cached under the round 1 cache by variant key, like study.cjs.
// Order: (1) the variant 0 match against fitted-native, stills, finalists,
// 2400 stills and the wide dust probe; (2) the zoom anchor is picked on a lane
// edge in lanes-bold's probe; (3) anchored zoom strips; (4) clips; (5) flicker
// at 1200 and 2400 wide; (6) sky pass cost; then numbers and the page.
const path = require('node:path'), fs = require('node:fs'), os = require('node:os')
const {execFileSync} = require('node:child_process')

module.exports = function round3(ctx) {
  const {variants, source, gpu, still, cache, scratch, webp, encode, sh, here, SMALL, LARGE, SHEET, FINALS, clipTimes} = ctx
  const out = path.join(os.homedir(), 'git/loft/out/serenity-studies/stars-round3')
  const round1 = path.join(os.homedir(), 'git/loft/out/serenity-studies/stars')
  const ZOOMS = [1, 2.5, 6, 15]
  const keys = source()
  const index = name => {
    const i = variants.findIndex(v => v.name === name)
    if (i < 0) throw Error('Unknown variant ' + name)
    return i
  }
  const fresh = variants.filter(v => v.round === 3).map(v => v.name)
  const dusty = ['reveal2', ...fresh]          // variants with a dust probe and zoom strip
  const shown = ['original', ...dusty]
  const file = (name, tag) => path.join(cache, keys[name], tag + '.png')
  const py = (...args) => execFileSync('uv', ['run', '-q', '--with', 'numpy', '--with', 'pillow', '--with', 'scipy',
    'python', path.join(here, 'round3.py'), ...args], {encoding: 'utf8', maxBuffer: 1 << 26}).trim()
  const measure = (...args) => execFileSync('uv', ['run', '-q', '--with', 'numpy', '--with', 'pillow', '--with', 'scipy',
    'python', path.join(here, 'measure.py'), ...args], {encoding: 'utf8'}).trim()
  const missing = jobs => jobs.filter(j => !fs.existsSync(j.file))
  const centre = [600, 260]

  // (1) Stills. Variant 0 match: the fork's original and fitted-native at 16.5 s.
  const native = path.join(cache, 'native', `${SHEET.toFixed(3)}@${SMALL}.png`)
  const first = [{index: 0, time: SHEET, size: SMALL, file: native, native: true}]
  for (const name of shown) {
    const i = index(name)
    first.push({index: i, time: SHEET, size: SMALL, file: still(keys[name], SHEET, SMALL)})
    if (name !== 'reveal2') for (const t of FINALS) first.push({index: i, time: t, size: SMALL, file: still(keys[name], t, SMALL)})
    if (name !== 'original') {
      first.push({index: i, time: SHEET, size: LARGE, file: still(keys[name], SHEET, LARGE)})
      first.push({index: i, time: SHEET, size: SMALL, zoom: 1, anchor: centre, probe: true, file: file(name, 'probe-wide')})
    }
  }
  gpu('round3-stills', missing(first))

  // (2) The anchor: the strongest dust edge near the frame centre in lanes-bold.
  const anchor = JSON.parse(py('anchor', file('lanes-bold', 'probe-wide')))
  console.log('zoom anchor', anchor)
  const tagZ = (z, probe) => `zoom-${z}-${anchor.join('-')}${probe ? '-probe' : ''}`

  // (3) Zoom strips, colour and probe.
  const zooms = []
  for (const name of dusty) for (const z of ZOOMS) for (const probe of [false, true])
    zooms.push({index: index(name), time: SHEET, size: SMALL, zoom: z, anchor, probe, file: file(name, tagZ(z, probe))})
  gpu('round3-zoom', missing(zooms))

  // (4) Clips at CRF 30, 14 to 18 s.
  for (const name of fresh) {
    const clip = path.join(cache, keys[name], 'clip-crf30.mp4')
    if (fs.existsSync(clip)) continue
    const frames = path.join(scratch, 'clip-' + name)
    gpu('round3-clip-' + name, missing(clipTimes.map((time, i) =>
      ({index: index(name), time, size: SMALL, file: path.join(frames, String(i).padStart(3, '0') + '.png')}))))
    encode(frames, clip, 30)
    fs.rmSync(frames, {recursive: true})
  }

  // (5) Flicker over 15.8 to 16.74 s at 48 fps, both sizes (reveal2's numbers are round 2's).
  const flicker = {}
  for (const name of fresh) {
    const saved = path.join(cache, keys[name], 'flicker.json')
    if (!fs.existsSync(saved)) {
      const result = {}
      const jobs = {}
      for (const size of [SMALL, LARGE])
        jobs[size] = Array.from({length: 46}, (_, i) => ({index: index(name), time: 15.8 + i / 48, size,
          file: path.join(scratch, 'flicker', name, size, String(i).padStart(3, '0') + '.png')}))
      // One queue wait for both sizes: the GPU is shared and each wait is minutes.
      gpu('round3-flicker-' + name, missing([...jobs[SMALL], ...jobs[LARGE]]))
      for (const size of [SMALL, LARGE]) {
        result[size] = JSON.parse(measure('flicker', ...jobs[size].map(j => j.file)))
        fs.rmSync(path.dirname(jobs[size][0].file), {recursive: true})
      }
      fs.writeFileSync(saved, JSON.stringify(result))
    }
    flicker[name] = JSON.parse(fs.readFileSync(saved, 'utf8'))
  }

  // (6) Sky pass cost at 16.5 s: sky_a once and 257 times, three times each.
  const cost = {}
  const costJobs = []
  for (const name of shown) {
    if (fs.existsSync(path.join(cache, keys[name], 'cost.json'))) continue
    for (let r = 0; r < 3; r++) for (const n of [1, 257])
      costJobs.push({name, index: index(name), time: SHEET, size: SMALL, file: path.join(scratch, 'cost.png'),
        extra: ['--max-frame-ms', '1000000', '--repeat', 'sky_a..sky_a=' + n]})
  }
  const outs = gpu('round3-cost', costJobs.map(({name, ...j}) => j))
  for (const name of shown) {
    const saved = path.join(cache, keys[name], 'cost.json')
    if (!fs.existsSync(saved)) {
      const ms = costJobs.map((j, k) => [j.name, outs[k]]).filter(([n]) => n === name).map(([, s]) => +s.match(/GPU frame ([\d.]+) ms/)[1])
      const per = [0, 1, 2].map(r => (ms[2 * r + 1] - ms[2 * r]) / 256).sort((a, b) => a - b)
      fs.writeFileSync(saved, JSON.stringify({sky_ms: +per[1].toFixed(3), frame_ms: +[ms[0], ms[2], ms[4]].sort((a, b) => a - b)[1].toFixed(2)}))
    }
    cost[name] = JSON.parse(fs.readFileSync(saved, 'utf8'))
  }

  // ---- Numbers ----
  const hash = f => JSON.parse(py('hash', f))
  const numbers = {anchor, match: {native: hash(native), fork: hash(still(keys.original, SHEET, SMALL))}, variants: {}}
  numbers.match.identical = numbers.match.native === numbers.match.fork
  const before = Object.fromEntries(FINALS.map(t => [t, hash(still(keys.original, t, SMALL))]))
  for (const name of shown) {
    const n = {cost: cost[name]}
    n.stars = JSON.parse(measure('stats', still(keys[name], SHEET, SMALL))).stars
    if (name !== 'original' && name !== 'reveal2')
      n.prelaunch_identical = FINALS.every(t => hash(still(keys[name], t, SMALL)) === before[t])
    if (name !== 'original') {
      n.dust = JSON.parse(py('coverage', file(name, 'probe-wide')))
      n.zoom = JSON.parse(py('zoom', ZOOMS.join(','), ...ZOOMS.map(z => file(name, tagZ(z, true))), ...ZOOMS.map(z => file(name, tagZ(z, false)))))
    }
    if (flicker[name]) n.flicker = flicker[name]
    numbers.variants[name] = n
  }
  fs.mkdirSync(out, {recursive: true})
  fs.writeFileSync(path.join(out, 'numbers.json'), JSON.stringify(numbers, null, 1))
  console.log(JSON.stringify(numbers, null, 1))

  // ---- Page ----
  for (const d of ['clips', 'stills', 'hires', 'zoom']) fs.mkdirSync(path.join(out, d), {recursive: true})
  fs.copyFileSync(path.join(round1, 'clips', 'original.mp4'), path.join(out, 'clips', 'original-crf42.mp4'))
  fs.copyFileSync(path.join(round1, 'clips', 'reveal2-crf30.mp4'), path.join(out, 'clips', 'reveal2-crf30.mp4'))
  for (const name of fresh) fs.copyFileSync(path.join(cache, keys[name], 'clip-crf30.mp4'), path.join(out, 'clips', name + '-crf30.mp4'))
  const montage = (list, columns, geometry, dst, extra = []) => {
    const png = path.join(scratch, path.basename(dst) + '.png')
    sh('magick', ['montage', ...list.flat(), '-tile', columns, '-geometry', geometry, '-background', '#111',
      '-fill', '#ddd', '-pointsize', '18', ...extra, png])
    webp(png, dst)
    fs.rmSync(png)
  }
  const labelled = names => names.map(n => ['-label', n, still(keys[n], SHEET, SMALL)])
  montage(labelled(shown), '2x', '800x347+6+6', path.join(out, 'sheet-16.5.webp'))
  montage(labelled(shown), `${shown.length}x`, '300x130+3+3', path.join(out, 'thumbs-16.5.webp'))
  // Zoom strips: the central 520x520 of each zoomed frame (the anchor is the centre).
  const pct = x => (x >= 0 ? '+' : '') + (100 * x).toFixed(1) + '%'
  for (const name of dusty) {
    const tiles = ZOOMS.map((z, k) => {
      const crop = path.join(scratch, `crop-${name}-${z}.png`)
      sh('magick', [file(name, tagZ(z, false)), '-gravity', 'center', '-crop', '520x520+0+0', '+repage', crop])
      const m = numbers.variants[name].zoom
      const label = k === 0 ? `${name} 1x` : `${z}x  mean ${pct(m.color_vs_wide[k])}, dust ${pct(m.probe_vs_wide[k])}`
      return ['-label', label, crop]
    })
    montage(tiles, '4x', '300x300+4+4', path.join(out, 'zoom', name + '.webp'))
  }
  // Full-size stills and two 100% crops: the core, and the zoom anchor.
  const crops = [['core', 1300, 120], ['anchor', 2 * anchor[0] - 500, 2 * anchor[1] - 280]]
  for (const name of dusty) {
    webp(still(keys[name], SHEET, LARGE), path.join(out, 'hires', `${name}-16.5-2400.webp`))
    for (const [tag, x, y] of crops) {
      const png = path.join(scratch, `${name}-${tag}.png`)
      const cx = Math.max(0, Math.min(2400 - 1000, Math.round(x))), cy = Math.max(0, Math.min(1040 - 560, Math.round(y)))
      sh('magick', [still(keys[name], SHEET, LARGE), '-crop', `1000x560+${cx}+${cy}`, '+repage', png])
      webp(png, path.join(out, 'hires', `${name}-${tag}-100.webp`))
      fs.rmSync(png)
    }
  }
  // Reference strip.
  const refs = fs.readdirSync(path.join(out, 'reference')).filter(f => f.endsWith('.jpg')).sort()
  montage(refs.map(f => ['-label', f.replace(/^\d+-|\.jpg$/g, ''), path.join(out, 'reference', f)]), `${refs.length}x`,
    '260x180+3+3', path.join(out, 'reference-strip.webp'))
  page(out, numbers, {fresh, dusty, shown, refs, variants, crops})
  console.log(path.join(out, 'index.html'))
}

function page(out, numbers, {fresh, dusty, shown, refs, variants, crops}) {
  const esc = s => String(s).replace(/&/g, '&amp;').replace(/</g, '&lt;')
  const line = name => esc(variants.find(v => v.name === name).line)
  const kb = f => Math.round(fs.statSync(path.join(out, 'clips', f)).size / 1024) + ' KB'
  const video = f => `<video src="clips/${f}" controls loop muted playsinline preload="metadata"></video>`
  const clip = (name, f, note) => `<figure><figcaption><b>${name}</b> ${note} ${line(name)} (${kb(f)})</figcaption>${video(f)}</figure>`
  const V = numbers.variants
  const pct = x => (x >= 0 ? '+' : '') + (100 * x).toFixed(1) + '%'
  const row = name => {
    const n = V[name], f = n.flicker
    const r2 = V.reveal2.dust
    return `<tr><td>${name}</td><td>${n.dust ? n.dust.mean_opacity.toFixed(3) : ''}</td><td>${n.dust ? (n.dust.mean_opacity / r2.mean_opacity).toFixed(2) : ''}</td>
<td>${n.dust ? n.dust.dark_fraction.toFixed(3) : ''}</td><td>${n.stars}</td>
<td>${n.zoom ? n.zoom.color_vs_wide.slice(1).map(pct).join(' ') : ''}</td><td>${n.zoom ? n.zoom.probe_vs_wide.slice(1).map(pct).join(' ') : ''}</td>
<td>${n.zoom ? n.zoom.detail.map(x => x.toFixed(4)).join(' ') : ''}</td>
<td>${f ? `${f['1200x520'].star_step_p95} / ${f['2400x1040'].star_step_p95}` : ''}</td>
<td>${f ? `${(100 * f['1200x520'].total_step_rms).toFixed(2)}% / ${(100 * f['2400x1040'].total_step_rms).toFixed(2)}%` : ''}</td>
<td>${n.cost.sky_ms} (${(n.cost.sky_ms / V.original.cost.sky_ms).toFixed(1)}x)</td>
<td>${n.prelaunch_identical === undefined ? '' : n.prelaunch_identical ? 'yes' : '<b>no</b>'}</td></tr>`
  }
  fs.writeFileSync(path.join(out, 'index.html'), `<!doctype html><meta charset="utf-8"><title>Serenity stars, round 3: continuum dust</title>
<style>body{background:#0b0d0e;color:#ccd;font:15px/1.45 system-ui;margin:24px;max-width:1260px}video,img{width:100%;display:block}
figure{margin:0 0 28px}figcaption{margin:0 0 6px}h2{font-weight:500;margin-top:40px}table{border-collapse:collapse;font-size:13px}
td,th{border-bottom:1px solid #333;padding:4px 8px;text-align:left;vertical-align:top}a{color:#9cf}.two{display:grid;grid-template-columns:1fr 1fr;gap:8px}</style>
<h1>Closing sky, round 3: less dust, and dust that rewards a closer look</h1>
<p>The owner on reveal and reveal2: "a little too much space dust and the space dust is nice when zoomed out at thumbnail size
but when you zoom in its a simple pattern and loses intrigue". Round 3 keeps reveal2's light, stars and timeline and replaces
only the dust with a three-scale model after Loft's Continuum Materials: lanes placed along the band, edges displaced octave by
octave (a fractal edge), streaks and comet-shaped globules near those edges, each finer scale drawn only once a pixel resolves it
and replaced by its exact mean until then. Pixels before the launch are the original's.</p>
<h2>Reference photographs</h2>
<p>For structure only (sources and licences in <a href="reference/SOURCES.md">SOURCES.md</a>).</p>
<a href="reference/"><img src="reference-strip.webp"></a>
<p>${refs.map(f => `<a href="reference/${f}">${f}</a>`).join(' · ')}</p>
<h2>Clips, 14 to 18 s</h2>
${clip('original', 'original-crf42.mp4', 'reference, CRF 42 (round 1).')}
${clip('reveal2', 'reveal2-crf30.mp4', 'reference, CRF 30 (round 2).')}
${fresh.map(n => clip(n, n + '-crf30.mp4', 'CRF 30.')).join('\n')}
<h2>Thumbnail size at 16.5 s</h2><img src="thumbs-16.5.webp">
<h2>Every variant at 16.5 s</h2><img src="sheet-16.5.webp">
<h2>Anchored zoom strips</h2>
<p>One dust-lane edge (pixel ${numbers.anchor.join(', ')} of the 1200x520 frame at 16.5 s) at 1x, 2.5x, 6x and 15x through a narrower lens in the
sky shader (not an upscaled crop); each tile is the central 520x520. Under each zoom: the change in mean brightness of the
window against the same window of the 1x frame, for the picture and for the dust transmittance alone.</p>
${dusty.map(n => `<figure><figcaption><b>${n}</b></figcaption><img src="zoom/${n}.webp"></figure>`).join('\n')}
<h2>2400x1040 at 16.5 s, with 100% crops</h2>
${dusty.map(n => `<figure><figcaption><b>${n}</b> ${line(n)}</figcaption><a href="hires/${n}-16.5-2400.webp"><img src="hires/${n}-16.5-2400.webp"></a>
<div class="two">${crops.map(([tag]) => `<a href="hires/${n}-${tag}-100.webp"><img src="hires/${n}-${tag}-100.webp"></a>`).join('')}</div></figure>`).join('\n')}
<h2>Numbers</h2>
<p>Variant 0 (the original through the fork) against fitted-native at 16.5 s, RGBA hash: <b>${numbers.match.identical ? 'identical' : 'DIFFERENT'}</b>${numbers.match.identical ? '' : ' (a few pixels by one 8-bit code: Metal codegen of the larger shader since round 2, bisected in PREDICTIONS.md; the maths of the original is unchanged)'}.
Dust: mean opacity (1 - transmittance, green) over the frame and the fraction of pixels below .6 transmittance, from the dust probe.
Zoom: mean change of each zoomed window against the 1x frame (picture, then dust alone), and the dust probe's fine detail
(standard deviation of the probe minus its 3 px blur, over its mean) at 1x, 2.5x, 6x, 15x. Flicker: star flux step p95 and summed
flux step rms, 1200 / 2400 wide, 15.8 to 16.74 s at 48 fps; reveal2's are round 2's (.265 / .198 and .17% / .12%). Sky pass: ms per
pass at 1200x520, shared GPU, rough.</p>
<table><tr><th>variant</th><th>dust</th><th>vs reveal2</th><th>dark</th><th>stars</th><th>zoom mean</th><th>zoom dust</th><th>fine detail</th>
<th>star step p95</th><th>sum rms</th><th>sky ms</th><th>pre-launch pixels = original</th></tr>
${shown.map(row).join('\n')}</table>
<p><a href="numbers.json">numbers.json</a></p>
`)
}
