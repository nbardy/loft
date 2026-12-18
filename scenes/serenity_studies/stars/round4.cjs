// Round 4 of the stars study: one star density and a dust field. `node study.cjs round4` renders,
// measures and publishes ~/git/loft/out/serenity-studies/stars-round4/. Cached by variant key like
// the earlier rounds. Batches (each one queue wait on the shared GPU): stills and probes; the zoom
// anchor; zoom strips; one clip per variant; flicker for `night` and `night-rich`; sky pass cost.
const path = require('node:path'), fs = require('node:fs'), os = require('node:os')
const {execFileSync} = require('node:child_process')

module.exports = function round4(ctx) {
  const {variants, source, gpu, still, cache, scratch, webp, encode, sh, here, SMALL, LARGE, SHEET, FINALS, clipTimes} = ctx
  const home = os.homedir()
  const out = path.join(home, 'git/loft/out/serenity-studies/stars-round4')
  const round1 = path.join(home, 'git/loft/out/serenity-studies/stars')
  const round3 = path.join(home, 'git/loft/out/serenity-studies/stars-round3')
  const research = path.join(home, 'git/loft/out/serenity-studies/research/reference')
  const ZOOMS = [1, 2.5, 6, 15]
  const keys = source()
  const index = name => {
    const i = variants.findIndex(v => v.name === name)
    if (i < 0) throw Error('Unknown variant ' + name)
    return i
  }
  const fresh = variants.filter(v => v.round === 4).map(v => v.name)
  const dusty = ['lanes-bold', ...fresh]
  const shown = ['original', ...dusty]
  // Wrapped up early (owner's request): the zoom strip and 1200-wide motion for the pick only,
  // clips for the pick and one alternative, all in as few GPU batches as possible.
  const pick = process.env.PICK || 'night', alt = process.env.ALT || 'night-rich'
  const file = (name, tag) => path.join(cache, keys[name], tag + '.png')
  const run = (script, ...args) => execFileSync('uv', ['run', '-q', '--with', 'numpy', '--with', 'pillow', '--with', 'scipy',
    'python', path.join(here, script), ...args], {encoding: 'utf8', maxBuffer: 1 << 26}).trim()
  const py3 = (...a) => run('round3.py', ...a), py4 = (...a) => run('round4.py', ...a), measure = (...a) => run('measure.py', ...a)
  const missing = jobs => jobs.filter(j => !fs.existsSync(j.file))
  const centre = [600, 260]

  // (1) Stills and the wide dust probe.
  const native = path.join(cache, 'native', `${SHEET.toFixed(3)}@${SMALL}.png`)
  const first = [{index: 0, time: SHEET, size: SMALL, file: native, native: true}]
  for (const name of shown) {
    const i = index(name)
    first.push({index: i, time: SHEET, size: SMALL, file: still(keys[name], SHEET, SMALL)})
    if (name !== 'lanes-bold') for (const t of FINALS) first.push({index: i, time: t, size: SMALL, file: still(keys[name], t, SMALL)})
    if (name !== 'original') {
      first.push({index: i, time: SHEET, size: LARGE, file: still(keys[name], SHEET, LARGE)})
      first.push({index: i, time: SHEET, size: SMALL, zoom: 1, anchor: centre, probe: true, file: file(name, 'probe-wide')})
    }
  }
  gpu('round4-stills', missing(first))

  // (2) Anchor: the steepest dust gradient near the centre of the pick.
  const anchor = JSON.parse(py3('anchor', file(pick, 'probe-wide')))
  console.log('zoom anchor', anchor)
  const tagZ = (z, probe) => `zoom-${z}-${anchor.join('-')}${probe ? '-probe' : ''}`

  // (3) Zoom strips.
  // (3) One batch: the pick's zoom strip, its 1200-wide flicker frames, and the sky pass cost of the
  // original and the pick.
  const zooms = []
  for (const z of ZOOMS) for (const probe of [false, true])
    zooms.push({index: index(pick), time: SHEET, size: SMALL, zoom: z, anchor, probe, file: file(pick, tagZ(z, probe))})
  const flickJobs = Array.from({length: 46}, (_, i) => ({index: index(pick), time: 15.8 + i / 48, size: SMALL,
    file: path.join(scratch, 'flicker', pick, SMALL, String(i).padStart(3, '0') + '.png')}))
  const costed = ['original', pick]
  const costJobs = []
  for (const name of costed) {
    if (fs.existsSync(path.join(cache, keys[name], 'cost.json'))) continue
    for (let r = 0; r < 3; r++) for (const n of [1, 257])
      costJobs.push({name, index: index(name), time: SHEET, size: SMALL, file: path.join(scratch, 'cost.png'),
        extra: ['--max-frame-ms', '1000000', '--repeat', 'sky_a..sky_a=' + n]})
  }
  const flickSaved = path.join(cache, keys[pick], 'flicker1200.json')
  const batch = [...missing(zooms), ...(fs.existsSync(flickSaved) ? [] : missing(flickJobs))]
  const outs = gpu('round4-measure', [...batch, ...costJobs.map(({name, ...j}) => j)]).slice(batch.length)

  // (4) Clips at CRF 30, 14 to 18 s.
  for (const name of [pick, alt]) {
    const clip = path.join(cache, keys[name], 'clip-crf30.mp4')
    if (fs.existsSync(clip)) continue
    const frames = path.join(scratch, 'clip-' + name)
    gpu('round4-clip-' + name, missing(clipTimes.map((time, i) =>
      ({index: index(name), time, size: SMALL, file: path.join(frames, String(i).padStart(3, '0') + '.png')}))))
    encode(frames, clip, 30)
    fs.rmSync(frames, {recursive: true})
  }

  // (5) Flicker at 1200 wide for the pick (2400 wide skipped: it needed another batch).
  if (!fs.existsSync(flickSaved)) {
    fs.writeFileSync(flickSaved, JSON.stringify({[SMALL]: JSON.parse(measure('flicker', ...flickJobs.map(j => j.file)))}))
    fs.rmSync(path.dirname(flickJobs[0].file), {recursive: true})
  }
  const flicker = {[pick]: JSON.parse(fs.readFileSync(flickSaved, 'utf8'))}
  const cost = {}
  for (const name of costed) {
    const saved = path.join(cache, keys[name], 'cost.json')
    if (!fs.existsSync(saved)) {
      const ms = costJobs.map((j, k) => [j.name, outs[k]]).filter(([n]) => n === name).map(([, s]) => +s.match(/GPU frame ([\d.]+) ms/)[1])
      const per = [0, 1, 2].map(r => (ms[2 * r + 1] - ms[2 * r]) / 256).sort((a, b) => a - b)
      fs.writeFileSync(saved, JSON.stringify({sky_ms: +per[1].toFixed(3), frame_ms: +[ms[0], ms[2], ms[4]].sort((a, b) => a - b)[1].toFixed(2)}))
    }
    cost[name] = JSON.parse(fs.readFileSync(saved, 'utf8'))
  }

  // ---- Numbers ----
  const hash = f => JSON.parse(py3('hash', f))
  const numbers = {anchor, match: {native: hash(native), fork: hash(still(keys.original, SHEET, SMALL))}, variants: {},
    earlier: {original: {flicker: {p95: [.181, .235], rms: [.0008, .0007]}}, 'lanes-bold': {flicker: {p95: [.3105, .2157], rms: [.0017, .0010]}}}}
  numbers.match.identical = numbers.match.native === numbers.match.fork
  const before = Object.fromEntries(FINALS.map(t => [t, hash(still(keys.original, t, SMALL))]))
  for (const name of shown) {
    const n = {cost: cost[name]}
    n.stars = JSON.parse(measure('stats', still(keys[name], SHEET, SMALL))).stars
    if (fresh.includes(name)) n.prelaunch_identical = FINALS.every(t => hash(still(keys[name], t, SMALL)) === before[t])
    if (name !== 'original') {
      n.dust = JSON.parse(py3('coverage', file(name, 'probe-wide')))
      n.lanes = JSON.parse(py4('lanes', still(keys[name], SHEET, SMALL), file(name, 'probe-wide')))
    }
    if (name === pick) {
      n.zoom = JSON.parse(py3('zoom', ZOOMS.join(','), ...ZOOMS.map(z => file(name, tagZ(z, true))), ...ZOOMS.map(z => file(name, tagZ(z, false)))))
      n.star_zoom = ZOOMS.slice(1).map(z => JSON.parse(py4('stars', file(name, tagZ(1, false)), file(name, tagZ(z, false)), String(z))))
      n.slope = [6, 15].map(z => JSON.parse(py4('slope', file(name, tagZ(z, true)))))
    }
    if (flicker[name]) n.flicker = flicker[name]
    numbers.variants[name] = n
  }
  fs.mkdirSync(out, {recursive: true})
  fs.writeFileSync(path.join(out, 'numbers.json'), JSON.stringify(numbers, null, 1))
  console.log(JSON.stringify(numbers, null, 1))

  // ---- Page ----
  for (const d of ['clips', 'hires', 'zoom', 'compare']) fs.mkdirSync(path.join(out, d), {recursive: true})
  fs.copyFileSync(path.join(round1, 'clips', 'original.mp4'), path.join(out, 'clips', 'original-crf42.mp4'))
  fs.copyFileSync(path.join(round1, 'clips', 'reveal2-crf30.mp4'), path.join(out, 'clips', 'reveal2-crf30.mp4'))
  fs.copyFileSync(path.join(round3, 'clips', 'lanes-bold-crf30.mp4'), path.join(out, 'clips', 'lanes-bold-crf30.mp4'))
  for (const name of [pick, alt]) fs.copyFileSync(path.join(cache, keys[name], 'clip-crf30.mp4'), path.join(out, 'clips', name + '-crf30.mp4'))
  fs.copyFileSync(path.join(round3, 'zoom', 'lanes-bold.webp'), path.join(out, 'zoom', 'lanes-bold-round3.webp'))
  const montage = (list, columns, geometry, dst) => {
    const png = path.join(scratch, path.basename(dst) + '.png')
    sh('magick', ['montage', ...list.flat(), '-tile', columns, '-geometry', geometry, '-background', '#111',
      '-fill', '#ddd', '-pointsize', '18', png])
    webp(png, dst)
    fs.rmSync(png)
  }
  const labelled = names => names.map(n => ['-label', n, still(keys[n], SHEET, SMALL)])
  montage(labelled(shown), '2x', '800x347+6+6', path.join(out, 'sheet-16.5.webp'))
  montage(labelled(shown), `${shown.length}x`, '300x130+3+3', path.join(out, 'thumbs-16.5.webp'))
  const pct = x => (x >= 0 ? '+' : '') + (100 * x).toFixed(1) + '%'
  for (const name of [pick]) {
    const tiles = ZOOMS.map((z, k) => {
      const crop = path.join(scratch, `crop-${name}-${z}.png`)
      sh('magick', [file(name, tagZ(z, false)), '-gravity', 'center', '-crop', '520x520+0+0', '+repage', crop])
      const m = numbers.variants[name].zoom
      return ['-label', k === 0 ? `${name} 1x` : `${z}x  mean ${pct(m.color_vs_wide[k])}, dust ${pct(m.probe_vs_wide[k])}`, crop]
    })
    montage(tiles, '4x', '300x300+4+4', path.join(out, 'zoom', name + '.webp'))
  }
  // 2400 stills, 100% crops at the core and the anchor.
  const crops = [['core', 1300, 120], ['anchor', 2 * anchor[0] - 500, 2 * anchor[1] - 280]]
  const crop = (src, x, y, dst) => {
    const cx = Math.max(0, Math.min(2400 - 1000, Math.round(x))), cy = Math.max(0, Math.min(1040 - 560, Math.round(y)))
    const png = path.join(scratch, path.basename(dst) + '.png')
    sh('magick', [src, '-crop', `1000x560+${cx}+${cy}`, '+repage', png])
    webp(png, dst)
    fs.rmSync(png)
  }
  for (const name of dusty) {
    webp(still(keys[name], SHEET, LARGE), path.join(out, 'hires', `${name}-16.5-2400.webp`))
    for (const [tag, x, y] of crops) crop(still(keys[name], SHEET, LARGE), x, y, path.join(out, 'hires', `${name}-${tag}-100.webp`))
  }
  // Photographs at our angular scale: the 2400 frame is 63.1 deg wide (.0263 deg/px). ESO's 340 Mpx
  // galactic centre (night-06) spans about 34 deg over 2400 px (.0142 deg/px): shown at 54%.
  // The ISS frames' lens is not given; night-02 is shown at 100% for its star field (scale approximate).
  const ref6 = path.join(scratch, 'ref6.png')
  sh('magick', [path.join(research, 'night-06-eso-340mpx-galactic-centre.webp'), '-resize', '54%', ref6])
  crop(ref6, 120, 100, path.join(out, 'compare', 'eso-galactic-centre-at-our-scale.webp'))
  crop(path.join(research, 'night-02-milky-way-airglow-iss-2025.webp'), 500, 250, path.join(out, 'compare', 'iss-milky-way-100.webp'))
  for (const f of fs.readdirSync(research).filter(f => f.startsWith('night-'))) fs.copyFileSync(path.join(research, f), path.join(out, 'compare', f))
  page(out, numbers, {fresh, dusty, shown, variants, crops, pick, alt})
  console.log(path.join(out, 'index.html'))
}

function page(out, numbers, {fresh, dusty, shown, variants, crops, pick, alt}) {
  const esc = s => String(s).replace(/&/g, '&amp;').replace(/</g, '&lt;')
  const line = name => esc(variants.find(v => v.name === name).line)
  const kb = f => Math.round(fs.statSync(path.join(out, 'clips', f)).size / 1024) + ' KB'
  const video = f => `<video src="clips/${f}" controls loop muted playsinline preload="metadata"></video>`
  const clip = (name, f, note) => `<figure><figcaption><b>${name}</b> ${note} ${line(name)} (${kb(f)})</figcaption>${video(f)}</figure>`
  const V = numbers.variants, O = V.original.cost.sky_ms
  const pct = x => (x >= 0 ? '+' : '') + (100 * x).toFixed(1) + '%'
  const row = name => {
    const n = V[name], f = n.flicker
    return `<tr><td>${name}</td><td>${n.dust ? n.dust.mean_opacity.toFixed(3) : ''}</td><td>${n.stars}</td>
<td>${n.star_zoom ? n.star_zoom.map(s => `${s.zoom}x: ${s.ratio} (${s.at_1x}→${s.zoomed})`).join('<br>') : ''}</td>
<td>${n.lanes ? `${n.lanes.ratio} (${n.lanes.stars_in} in, ${n.lanes.stars_out} out)` : ''}</td>
<td>${n.slope ? n.slope.map(s => s.slope).join(' / ') : ''}</td>
<td>${n.zoom ? n.zoom.detail.map(x => x.toFixed(3)).join(' ') : ''}</td>
<td>${n.zoom ? n.zoom.color_vs_wide.slice(1).map(pct).join(' ') + '<br>' + n.zoom.probe_vs_wide.slice(1).map(pct).join(' ') : ''}</td>
<td>${f ? `${f['1200x520'].star_step_p95} / not measured<br>${(100 * f['1200x520'].total_step_rms).toFixed(2)}% / not measured` : ''}</td>
<td>${n.cost ? `${n.cost.sky_ms} (${(n.cost.sky_ms / O).toFixed(1)}x)` : 'not measured'}</td>
<td>${n.prelaunch_identical === undefined ? '' : n.prelaunch_identical ? 'yes' : '<b>no</b>'}</td></tr>`
  }
  fs.writeFileSync(path.join(out, 'index.html'), `<!doctype html><meta charset="utf-8"><title>Serenity stars, round 4: one star density, dust as a field</title>
<style>body{background:#0b0d0e;color:#ccd;font:15px/1.45 system-ui;margin:24px;max-width:1260px}video,img{width:100%;display:block}
figure{margin:0 0 28px}figcaption{margin:0 0 6px}h2{font-weight:500;margin-top:40px}table{border-collapse:collapse;font-size:13px}
td,th{border-bottom:1px solid #333;padding:4px 8px;text-align:left;vertical-align:top}a{color:#9cf}.two{display:grid;grid-template-columns:1fr 1fr;gap:8px}</style>
<h1>Closing sky, round 4: one star density, dust as a field</h1>
<p>The owner after round 3: "end sky still seems very low res and simple". This round rebuilds the sky from
<code>scenes/serenity_studies/research/NIGHT_SKY_AND_ORBITAL_CLOUDS.md</code>: the band's glow is the light of its own stars
(fourteen magnitude layers from the Gaia count law, each drawn as stars once a pixel resolves it and as glow until then, with its
total light kept), bright stars carry a camera PSF, and the dust is a lognormal field with a k<sup>-2.7</sup> spectrum lying among
the stars, so lanes keep the stars in front of them and are lit by scattered light. Pixels before the launch are the original's.</p>
<h2>Clips, 14 to 18 s</h2>
${clip('original', 'original-crf42.mp4', 'reference, CRF 42.')}
${clip('reveal2', 'reveal2-crf30.mp4', 'reference, CRF 30.')}
${clip('lanes-bold', 'lanes-bold-crf30.mp4', 'round 3 reference, CRF 30.')}
${[pick, alt].map(n => clip(n, n + '-crf30.mp4', 'CRF 30.')).join('\n')}
<p>Clips were rendered only for the pick and one alternative (the round was wrapped up early); the other variants are stills.</p>
<h2>Thumbnail size at 16.5 s</h2><img src="thumbs-16.5.webp">
<h2>Every variant at 16.5 s</h2><img src="sheet-16.5.webp">
<h2>Against photographs, at a similar angular scale</h2>
<p>Left: a 100% crop of <b>${pick}</b> at 2400x1040 (0.026 deg per pixel). Right: ESO's galactic centre (S. Guisard, CC BY 4.0)
resized to the same scale. Below: the ISS photograph (NASA) at 100%, its lens unknown, so its scale is only roughly ours.</p>
<div class="two"><img src="hires/${pick}-core-100.webp"><img src="compare/eso-galactic-centre-at-our-scale.webp"></div>
<div class="two" style="margin-top:8px"><img src="hires/${pick}-anchor-100.webp"><img src="compare/iss-milky-way-100.webp"></div>
<p>All seven research photographs: ${['01','02','03','04','05','06','07'].map(i => `<a href="compare/">night-${i}</a>`).join(' · ')} (licences in
<code>~/git/loft/out/serenity-studies/research/reference/SOURCES.md</code>).</p>
<h2>Anchored zoom strips</h2>
<p>One spot of dust (pixel ${numbers.anchor.join(', ')} of the 1200x520 frame at 16.5 s) at 1x, 2.5x, 6x and 15x through a narrower
lens in the sky shader; the central 520x520 of each. Under each: the change in mean brightness against the same window at 1x,
for the picture and for the dust alone.</p>
<figure><figcaption><b>${pick}</b></figcaption><img src="zoom/${pick}.webp"></figure>
<figure><figcaption><b>lanes-bold</b>, round 3, for comparison (its own anchor)</figcaption><img src="zoom/lanes-bold-round3.webp"></figure>
<h2>2400x1040 at 16.5 s, with 100% crops</h2>
${dusty.map(n => `<figure><figcaption><b>${n}</b> ${line(n)}</figcaption><a href="hires/${n}-16.5-2400.webp"><img src="hires/${n}-16.5-2400.webp"></a>
<div class="two">${crops.map(([tag]) => `<a href="hires/${n}-${tag}-100.webp"><img src="hires/${n}-${tag}-100.webp"></a>`).join('')}</div></figure>`).join('\n')}
<h2>Numbers</h2>
<p>Variant 0 against fitted-native at 16.5 s: <b>${numbers.match.identical ? 'identical' : 'DIFFERENT'}</b>${numbers.match.identical ? '' :
  ' (the known few pixels by one 8-bit code: Metal codegen of the larger shader since round 2, bisected in PREDICTIONS.md)'}.
Dust: mean opacity of the dust probe. Stars: detected at 16.5 s, 1200 wide. Zoom stars: detected stars in the zoomed frame over
those in the same window at 1x. Lanes: stars per area inside lanes (T < .4) over outside (T > .8), within the band. Slope: power
spectrum of the dust's optical depth at 6x / 15x, wavelengths 4 to 64 px. Detail: probe minus its 3 px blur, over its mean, at
1x, 2.5x, 6x, 15x. Zoom mean: picture, then dust. Flicker: star step p95 and summed flux rms, 1200 / 2400 (original .181 / .235 and
.08% / .07%; lanes-bold .311 / .216 and .17% / .10%). Sky pass: ms at 1200x520 on a shared GPU, rough.</p>
<table><tr><th>variant</th><th>dust</th><th>stars</th><th>zoom stars</th><th>lanes</th><th>slope</th><th>detail</th><th>zoom mean</th><th>flicker</th><th>sky ms</th><th>pre-launch = original</th></tr>
${shown.map(row).join('\n')}</table>
<p><a href="numbers.json">numbers.json</a></p>
`)
}
