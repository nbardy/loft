// From the worktree root. Keep the flight lens, its 96 Hz preroll and
// starlight-v4 identical to the 10.25 s control.
const fs = require('node:fs')
const path = require('node:path')
const os = require('node:os')
const { execFileSync } = require('node:child_process')
const home = os.homedir()
process.env.LOFT ||= path.join(home,'git/loft/target/lab/loft')
const dialIn = process.argv.includes('--v3')
const out = process.env.ASTRA_OUT || path.join(home, 'git/loft/out/serenity-studies',dialIn?'astra-v3':'astra-synthesis')
const logs = path.join(out, dialIn?'work/coast':'logs')
const still = name => path.join(out, 'stills', name+'.png')
const run = (tool, ...args) => execFileSync(tool, args, {stdio:'inherit'})
const variants = require('../planet/variants.js')
const size = '1200x520', time = 10.25
const names = dialIn ? ['planet-night-sunglint-hero','planet-cassini-v3'] : ['planet-hero','planet-sunglint','planet-cassini']
const portraits = names.map((name,i) => {
  const id = (dialIn?43:40)+i
  if (variants[id].id!==id || (!dialIn && !variants[id].name.endsWith('-astra2'))) throw Error('Unexpected planet '+id)
  return {id, graph:'bare', size, time, file:still(name)}
})
fs.mkdirSync(logs, {recursive:true})
fs.mkdirSync(path.join(out,'stills'),{recursive:true})
// A cold Metal pipeline can consume most of an interactive slot. Submit
// the bare and fitted graphs independently, with the 1200x520 memory budget.
function batch(label, name, runner, mode, jobs) {
  const manifest = path.join(logs,name+'.json')
  fs.writeFileSync(manifest,JSON.stringify(jobs))
  run(path.join(home,'.local/bin/agent-build'), '--gpu-burst','--gpu-util','30','--cpu-cores','1','--mem','1',
    '--max-wait','60','--max-minutes','5',label,process.execPath,require.resolve(runner),mode,manifest)
}
batch('Orbital portraits','portraits','../planet/study.cjs','--worker',portraits)
// Resolve the drive trace before taking a render slot. On an empty cache
// its simulation needs a separate managed GPU batch.
process.env.BASELINE_OUT = path.join(dialIn?logs:out,'flight')
const b = require('../baseline/render.cjs')
const flight = b.frame(b.resolve({planet:variants[portraits[0].id].name,sky:'starlight-v4'}), time, size)
if (b.pending.length) batch('10.25 s flight plate','flight','../baseline/render.cjs','--batch',b.pending)
fs.copyFileSync(flight,still(dialIn?'flight-10.25s-v3':'flight-10.25s'))
