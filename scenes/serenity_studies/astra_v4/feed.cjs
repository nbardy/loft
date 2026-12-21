// Repeat the v3 dolly and the extra glass view at frame 36. Only the
// combustion and ricochet clocks change, inside the sight-glass shader.
const fs=require('node:fs'),path=require('node:path')
const {execFileSync}=require('node:child_process')
const {homedir}=require('node:os')
const {fps}=require('../inserts/shots.js')
const probes=require('../astra_v3/feed.cjs')

const out=path.resolve(process.env.ASTRA_OUT||path.join(homedir(),'git/loft/out/serenity-studies/astra-v4'))
const work=path.join(out,'work/feed')
const env={...process.env,INSERTS_OUT:work,INSERTS_TABLES:path.join(work,'tables'),
  LOFT:path.join(homedir(),'git/loft/target/lab/loft')}
// The insert driver submits the uncached probes through agent-build --gpu-share.
execFileSync(process.execPath,[require.resolve('../inserts/inserts.cjs'),'probe',require.resolve('../astra_v3/feed.cjs')],
  {env,stdio:'inherit'})
const src=name=>path.join(work,'probe',name+'.png')
fs.mkdirSync(path.join(out,'stills'),{recursive:true})
for(const frame of [36,58,74,82,'36-glass']) {
  const label='feed-f'+frame
  fs.copyFileSync(src(frame==='36-glass'?label:'feed-00'+frame),path.join(out,'stills',label+'-v4.png'))
}
execFileSync(path.join(homedir(),'.local/bin/agent-build'),['--light','--cpu-cores','2',
  'ffmpeg','-v','error','-y','-threads','2','-framerate',String(fps),'-i',src('feed-%04d'),
  '-frames:v',String(probes.length-1),'-c:v','libx264','-threads','2','-crf','15','-preset','slow',
  '-pix_fmt','yuv420p','-movflags','+faststart',path.join(out,'feed-v4.mp4')],{stdio:'inherit'})
