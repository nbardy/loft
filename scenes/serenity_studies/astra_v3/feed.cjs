// The strap still hides the glass at frame 36. To see the same simulation
// through the settled lens, shift only the ignition clock on frame 74.
const fs=require('node:fs'),path=require('node:path')
const {execFileSync}=require('node:child_process')
const {homedir}=require('node:os')
const {shots,fps}=require('../inserts/shots.js')
const shot=shots.find(s=>s.name==='feed')
const close={name:'feed-f36-glass',shot:'feed',frame:74,
  patch:{embers:{...shot.embers,start:shot.embers.start+(36-74)/fps}}}
module.exports=[close,...Array.from({length:Math.round(shot.seconds*fps)},(_,frame)=>
  ({name:'feed-'+String(frame).padStart(4,'0'),shot:'feed',frame}))]

if (require.main===module) {
  const out=process.env.ASTRA_OUT||path.join(homedir(),'git/loft/out/serenity-studies/astra-v3')
  const work=path.resolve(out,'work/feed')
  const env={...process.env,INSERTS_OUT:work,INSERTS_TABLES:path.join(work,'tables'),
    LOFT:path.join(homedir(),'git/loft/target/lab/loft')}
  // The inserts driver schedules its probe list through agent-build --gpu-share.
  execFileSync(process.execPath,[require.resolve('../inserts/inserts.cjs'),'probe',__filename],{env,stdio:'inherit'})
  const src=name=>path.join(work,'probe',name+'.png')
  fs.mkdirSync(path.join(out,'stills'),{recursive:true})
  for(const n of [36,58,74,82,'36-glass']) {
    const name='feed-f'+n
    fs.copyFileSync(src(n==='36-glass'?name:'feed-00'+n),path.join(out,'stills',name+'-v3.png'))
  }
  execFileSync(path.join(homedir(),'.local/bin/agent-build'),['--light','--cpu-cores','2',
    'ffmpeg','-v','error','-y','-framerate',String(fps),'-i',src('feed-%04d'),
    '-frames:v',String(module.exports.length-1),'-c:v','libx264','-threads','2','-crf','15','-preset','slow',
    '-pix_fmt','yuv420p','-movflags','+faststart',path.join(out,'feed-v3.mp4')],{stdio:'inherit'})
}
