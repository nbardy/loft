// Stars study: render every variant in variants.js through the forked graph.
//   node scenes/serenity_studies/stars/study.cjs            sheet, finalists, clips, hires, index.html
//   node scenes/serenity_studies/stars/study.cjs measure [NAME...]   flicker, AV1 and sky-pass cost
// Each variant's work is one GPU batch through agent-build --gpu-share. Results
// are cached by a hash of everything that can change the pixels, so a rerun
// renders only variants whose handler (or the shared code) changed.
const path = require('node:path'), fs = require('node:fs'), os = require('node:os')
const crypto = require('node:crypto'), {execFileSync, spawnSync} = require('node:child_process')

const root = path.resolve(__dirname, '../../..')
process.chdir(root)
const here = 'scenes/serenity_studies/stars'
const graph = here + '/fitted.loft'
const variants = require('./variants.js')
const out = path.join(os.homedir(), 'git/loft/out/serenity-studies/stars')
const cache = path.join(out, 'cache')
const scratch = path.join(root, 'out/stars-study')
const loft = path.join(root, 'target/lab/loft')
const gate = path.join(os.homedir(), '.local/bin/agent-build')
const SHEET = 16.5, FINALS = [7.0, 10.25, 13.1], SMALL = '1200x520', LARGE = '2400x1040'
const clipTimes = Array.from({length: 97}, (_, i) => 14 + i / 24)

// ---- Rendering one frame (runs inside a GPU batch) ----
function renderer() {
  const {prepare, dir} = require('../../orbital_burn/fitted-assets.cjs')
  const rig = require('../../orbital_burn/fitted-lens.js')()
  const {hashes} = prepare()
  const tables = path.join(scratch, 'tables')
  fs.mkdirSync(tables, {recursive: true})
  return ({index, time, size, file, extra = [], zoom = 0, anchor = [0, 0], probe = false, native = false, term = 0}) => {
    const [w, h] = size.split('x').map(Number)
    fs.mkdirSync(path.dirname(file), {recursive: true})
    // The unforked original, for the variant 0 match.
    if (native) return execFileSync(process.execPath, ['scenes/orbital_burn/fitted-native.cjs', 'Flight', String(time), size, file],
      {encoding: 'utf8', stdio: ['ignore', 'pipe', 'inherit']})
    const pose = rig.pose('Flight', time)
    pose.pass = 0
    pose.local = 0
    // Rows 0-10 are fitted-native's camera; row 11 picks the sky.
    const lens = new Float32Array(48)
    lens.set(rig.pack(pose, w, h))
    lens[44] = index
    // Study instruments (see lsDeep): zoom about `anchor`, and the dust probe.
    lens[45] = term ? -(10 + term) : probe ? -Math.max(1, zoom) : zoom
    lens[46] = anchor[0]
    lens[47] = anchor[1]
    const data = {Lens: lens, Dials: rig.dials(), Gear: rig.gearRows(pose.fold)}
    const args = ['render', graph, '--size', size, '--time', String(time), '--out', file]
    for (const [key, v] of Object.entries(data)) fs.writeFileSync(path.join(tables, key + '.bin'), v)
    for (const key of Object.keys(hashes)) args.push('--table', key + '=' + dir + '/' + key + '.bin')
    for (const key of Object.keys(data)) args.push('--table', key + '=' + path.join(tables, key + '.bin'))
    args.push('--preroll', 'collect=' + (rig.steps(time) - 1), ...extra)
    return execFileSync(loft, args, {encoding: 'utf8', stdio: ['ignore', 'pipe', 'inherit']})
  }
}

function batch(jobsFile) {
  const jobs = JSON.parse(fs.readFileSync(jobsFile, 'utf8'))
  const render = renderer()
  const results = jobs.map(job => render(job))
  fs.writeFileSync(jobsFile + '.out', JSON.stringify(results))
}

// Queue one batch on the GPU gate and return each job's stdout.
function gpu(label, jobs) {
  if (!jobs.length) return []
  const file = path.join(scratch, 'jobs-' + label + '.json')
  fs.mkdirSync(scratch, {recursive: true})
  fs.writeFileSync(file, JSON.stringify(jobs))
  const cmd = [process.execPath, __filename, '--batch', file]
  // A 1200x520 frame peaks at 0.9 GiB, a 2400x1040 one under 2.
  const mem = jobs.some(j => j.size === LARGE) ? '2' : '1'
  const gated = fs.existsSync(gate)
    ? [gate, '--gpu-share', '--mem', mem, '--max-wait', '60', '--max-minutes', '10', label + ' stars study', ...cmd] : cmd
  console.log(`${label}: ${jobs.length} frames`)
  const run = spawnSync(gated[0], gated.slice(1), {stdio: 'inherit'})
  if (run.status !== 0) throw Error(`${label}: GPU batch failed with status ${run.status}`)
  return JSON.parse(fs.readFileSync(file + '.out', 'utf8'))
}

// ---- The variant table against sky.wgsl ----
function source() {
  const text = fs.readFileSync(here + '/sky.wgsl', 'utf8')
  const cases = [...text.matchAll(/case (\d+)u: \{ return (\w+)\(ray,pixel\); \}/g)].map(m => [+m[1], m[2]])
  const want = variants.map((v, i) => [i, v.fn])
  if (JSON.stringify(cases) !== JSON.stringify(want))
    throw Error('sky.wgsl dispatch ' + JSON.stringify(cases) + ' does not match variants.js ' + JSON.stringify(want))
  const names = new Set()
  const blocks = {}
  for (const v of variants) {
    if (!/^[a-z][a-z0-9-]*$/.test(v.name) || names.has(v.name)) throw Error('Bad or repeated variant name ' + v.name)
    names.add(v.name)
    const m = text.match(new RegExp(`// variant ${v.name}\\n([\\s\\S]*?)// end ${v.name}\\n`))
    if (!m || !m[1].includes(`fn ${v.fn}(`)) throw Error(`sky.wgsl has no "// variant ${v.name}" block defining ${v.fn}`)
    blocks[v.name] = m[0]
  }
  // Shared code is everything outside the variant blocks and the dispatcher.
  let shared = text.replace(/\/\/ dispatch\n[\s\S]*?\/\/ end dispatch\n/, '')
  for (const b of Object.values(blocks)) shared = shared.replace(b, '')
  const stat = fs.statSync(loft)
  const common = [shared, fs.readFileSync(graph, 'utf8'), renderer.toString(),
    String(stat.size) + ':' + stat.mtimeMs, fs.readFileSync('out/fitted-loft/assets.json', 'utf8')].join('\0')
  // A block that calls a function defined in another block also hashes that
  // block (transitively): reveal2-bold calls reveal2, which calls the original.
  const defines = Object.fromEntries(Object.entries(blocks).map(([n, b]) => [n, [...b.matchAll(/fn (\w+)\(/g)].map(m => m[1])]))
  const uses = name => Object.keys(blocks).filter(o => o !== name && defines[o].some(f => blocks[name].includes(f + '(')))
  const keys = {}
  for (const v of variants) {
    const seen = new Set([v.name]), todo = [v.name]
    while (todo.length) for (const o of uses(todo.pop())) if (!seen.has(o)) { seen.add(o); todo.push(o) }
    const deps = [...seen].filter(n => n !== v.name).sort().map(n => '\0' + blocks[n]).join('')
    keys[v.name] = crypto.createHash('sha256').update(common + '\0' + blocks[v.name] + deps).digest('hex').slice(0, 16)
  }
  return keys
}

const stamp = t => t.toFixed(3)
const still = (key, time, size) => path.join(cache, key, `${stamp(time)}@${size}.png`)
const sh = (cmd, args) => execFileSync(cmd, args, {stdio: ['ignore', 'ignore', 'inherit']})
const webp = (src, dst) => sh('magick', [src, '-quality', '95', '-define', 'webp:lossless=false', dst])

function encode(frames, dst, crf = 42) {
  fs.mkdirSync(path.dirname(dst), {recursive: true})
  sh('ffmpeg', ['-y', '-v', 'error', '-framerate', '24', '-i', path.join(frames, '%03d.png'),
    '-c:v', 'libsvtav1', '-preset', '10', '-crf', String(crf), '-pix_fmt', 'yuv420p', dst])
}

function study() {
  const keys = source()
  for (const [index, v] of variants.entries()) {
    if (v.round) continue
    const key = keys[v.name]
    const jobs = []
    const want = [[SHEET, SMALL], ...(v.finalist ? FINALS.map(t => [t, SMALL]) : []), ...(v.hires ? [[SHEET, LARGE]] : [])]
    for (const [time, size] of want)
      if (!fs.existsSync(still(key, time, size))) jobs.push({index, time, size, file: still(key, time, size)})
    const clip = path.join(cache, key, 'clip.mp4'), clip30 = path.join(cache, key, 'clip-crf30.mp4')
    const frames = path.join(scratch, 'clip-' + v.name)
    const missing = !fs.existsSync(clip) || (v.lowCrf && !fs.existsSync(clip30))
    if (missing)
      clipTimes.forEach((time, i) => jobs.push({index, time, size: SMALL, file: path.join(frames, String(i).padStart(3, '0') + '.png')}))
    gpu(v.name, jobs)
    if (missing) {
      encode(frames, clip)
      if (v.lowCrf) encode(frames, clip30, 30)
      fs.rmSync(frames, {recursive: true})
    }
  }
  publish(keys)
}

function publish(keys) {
  for (const d of ['clips', 'stills', 'hires']) fs.mkdirSync(path.join(out, d), {recursive: true})
  const tiles = [], finals = []
  for (const v of variants.filter(v => !v.round)) {
    const key = keys[v.name]
    fs.copyFileSync(path.join(cache, key, 'clip.mp4'), path.join(out, 'clips', v.name + '.mp4'))
    if (v.lowCrf) fs.copyFileSync(path.join(cache, key, 'clip-crf30.mp4'), path.join(out, 'clips', v.name + '-crf30.mp4'))
    webp(still(key, SHEET, SMALL), path.join(out, 'stills', `${v.name}-16.5.webp`))
    tiles.push(['-label', v.name, still(key, SHEET, SMALL)])
    if (v.finalist) for (const t of FINALS) finals.push(['-label', `${v.name} ${t} s`, still(key, t, SMALL)])
    if (v.hires) webp(still(key, SHEET, LARGE), path.join(out, 'hires', `${v.name}-16.5-2400.webp`))
  }
  const montage = (list, columns, dst) => {
    const png = dst.replace(/\.webp$/, '.png')
    sh('magick', ['montage', ...list.flat(), '-tile', columns + 'x', '-geometry', '800x347+6+6', '-background', '#111',
      '-fill', '#ddd', '-pointsize', '22', png])
    webp(png, dst)
    fs.rmSync(png)
  }
  montage(tiles, 2, path.join(out, 'sheet-16.5.webp'))
  montage(finals, 3, path.join(out, 'finalists-7.0-10.25-13.1.webp'))
  const esc = s => s.replace(/&/g, '&amp;').replace(/</g, '&lt;')
  const kb = f => Math.round(fs.statSync(path.join(out, 'clips', f)).size / 1024) + ' KB'
  const video = f => `<video src="clips/${f}" controls loop muted playsinline preload="metadata"></video>`
  const rows = variants.filter(v => !v.round).map(v => `<figure><figcaption><b>${v.name}</b> ${esc(v.line)}${v.lowCrf ? ` CRF 42, ${kb(v.name + '.mp4')}:` : ''}</figcaption>
${video(v.name + '.mp4')}${v.lowCrf ? `<figcaption>The same frames at CRF 30, ${kb(v.name + '-crf30.mp4')}:</figcaption>${video(v.name + '-crf30.mp4')}` : ''}</figure>`)
  const hires = variants.filter(v => v.hires && !v.round).map(v => `<figure><figcaption><b>${v.name}</b> 2400x1040 at 16.5 s</figcaption>
<a href="hires/${v.name}-16.5-2400.webp"><img src="hires/${v.name}-16.5-2400.webp"></a></figure>`)
  fs.writeFileSync(path.join(out, 'index.html'), `<!doctype html><meta charset="utf-8"><title>Serenity stars study</title>
<style>body{background:#0b0d0e;color:#ccd;font:15px/1.4 system-ui;margin:24px;max-width:1260px}video,img{width:100%;display:block}
figure{margin:0 0 28px}figcaption{margin:0 0 6px}h2{font-weight:500;margin-top:40px}</style>
<h1>Closing sky, stars study</h1><p>Clips run 14.0 to 18.0 s at 24 fps, 1200x520, SVT-AV1 CRF 42. Live raster, same camera.</p>
<h2>Clips</h2>${rows.join('\n')}
<h2>Every variant at 16.5 s</h2><img src="sheet-16.5.webp">
<h2>Finalists behind the ship: 7.0, 10.25 and 13.1 s</h2><img src="finalists-7.0-10.25-13.1.webp">
<h2>2400x1040 at 16.5 s</h2>${hires.join('\n')}
`)
  console.log(path.join(out, 'index.html'))
}

// ---- Measurements: flicker over one second, AV1 survival, sky pass cost ----
function measure(names) {
  const keys = source()
  const chosen = names.length ? names : variants.map(v => v.name)
  const py = (...args) => execFileSync('uv', ['run', '-q', '--with', 'numpy', '--with', 'pillow', '--with', 'scipy',
    'python', here + '/measure.py', ...args], {encoding: 'utf8'}).trim()
  const report = {}
  for (const name of chosen) {
    const index = variants.findIndex(v => v.name === name)
    if (index < 0) throw Error('Unknown variant ' + name)
    const sizes = variants[index].hires || index === 0 ? [SMALL, LARGE] : [SMALL]
    const jobs = []
    fs.rmSync(path.join(scratch, 'flicker', name), {recursive: true, force: true})
    for (const size of sizes)
      // 15.8 to 16.74 s: reveal2 is fully up and the film's fade (16.77 s) has not begun.
      for (let i = 0; i < 46; i++)
        jobs.push({index, time: 15.8 + i / 48, size, file: path.join(scratch, 'flicker', name, size, String(i).padStart(3, '0') + '.png')})
    // Sky pass cost at 7.0 s (before any crossover) and 16.5 s: the same frame
    // with sky_a drawn once and 257 times, three times each.
    const cost = []
    for (const time of [7.0, SHEET]) for (let r = 0; r < 3; r++) for (const n of [1, 257])
      cost.push({index, time, size: SMALL, file: path.join(scratch, 'cost.png'),
        extra: ['--max-frame-ms', '1000000', '--repeat', 'sky_a..sky_a=' + n]})
    // Batches stay under the gate's ten-minute class limit: one per size, one for cost.
    for (const size of sizes) gpu(`measure-${name}-${size}`, jobs.filter(j => j.size === size))
    const outs = gpu('measure-' + name + '-cost', cost)
    const ms = outs.map(s => +s.match(/GPU frame ([\d.]+) ms/)[1])
    const entry = {}
    for (const [k, time] of [7.0, SHEET].entries()) {
      const m = ms.slice(6 * k, 6 * k + 6)
      const per = [0, 1, 2].map(r => (m[2 * r + 1] - m[2 * r]) / 256).sort((a, b) => a - b)
      entry['sky_pass_ms@' + time] = +per[1].toFixed(3)
      entry['frame_ms@' + time] = +[m[0], m[2], m[4]].sort((a, b) => a - b)[1].toFixed(2)
    }
    for (const size of sizes) {
      const dir = path.join(scratch, 'flicker', name, size)
      const files = fs.readdirSync(dir).filter(f => f.endsWith('.png')).sort().map(f => path.join(dir, f))
      entry['flicker@' + size] = JSON.parse(py('flicker', ...files))
      if (size === SMALL) {
        const av1 = path.join(scratch, 'flicker', name, 'av1.mp4'), back = path.join(scratch, 'flicker', name, 'av1-024.png')
        sh('ffmpeg', ['-y', '-v', 'error', '-framerate', '48', '-i', path.join(dir, '%03d.png'),
          '-c:v', 'libsvtav1', '-preset', '10', '-crf', '42', '-pix_fmt', 'yuv420p', av1])
        sh('ffmpeg', ['-y', '-v', 'error', '-i', av1, '-vf', 'select=eq(n\\,24)', '-frames:v', '1', back])
        const [a, b] = py('stats', files[24], back).split('\n').map(l => JSON.parse(l))
        entry.av1 = {stars_lossless: a.stars, stars_decoded: b.stars, survival_by_flux: JSON.parse(py('survival', files[24], back))}
      }
    }
    report[name] = entry
    console.log(JSON.stringify({[name]: entry}))
  }
  return report
}

const argv = process.argv.slice(2)
if (argv[0] === '--batch') batch(argv[1])
else if (argv[0] === 'measure') measure(argv.slice(1))
else if (argv[0] === 'keys') console.log(JSON.stringify(source(), null, 1))
else if (argv[0] === 'round5') require('./round5.cjs')({variants, source, gpu, still, cache, scratch, webp, encode, sh, here, out, SMALL, LARGE, SHEET, FINALS, clipTimes})
else if (argv[0] === 'round4') require('./round4.cjs')({variants, source, gpu, still, cache, scratch, webp, encode, sh, here, out, SMALL, LARGE, SHEET, FINALS, clipTimes})
else if (argv[0] === 'round3') require('./round3.cjs')({variants, source, gpu, still, cache, scratch, webp, encode, sh, here, out, SMALL, LARGE, SHEET, FINALS, clipTimes})
else if (argv.length === 0) study()
else throw Error('Usage: study.cjs | study.cjs measure [NAME...] | study.cjs round3 | study.cjs round4 | study.cjs round5')
