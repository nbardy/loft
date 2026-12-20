// One matched shoot. Use the film and insert workers so all lenses, grading,
// mesh tables and subpixel exposures are the ones the production graphs use.
'use strict'
const fs=require('node:fs'), path=require('node:path'), os=require('node:os')
const {execFileSync}=require('node:child_process')
const b=require('../baseline/render.cjs')
const planets=require('./variants.js')
const out=b.mkdir(path.resolve(process.argv[2]||path.join(os.homedir(),'git/loft/out/serenity-studies/planet-v2/stills')))
const size='1200x520'
const r=b.resolve()
if(r.names.planet!=='iss-night'||r.names.sky!=='starlight-v4')throw Error('Gallery expects iss-night and starlight-v4 in baseline/picks.js')
const wide=b.inserts().plan.shots.find(s=>s.name==='cockpit').keys[0]
const frames=[
  ['cockpit-wide-iss-night',b.frameInsert(r,'cockpit',84,size,wide)],
  ['cockpit-shoulder-iss-night',b.frameInsert(r,'cockpit',84,size)],
  ['cockpit-beat124-iss-night',b.frameInsert(r,'cockpit',124,size)],
  ['flight-10.25s-iss-night',b.frame(r,10.25,size)],
  ['flight-side-iss-night',b.frame(r,12,size)],
  ['flight-16s-starlight-v4',b.frame(r,16,size)],
]
const bare=['iss-night','iss-terminator','cassini-ringed','iss-sunglint'].map(name=>({
  graph:'bare',id:planets.find(v=>v.name===name).id,time:10.25,size,
  file:path.join(out,'planet-'+name+(name==='iss-night'?'-hero':'')+'.png')
}))
const jobs=b.mkdir(path.resolve('out/serenity-study-planet/gallery'))
const manifest=(name,list)=>{
  const file=path.join(jobs,name+'-'+process.pid+'.json')
  fs.writeFileSync(file,JSON.stringify(list))
  return file
}
// A cold Metal pipeline for each of the two film graphs can take longer
// than one interactive slot. Group by graph so each finishes independently.
// The study worker runs inside the first slot and never requests a second.
b.pending.unshift({kind:'cmd',argv:[process.execPath,path.join(__dirname,'study.cjs'),'--worker',manifest('bare',bare)]})
for(const [name,batch] of [
  ['bridge',b.pending.filter(j=>j.kind!=='baseline')],
  ['flight',b.pending.filter(j=>j.kind==='baseline')]
]) {
  if(!batch.length)continue
  execFileSync(path.join(os.homedir(),'.local/bin/agent-build'),
    ['--gpu-burst','--gpu-util','50','--cpu-cores','2','--mem','1','--max-wait','45',
     '--max-minutes','5','Orbital review stills for '+name,
     process.execPath,require.resolve('../baseline/render.cjs'),'--batch',manifest(name,batch)],{stdio:'inherit'})
}
for(const [name,file] of frames)fs.copyFileSync(file,path.join(out,name+'.png'))
console.log('Wrote '+(frames.length+bare.length)+' stills to '+out)
