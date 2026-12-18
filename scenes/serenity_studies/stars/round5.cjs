// Round 5 of the stars study: the brown fog explained and removed, stars as pixel integrals of a PSF.
// `node study.cjs round5` (PICK and ALT choose the zoom strip and the second clip) renders, measures
// and publishes ~/git/loft/out/serenity-studies/stars-round5/. Batches: (1) stills, term renders,
// sub-pixel shift frames and sky pass cost; (2) the pick's zoom strip and 1200-wide flicker; (3, 4) clips.
const path = require('node:path'), fs = require('node:fs'), os = require('node:os')
const {execFileSync} = require('node:child_process')

module.exports = function round5(ctx) {
  const {variants, source, gpu, still, cache, scratch, webp, encode, sh, here, SMALL, LARGE, SHEET, FINALS, clipTimes} = ctx
  const home = os.homedir()
  const out = path.join(home, 'git/loft/out/serenity-studies/stars-round5')
  const round1 = path.join(home, 'git/loft/out/serenity-studies/stars')
  const round4 = path.join(home, 'git/loft/out/serenity-studies/stars-round4')
  const research = path.join(home, 'git/loft/out/serenity-studies/research/reference')
  const ZOOMS = [1, 2.5, 6, 15], SHIFTS = [0, .25, .5], TERMS = ['glow alone', 'glow through dust', 'scattered light', 'front-layer share']
  const keys = source()
  const index = name => {
    const i = variants.findIndex(v => v.name === name)
    if (i < 0) throw Error('Unknown variant ' + name)
    return i
  }
  const fresh = variants.filter(v => v.round === 5).map(v => v.name)
  const pick = process.env.PICK || 'starlight', alt = process.env.ALT || 'starlight-rich'
  const shown = ['original', 'night-rich', ...fresh]
  // Terms, sub-pixel shifts and cost are measured on `starlight` (its stars and dust are the pick's too).
  const base = 'starlight'
  const shifted = ['original', 'night-rich', base]
  const costed = ['original', 'night-rich', base]
  const file = (name, tag) => path.join(cache, keys[name], tag + '.png')
  const run = (script, ...args) => execFileSync('uv', ['run', '-q', '--with', 'numpy', '--with', 'pillow', '--with', 'scipy',
    'python', path.join(here, script), ...args], {encoding: 'utf8', maxBuffer: 1 << 26}).trim()
  const py = (s, ...a) => JSON.parse(run(s, ...a))
  const missing = jobs => jobs.filter(j => !fs.existsSync(j.file))
  const centre = [600, 260]
  const job = (name, extra) => ({index: index(name), time: SHEET, size: SMALL, ...extra})

  // (1) Stills, terms, shifts, cost.
  const native = path.join(cache, 'native', `${SHEET.toFixed(3)}@${SMALL}.png`)
  const first = [{index: 0, time: SHEET, size: SMALL, file: native, native: true}]
  for (const name of shown) {
    first.push(job(name, {file: still(keys[name], SHEET, SMALL)}))
    if (name !== 'night-rich') for (const t of FINALS) first.push(job(name, {time: t, file: still(keys[name], t, SMALL)}))
    if (name !== 'original') {
      first.push(job(name, {size: LARGE, file: still(keys[name], SHEET, LARGE)}))
      first.push(job(name, {zoom: 1, anchor: centre, probe: true, file: file(name, 'probe-wide')}))
    }
  }
  for (const name of ['night-rich', base]) TERMS.forEach((_, k) =>
    first.push(job(name, {anchor: centre, term: k + 1, file: file(name, 'term-' + (k + 1))})))
  for (const name of shifted) for (const s of SHIFTS)
    first.push(job(name, {zoom: 1, anchor: [centre[0] + s, centre[1]], file: file(name, 'shift-' + s)}))
  const costJobs = []
  for (const name of costed) {
    if (fs.existsSync(path.join(cache, keys[name], 'cost.json'))) continue
    for (let r = 0; r < 3; r++) for (const n of [1, 257])
      costJobs.push({name, ...job(name, {file: path.join(scratch, 'cost.png'), extra: ['--max-frame-ms', '1000000', '--repeat', 'sky_a..sky_a=' + n]})})
  }
  const firstMissing = missing(first)
  const outs = gpu('round5-stills', [...firstMissing, ...costJobs.map(({name, ...j}) => j)]).slice(firstMissing.length)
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
  if (process.env.STILLS_ONLY) return console.log('stills done')

  // (2) The pick's zoom strip and 1200-wide flicker.
  const anchor = py('round3.py', 'anchor', file(pick, 'probe-wide'))
  console.log('zoom anchor', anchor)
  const tagZ = (z, probe) => `zoom-${z}-${anchor.join('-')}${probe ? '-probe' : ''}`
  const zooms = []
  for (const z of ZOOMS) for (const probe of [false, true]) zooms.push(job(pick, {zoom: z, anchor, probe, file: file(pick, tagZ(z, probe))}))
  const flickJobs = Array.from({length: 46}, (_, i) => job(pick, {time: 15.8 + i / 48,
    file: path.join(scratch, 'flicker', pick, SMALL, String(i).padStart(3, '0') + '.png')}))
  const flickSaved = path.join(cache, keys[pick], 'flicker1200.json')
  gpu('round5-zoom', [...missing(zooms), ...(fs.existsSync(flickSaved) ? [] : missing(flickJobs))])
  if (!fs.existsSync(flickSaved)) {
    fs.writeFileSync(flickSaved, run('measure.py', 'flicker', ...flickJobs.map(j => j.file)))
    fs.rmSync(path.dirname(flickJobs[0].file), {recursive: true})
  }

  // (3, 4) Clips at CRF 30.
  for (const name of [pick, alt]) {
    const clip = path.join(cache, keys[name], 'clip-crf30.mp4')
    if (fs.existsSync(clip)) continue
    const frames = path.join(scratch, 'clip-' + name)
    gpu('round5-clip-' + name, missing(clipTimes.map((time, i) =>
      ({index: index(name), time, size: SMALL, file: path.join(frames, String(i).padStart(3, '0') + '.png')}))))
    encode(frames, clip, 30)
    fs.rmSync(frames, {recursive: true})
  }

  // ---- Numbers ----
  const hash = f => py('round3.py', 'hash', f)
  const numbers = {anchor, pick, alt, match: {native: hash(native), fork: hash(still(keys.original, SHEET, SMALL))}, variants: {},
    earlier: {original: {p95: .181, rms: .0008}, 'night-rich': {p95: .2719, rms: .0004}}}
  numbers.match.identical = numbers.match.native === numbers.match.fork
  const before = Object.fromEntries(FINALS.map(t => [t, hash(still(keys.original, t, SMALL))]))
  for (const name of shown) {
    const n = {cost: cost[name], stars: py('measure.py', 'stats', still(keys[name], SHEET, SMALL)).stars,
      colour: py('round5.py', 'colour', still(keys[name], SHEET, SMALL))}
    if (fresh.includes(name)) n.prelaunch_identical = FINALS.every(t => hash(still(keys[name], t, SMALL)) === before[t])
    if (name !== 'original') {
      n.dust = py('round3.py', 'coverage', file(name, 'probe-wide'))
      n.lanes = py('round5.py', 'lanes', still(keys[name], SHEET, SMALL), file(name, 'probe-wide'))
    }
    if (['night-rich', base].includes(name)) n.darkening = py('round5.py', 'darkening', file(name, 'term-1'), file(name, 'term-2'), still(keys[name], SHEET, SMALL), file(name, 'probe-wide'))
    if (shifted.includes(name)) n.shift = py('round5.py', 'shift', ...SHIFTS.map(s => file(name, 'shift-' + s)))
    if (name === pick) {
      n.zoom = py('round3.py', 'zoom', ZOOMS.join(','), ...ZOOMS.map(z => file(name, tagZ(z, true))), ...ZOOMS.map(z => file(name, tagZ(z, false))))
      n.star_zoom = ZOOMS.slice(1).map(z => py('round4.py', 'stars', file(name, tagZ(1, false)), file(name, tagZ(z, false)), String(z)))
      n.slope = [6, 15].map(z => py('round4.py', 'slope', file(name, tagZ(z, true))))
      n.flicker = JSON.parse(fs.readFileSync(flickSaved, 'utf8'))
    }
    numbers.variants[name] = n
  }
  fs.mkdirSync(out, {recursive: true})
  fs.writeFileSync(path.join(out, 'numbers.json'), JSON.stringify(numbers, null, 1))
  console.log(JSON.stringify(numbers, null, 1))

  // ---- Page ----
  for (const d of ['clips', 'hires', 'zoom', 'compare', 'terms']) fs.mkdirSync(path.join(out, d), {recursive: true})
  fs.copyFileSync(path.join(round1, 'clips', 'original.mp4'), path.join(out, 'clips', 'original-crf42.mp4'))
  fs.copyFileSync(path.join(round4, 'clips', 'night-rich-crf30.mp4'), path.join(out, 'clips', 'night-rich-crf30.mp4'))
  for (const name of [pick, alt]) fs.copyFileSync(path.join(cache, keys[name], 'clip-crf30.mp4'), path.join(out, 'clips', name + '-crf30.mp4'))
  const montage = (list, columns, geometry, dst) => {
    const png = path.join(scratch, path.basename(dst) + '.png')
    sh('magick', ['montage', ...list.flat(), '-tile', columns, '-geometry', geometry, '-background', '#111', '-fill', '#ddd', '-pointsize', '18', png])
    webp(png, dst)
    fs.rmSync(png)
  }
  const labelled = names => names.map(n => ['-label', n, still(keys[n], SHEET, SMALL)])
  montage(labelled(shown), '2x', '800x347+6+6', path.join(out, 'sheet-16.5.webp'))
  montage(labelled(shown), `${shown.length}x`, '300x130+3+3', path.join(out, 'thumbs-16.5.webp'))
  for (const name of ['night-rich', base]) montage([
    ['-label', `${name}: the picture`, still(keys[name], SHEET, SMALL)],
    ...TERMS.map((t, k) => ['-label', `${name}: ${t}`, file(name, 'term-' + (k + 1))])], '5x', '480x208+4+4', path.join(out, 'terms', name + '.webp'))
  const pct = x => (x >= 0 ? '+' : '') + (100 * x).toFixed(1) + '%'
  montage(ZOOMS.map((z, k) => {
    const crop = path.join(scratch, `crop-${pick}-${z}.png`)
    sh('magick', [file(pick, tagZ(z, false)), '-gravity', 'center', '-crop', '520x520+0+0', '+repage', crop])
    const m = numbers.variants[pick].zoom
    return ['-label', k === 0 ? `${pick} 1x` : `${z}x  mean ${pct(m.color_vs_wide[k])}, dust ${pct(m.probe_vs_wide[k])}`, crop]
  }), '4x', '300x300+4+4', path.join(out, 'zoom', pick + '.webp'))
  const crops = [['core', 1300, 120], ['band', 500, 380], ['stars', 150, 40]]
  const crop = (src, x, y, dst) => {
    const png = path.join(scratch, path.basename(dst) + '.png')
    sh('magick', [src, '-crop', `1000x560+${x}+${y}`, '+repage', png])
    webp(png, dst)
    fs.rmSync(png)
  }
  for (const name of ['night-rich', ...fresh]) {
    webp(still(keys[name], SHEET, LARGE), path.join(out, 'hires', `${name}-16.5-2400.webp`))
    for (const [tag, x, y] of crops) crop(still(keys[name], SHEET, LARGE), x, y, path.join(out, 'hires', `${name}-${tag}-100.webp`))
  }
  // Pixel level: 4x nearest-neighbour blow-ups of 150x84 px of the 2400 frame.
  for (const name of ['night-rich', pick]) {
    const png = path.join(scratch, `px-${name}.png`)
    sh('magick', [still(keys[name], SHEET, LARGE), '-crop', '150x84+1500+260', '+repage', '-filter', 'point', '-resize', '400%', png])
    webp(png, path.join(out, 'hires', `${name}-pixels-4x.webp`))
    fs.rmSync(png)
  }
  const ref6 = path.join(scratch, 'ref6.png')
  sh('magick', [path.join(research, 'night-06-eso-340mpx-galactic-centre.webp'), '-resize', '54%', ref6])
  crop(ref6, 120, 100, path.join(out, 'compare', 'eso-galactic-centre-at-our-scale.webp'))
  crop(path.join(research, 'night-02-milky-way-airglow-iss-2025.webp'), 500, 250, path.join(out, 'compare', 'iss-milky-way-100.webp'))
  page(out, numbers, {fresh, shown, variants, crops, pick, alt, shifted, base})
  console.log(path.join(out, 'index.html'))
}

function page(out, numbers, {fresh, shown, variants, crops, pick, alt, shifted, base}) {
  const esc = s => String(s).replace(/&/g, '&amp;').replace(/</g, '&lt;')
  const line = name => esc(variants.find(v => v.name === name).line)
  const kb = f => Math.round(fs.statSync(path.join(out, 'clips', f)).size / 1024) + ' KB'
  const video = f => `<video src="clips/${f}" controls loop muted playsinline preload="metadata"></video>`
  const clip = (name, f, note) => `<figure><figcaption><b>${name}</b> ${note} ${line(name)} (${kb(f)})</figcaption>${video(f)}</figure>`
  const V = numbers.variants, O = V.original.cost.sky_ms
  const pct = x => (100 * x).toFixed(1) + '%'
  const row = name => {
    const n = V[name]
    return `<tr><td>${name}</td><td>${n.colour.rb_band}</td><td>${n.lanes ? n.lanes.ratio : ''}</td><td>${n.dust ? n.dust.mean_opacity : ''}</td><td>${n.stars}</td>
<td>${n.shift ? ['top150', 'top30', 'top30_scene'].map(t => `${t}: ` + n.shift[t].shifts.map((s, k) => `${['.25', '.5'][k]} px ${pct(s.median)} / ${pct(s.p90)}`).join(', ')).join('<br>') : ''}</td>
<td>${n.flicker ? `${n.flicker.star_step_p95} / ${pct(n.flicker.total_step_rms)}` : ''}</td>
<td>${n.cost ? `${n.cost.sky_ms} (${(n.cost.sky_ms / O).toFixed(1)}x)` : ''}</td>
<td>${n.prelaunch_identical === undefined ? '' : n.prelaunch_identical ? 'yes' : '<b>no</b>'}</td></tr>`
  }
  const P = V[pick]
  fs.writeFileSync(path.join(out, 'index.html'), `<!doctype html><meta charset="utf-8"><title>Serenity stars, round 5: no fog, stars integrated over their pixels</title>
<style>body{background:#0b0d0e;color:#ccd;font:15px/1.45 system-ui;margin:24px;max-width:1260px}video,img{width:100%;display:block}
figure{margin:0 0 28px}figcaption{margin:0 0 6px}h2{font-weight:500;margin-top:40px}table{border-collapse:collapse;font-size:13px}
td,th{border-bottom:1px solid #333;padding:4px 8px;text-align:left;vertical-align:top}a{color:#9cf}.two{display:grid;grid-template-columns:1fr 1fr;gap:8px}</style>
<h1>Closing sky, round 5: the brown fog removed, stars integrated over their pixels</h1>
<p>The owner on round 4's night-rich: "really awkward brown fog ... seems like we need sub pixel samples on the stars as well or
something and just better algos". The fog's cause is shown term by term below; the stars are now the exact pixel integral of a
small PSF, placed from their projected screen position, with camera glare on the brightest. Sources and reasoning are in
<code>scenes/serenity_studies/stars/PREDICTIONS.md</code> (round 5). Pixels before the launch are the original's.</p>
<h2>Clips, 14 to 18 s</h2>
${clip('original', 'original-crf42.mp4', 'reference, CRF 42.')}
${clip('night-rich', 'night-rich-crf30.mp4', 'round 4 reference, CRF 30.')}
${[pick, alt].map(n => clip(n, n + '-crf30.mp4', 'CRF 30.')).join('\n')}
<h2>Where the brown fog came from</h2>
<p>The band of each sky split into its terms, at 16.5 s, same exposure: the picture, the unreddened glow of unresolved stars, that
glow through the dust, the dust's scattered light, and the share of the glow lying in front of all dust. Band colour (red over blue
of the star-free light in the brightest quarter of the frame): night-rich ${V['night-rich'].colour.rb_band}, ${base} ${V[base].colour.rb_band}, ${pick} ${P.colour.rb_band}.</p>
<figure><img src="terms/night-rich.webp"></figure>
<figure><img src="terms/${base}.webp"></figure>
<h2>Thumbnail size at 16.5 s</h2><img src="thumbs-16.5.webp">
<h2>Every variant at 16.5 s</h2><img src="sheet-16.5.webp">
<h2>Stars at the pixel</h2>
<p>150x84 px of the 2400x1040 frame at 4x, nearest neighbour: night-rich (round 4, Gaussian sampled at pixel centres) and ${pick}
(the Gaussian integrated over each pixel square, with glare on the brightest).</p>
<div class="two"><img src="hires/night-rich-pixels-4x.webp"><img src="hires/${pick}-pixels-4x.webp"></div>
<h2>Against photographs, at a similar angular scale</h2>
<p>Left: 100% crops of <b>${pick}</b> at 2400x1040 (0.026 deg per pixel). Right: ESO's galactic centre (S. Guisard, CC BY 4.0) at the
same scale; the ISS photograph (NASA) at 100%, its lens unknown.</p>
<div class="two"><img src="hires/${pick}-core-100.webp"><img src="compare/eso-galactic-centre-at-our-scale.webp"></div>
<div class="two" style="margin-top:8px"><img src="hires/${pick}-stars-100.webp"><img src="compare/iss-milky-way-100.webp"></div>
<h2>Anchored zoom strip</h2>
<p>${pick} at pixel ${numbers.anchor.join(', ')} of the 1200x520 frame: 1x, 2.5x, 6x, 15x through a narrower lens in the sky shader.</p>
<img src="zoom/${pick}.webp">
<h2>2400x1040 at 16.5 s, with 100% crops</h2>
${['night-rich', ...fresh].map(n => `<figure><figcaption><b>${n}</b> ${line(n)}</figcaption><a href="hires/${n}-16.5-2400.webp"><img src="hires/${n}-16.5-2400.webp"></a>
<div class="two">${crops.slice(0, 2).map(([tag]) => `<a href="hires/${n}-${tag}-100.webp"><img src="hires/${n}-${tag}-100.webp"></a>`).join('')}</div></figure>`).join('\n')}
<h2>Numbers</h2>
<p>Variant 0 against fitted-native at 16.5 s: <b>${numbers.match.identical ? 'identical' : 'DIFFERENT'}</b>${numbers.match.identical ? '' :
  ' (the known few pixels by one 8-bit code, Metal codegen since round 2)'}. Band R/B: red over blue of the star-free light in the brightest
quarter (1.0 is white). Lanes: star-free brightness where the dust transmits under .5 over where it transmits over .85, inside the band (confounded:
the lanes lie on the band's brightest stars). Darkening, from the term renders (night-rich, ${base}): glow through dust over glow alone in lanes / clear band
${['night-rich', base].map(n => `${V[n].darkening.dust_lane} / ${V[n].darkening.dust_clear}`).join(' and ')}; the picture's star-free light over glow alone
${['night-rich', base].map(n => `${V[n].darkening.picture_lane} / ${V[n].darkening.picture_clear}`).join(' and ')}.
Shift: median / p90 change of the brightest stars' summed flux (7x7 aperture) for a quarter and a half pixel camera move.
Flicker (pick only): star step
p95 and summed flux rms at 1200 wide over 15.8 to 16.74 s (original .181 / .08%, night-rich .272 / .04%). Sky pass: ms at 1200x520, shared GPU, rough.
Zoom, ${pick}: stars ${P.star_zoom.map(s => `${s.zoom}x ${s.ratio}`).join(', ')} times those in the same window at 1x; mean change
${P.zoom.color_vs_wide.slice(1).map(x => pct(x)).join(', ')} (picture), ${P.zoom.probe_vs_wide.slice(1).map(x => pct(x)).join(', ')} (dust);
dust slope ${P.slope.map(s => s.slope).join(' / ')} at 6x / 15x.</p>
<table><tr><th>variant</th><th>band R/B</th><th>lanes</th><th>dust</th><th>stars</th><th>shift</th><th>flicker</th><th>sky ms</th><th>pre-launch = original</th></tr>
${shown.map(row).join('\n')}</table>
<p><a href="numbers.json">numbers.json</a></p>
`)
}
