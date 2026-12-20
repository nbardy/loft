#!/usr/bin/env node
// The whole film with the inserts, at 1200x520 and 24 fps.  node film.cjs queue|clip|sheet|probe
//   timeline: film to the cut, inserts (optional fifth, hinge, feed, sign, cockpit), then the launch from plan.resume.
//   queue   request every frame and render what is not cached (batches of 120 under agent-build)
//   clip    encode baseline-v2.mp4 (and original-film.mp4 from the film file, picture only)
//   sheet   sheet.webp (16 times, original above) and sheet-inserts.webp (one frame per insert)
// Any --pick/--original override applies, as in render.cjs; those runs write <label>-film.mp4 instead.
'use strict'
const fs=require('node:fs'), path=require('node:path'), os=require('node:os')
const {execFileSync}=require('node:child_process')
const b=require('./render.cjs')
const FILM_FILE=path.join(os.homedir(),'git/loft/out/serenity-cinema/Serenity-Cinema-48.mp4')
const FPS=24
const SHEET=[1,2,3,4,5,6,7,8.5,10.25,12,13.35,13.6,14,15,16.5,17.5]
const INSERT_SHOT={fifth:29,hinge:24,feed:48,sign:55,cockpit:82}
const py=(...args)=>execFileSync('uv',['run','-q','--with','pillow','python','-I',path.join(__dirname,'imgs.py'),...args.map(String)])

function timeline(r,{fifth=true}={}) {
  const I=b.inserts(), cut=I.plan.time, segs=[]
  const n=(a,z)=>Array.from({length:Math.round((z-a)*FPS)},(_,i)=>a+i/FPS)
  segs.push({name:'film-a',from:0,to:cut,files:n(0,cut).map(t=>b.frame(r,t))})
  if(fifth){const rr=b.fifthRun(r);segs.push({name:'fifth',files:n(0,b.FIFTH.seconds).map(u=>b.frame(rr,cut+u))})}
  for(const shot of I.plan.shots)segs.push({name:shot.name,files:Array.from({length:I.framesOf(shot)},(_,i)=>b.frameInsert(r,shot.name,i))})
  // The hand already plays up to the launch clock. Replaying from the
  // cut would reverse the ship's motion by almost two seconds.
  const resume=I.plan.resume
  segs.push({name:'film-b',from:resume,to:18,files:n(resume,18).map(t=>b.frame(r,t))})
  return segs
}
const origFrames=()=>{ // the sheet's originals: film frames through fitted-native.cjs, inserts through the all-original picks
  const r0=b.resolve({original:true}), out={film:{},insert:{}}
  for(const t of SHEET)out.film[t]=b.nativeFrame(t)
  for(const [k,f] of Object.entries(INSERT_SHOT))if(k!=='fifth')out.insert[k]=b.frameInsert(r0,k,f)
  return out
}
function main(argv) {
  const {over,rest}=b.parseOverrides(argv.slice(1))
  const cmd=argv[0], r=b.resolve(over), tag=Object.keys(over).length?b.label(over):'baseline-v2'
  const fifth=rest.includes('--fifth') // off by default: see README (the glass at 10.6 s is a solid wall of fire)
  if(cmd==='queue'||cmd==='clip'||cmd==='sheet'||cmd==='probe') {
    if(cmd==='probe') { // one frame of each segment, to look at before the long run
      const I=b.inserts(), files=[b.frame(r,5),b.frame(r,12.5),b.frame(r,15.5)]
      for(const k of Object.keys(INSERT_SHOT))files.push(k==='fifth'?b.frame(b.fifthRun(r),I.plan.time+INSERT_SHOT.fifth/FPS):b.frameInsert(r,k,INSERT_SHOT[k]))
      b.flush('probe'); console.log(files.join('\n')); return
    }
    const segs=timeline(r,{fifth})
    if(cmd==='sheet'){ for(const t of SHEET)b.frame(r,t); origFrames()
      for(const [k,f] of Object.entries(INSERT_SHOT))if(fifth||k!=='fifth')k==='fifth'?b.frame(b.fifthRun(r),b.inserts().plan.time+f/FPS):b.frameInsert(r,k,f) }
    b.flush(cmd)
    if(cmd==='queue')console.log(segs.map(s=>`${s.name}:${s.files.length}`).join(' '))
    if(cmd==='clip') {
      const all=segs.flatMap(s=>s.files)
      console.log(b.encodeClip(tag,all,FPS),all.length+' frames')
      fs.writeFileSync(path.join(b.OUT,'clips',tag+'.json'),JSON.stringify(segs.map(s=>({name:s.name,frames:s.files.length,from:s.from,to:s.to}))))
    }
    if(cmd==='sheet') sheet(r,fifth)
  } else if(cmd==='original') {
    const orig=path.join(b.mkdir(path.join(b.OUT,'clips')),'original-film.mp4')
    if(!fs.existsSync(orig))execFileSync('ffmpeg',['-v','error','-y','-i',FILM_FILE,'-an','-t','18','-vf','scale=1200:520:flags=lanczos,fps=24','-c:v','libsvtav1','-preset','10','-crf','42','-pix_fmt','yuv420p',orig],{env:{...process.env,SVT_LOG:'1'}})
    console.log(orig)
  } else throw Error('Usage: film.cjs queue|clip|sheet|probe|original [--pick ...] [--fifth]')
}
function sheet(r,fifth) {
  const d=b.mkdir(path.join(b.OUT,'sheet')), o=origFrames(), I=b.inserts()
  const wp=(src,name)=>{const f=path.join(d,name+'.webp');py('convert',src,f);return f}
  const pairs=SHEET.flatMap(t=>[o.film[t],b.frame(r,t)])
  py('sheet',path.join(b.OUT,'sheet.webp'),600,4,...SHEET,'--',...pairs)
  const names=Object.keys(INSERT_SHOT).filter(k=>fifth||k!=='fifth'), ip=[]
  for(const k of names) {
    const base=k==='fifth'?b.frame(b.fifthRun(r),I.plan.time+INSERT_SHOT.fifth/FPS):b.frameInsert(r,k,INSERT_SHOT[k])
    ip.push(o.insert[k]??'none',base)
  }
  py('sheet',path.join(b.OUT,'sheet-inserts.webp'),600,3,...names,'--',...ip)
  for(const t of SHEET){wp(b.frame(r,t),`base-${t}`);wp(o.film[t],`orig-${t}`)}
  console.log(path.join(b.OUT,'sheet.webp'))
}
main(process.argv.slice(2))
