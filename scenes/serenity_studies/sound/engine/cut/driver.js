// GPU bakes for the cut. Copied from ../bake.js (which is another worker's and read-only here): the hole check, the naga
// validation of every expanded module, and the agent-build command. Differences: any scene folder, any frame count, and
// nothing appended to use2/bakes.jsonl (this log is cut/bakes.jsonl under OUT).
const fs = require('node:fs'), path = require('node:path'), os = require('node:os')
const {execFileSync, spawnSync} = require('node:child_process')

const CUT = __dirname, ENGINE = path.join(CUT, '..'), ROOT = path.join(CUT, '../../../../..')
const OUT = path.join(os.homedir(), 'git/loft/out/audio-engine'), CHECK = path.join(OUT, 'check')
const RATE = 48000, N = 500, HZ = 96

// Every `key: value` argument of a dispatch must have its {{KEY}} hole in the shader it names (friction F21).
function holes(dir, scene) {
  const text = fs.readFileSync(path.join(dir, scene), 'utf8')
  for (const m of text.matchAll(/dispatch\("([^"]+)",\s*"(\w+)",\s*\d+((?:,\s*\w+:\s*"?[\w.\/-]+"?)*)\)/g)) {
    if (m[1].includes('stdlib')) continue
    const shader = fs.readFileSync(path.join(dir, m[1]), 'utf8')
    for (const a of m[3].matchAll(/(\w+):/g)) if (!shader.includes('{{' + a[1].toUpperCase() + '}}'))
      throw Error(`${scene}: dispatch of ${m[1]} passes ${a[1]}: but ${m[1]} has no {{${a[1].toUpperCase()}}}`)
  }
}

// loft check does not read WGSL (F20): expand every module with `loft show` and give it to naga.
function validate(dir, scene) {
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'cut-naga-'))
  const show = execFileSync(path.join(ROOT, 'target/lab/loft'), ['show', path.join(dir, scene)], {cwd: ROOT, maxBuffer: 1 << 28}).toString()
  const parts = show.split(/^\/\/ ===== module (\w+) =====$/m).slice(1)
  let n = 0
  for (let i = 0; i < parts.length; i += 2) {
    if (/^(cull|classify|present|Vis|Shade)/.test(parts[i])) continue
    const file = path.join(tmp, parts[i] + '.wgsl')
    fs.writeFileSync(file, parts[i + 1])
    try { execFileSync(path.join(os.homedir(), '.cargo/bin/naga'), [file], {stdio: 'pipe'}) }
    catch (e) { throw Error(`${scene}: naga rejects module ${parts[i]}:\n${e.stderr}`) }
    n++
  }
  fs.rmSync(tmp, {recursive: true})
  return n
}

// One bake. opts: dir, scene, sets [[k, v]...] (each name once: loft takes the FIRST --set of a name, F43, so a repeat
// is an error here), tables (a tables.json path), lead (ticks of run-in, trimmed except `keep` of them), keep (ticks of
// the lead kept in the output), frames (ticks after the lead), out (wav32f path), extra (more loft-tools args), why.
function bake(o) {
  holes(o.dir, o.scene)
  const modules = validate(o.dir, o.scene)
  const names = o.sets.map(([k]) => k)
  if (new Set(names).size !== names.length) throw Error(`a --set name is passed twice: ${names.join(' ')}`)
  const lead = o.lead ?? 0, keep = o.keep ?? 0
  fs.mkdirSync(path.dirname(o.out), {recursive: true})
  const cmd = [path.join(os.homedir(), '.local/bin/agent-build'), '--gpu-share', '--mem', '1', '--max-wait', '40',
    path.join(ROOT, 'target/lab/loft-tools'), 'dump', path.join(o.dir, o.scene), ...o.sets.flatMap(([k, v]) => ['--set', `${k}=${v}`]),
    '--stream', '--skip-render', '--fps', String(HZ), '--start', String(-lead / HZ), '--frames', String(lead + o.frames),
    '--samples-per-frame', String(N), '--trim-leading-samples', String((lead - keep) * N),
    '--tables', o.tables, '--table', `AudioOutBlock=${o.out}`, ...(o.extra ?? [])]
  console.log(`naga: ${modules} modules valid\n` + cmd.join(' '))
  const t = Date.now()
  const r = spawnSync(cmd[0], cmd.slice(1), {cwd: ROOT, stdio: ['inherit', 'inherit', 'pipe'], maxBuffer: 1 << 26})
  process.stderr.write(r.stderr)
  const wall = (Date.now() - t) / 1000, q = /acquired after (?:(\d+)m)?(\d+)s/.exec(r.stderr.toString())
  const queue = q ? Number(q[1] ?? 0) * 60 + Number(q[2]) : 0
  const log = {out: o.out, scene: o.scene, sets: o.sets, frames: o.frames, lead, why: o.why ?? '', wall_s: wall, queue_s: queue, bake_s: wall - queue, status: r.status}
  fs.mkdirSync(path.join(OUT, 'cut'), {recursive: true})
  fs.appendFileSync(path.join(OUT, 'cut/bakes.jsonl'), JSON.stringify(log) + '\n')
  if (r.status !== 0) throw Error(`bake ${o.out} exited ${r.status}`)
  console.log(`wall s ${wall.toFixed(1)} (GPU queue ${queue}, bake ${(wall - queue).toFixed(1)})`)
  return log
}

// The film's chamber on opening.loft: crystal (shell 1) or bright (2), the swarm spread the owner picked, the film's own throat
// left to film.js (throat_level 0). The 13 s cue is 1250 ticks after 140 ticks of swarm run-in (--frames 1390).
function chamber(shell) {
  const ref = JSON.parse(fs.readFileSync(path.join(CHECK, 'reference.json'))).levels
  const gains = JSON.parse(fs.readFileSync(path.join(OUT, 'use1/gains.json')))
  const name = shell === 1 ? 'crystal' : 'bright'
  const out = path.join(OUT, 'cut', `chamber-${name}.wav32f`)
  bake({dir: ENGINE, scene: 'opening.loft', tables: path.join(CHECK, 'tables.json'), lead: 140, frames: 1250, out,
    sets: [...Object.entries(ref), ['low_gain', gains[name]], ['shell', shell], ['rim', 0.4], ['throat_level', 0]],
    why: `chamber stem, ${name} shell, rim 0.4, 13 s`})
  return out
}

module.exports = {bake, chamber, holes, validate, ROOT, ENGINE, CUT, OUT, CHECK, RATE, N, HZ}
if (require.main === module) {
  const [step, arg] = process.argv.slice(2)
  if (step === 'chamber') console.log(chamber(arg === 'bright' ? 2 : 1))
  else { console.error('usage: driver.js chamber [crystal|bright]'); process.exit(2) }
}
