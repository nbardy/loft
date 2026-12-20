#!/usr/bin/env node
// Renders the 6 missing on-top-of-Baseline-v3 comparison stills so every open visual
// vote in review-v3/index.html is compared directly against the latest v3 baseline.
'use strict'
const fs = require('node:fs')
const path = require('node:path')
const os = require('node:os')
const { execFileSync } = require('node:child_process')

const ROOT = path.resolve(__dirname, '../../..')
process.chdir(ROOT)

const OUT = path.join(os.homedir(), 'git/loft/out/serenity-studies/review-v3/stills')
const BASE_STILLS = path.join(os.homedir(), 'git/loft/out/serenity-studies/baseline/stills')
fs.mkdirSync(OUT, { recursive: true })

const JOBS = [
  { out: 'v3-2s-smolder-comet.png',   args: ['still', '2',    '--pick', 'look=smolder-comet', '--name', 'v3-2s-smolder-comet'] },
  { out: 'v3-5.6s-smolder-comet.png', args: ['still', '5.6',  '--pick', 'look=smolder-comet', '--name', 'v3-5.6s-smolder-comet'] },
  { out: 'v3-2s-ash-crust.png',       args: ['still', '2',    '--pick', 'look=ash-crust',     '--name', 'v3-2s-ash-crust'] },
  { out: 'v3-5.6s-ash-crust.png',     args: ['still', '5.6',  '--pick', 'look=ash-crust',     '--name', 'v3-5.6s-ash-crust'] },
  { out: 'v3-14s-jet-original.png',   args: ['still', '14',   '--pick', 'jet=original',       '--name', 'v3-14s-jet-original'] },
  { out: 'v3-16s-sky-original.png',   args: ['still', '16',   '--pick', 'sky=original',       '--name', 'v3-16s-sky-original'] },
]

for (const job of JOBS) {
  const dst = path.join(OUT, job.out)
  if (fs.existsSync(dst)) {
    console.log(`[CACHED] ${job.out}`)
    continue
  }
  console.log(`[RENDER] ${job.out} ...`)
  execFileSync('node', ['scenes/serenity_studies/baseline/render.cjs', ...job.args], { stdio: 'inherit' })
  // baseline/render.cjs writes into baseline/stills/<name>-<t>.png or <name>.png; find newest matching file
  const prefix = job.args[job.args.indexOf('--name') + 1]
  const hits = fs.readdirSync(BASE_STILLS)
    .filter(f => f.startsWith(prefix) && f.endsWith('.png'))
    .map(f => ({ f, mtime: fs.statSync(path.join(BASE_STILLS, f)).mtimeMs }))
    .sort((a, b) => b.mtime - a.mtime)
  if (!hits.length) throw Error(`Expected output starting with ${prefix} in ${BASE_STILLS}`)
  fs.copyFileSync(path.join(BASE_STILLS, hits[0].f), dst)
  console.log(`  -> copied ${hits[0].f} to ${dst}`)
}
console.log('Done: all 6 Baseline v3 delta stills ready.')
