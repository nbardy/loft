// Establish the set, inspect the aisle, then follow Wash’s controls.
// The wide holds the opening camera on the grip, as in planet/gallery.cjs.
const {watch}=require('./shots.js')
const wide=watch.keys[0]
const grip={...wide,eye:[.046,.481,1.83],target:[-.027,.447,2.043],lens:.564,roll:.013,aperture:.014}
const oblique={...wide,eye:[.049,.547,1.637],target:[.218,.398,1.972],lens:1.19,roll:.016}
const planet={...wide,eye:[.124,.498,1.770],target:[.157,.458,2.078],lens:.693,roll:0}
module.exports=[
  {name:'wide',frame:84,camera:wide},
  {name:'oblique',frame:84,camera:oblique},
  {name:'shoulder',frame:84},
  {name:'beat44',frame:44},
  {name:'beat84',frame:84,camera:grip},
  {name:'beat124',frame:124}
].map(s=>({...s,name:'bridge-'+s.name,shot:'cockpit',patch:watch}))
module.exports.push({name:'cockpit-wide-planet',frame:84,camera:planet,shot:'cockpit',
  patch:watch})

// Run directly to produce the review plates and the silent H.264 master.
// Keep the movie on the same cached frame jobs as its three moving proofs.
if(require.main===module){
  const fs=require('node:fs'),path=require('node:path'),home=require('node:os').homedir()
  const {execFileSync}=require('node:child_process')
  const out=path.resolve(process.env.ASTRA_OUT||path.join(home,'git/loft/out/serenity-studies/astra-v4'))
  const work=path.join(out,'work/bridge')
  const run=(...args)=>execFileSync(path.join(home,'.local/bin/agent-build'),args,{stdio:'inherit'})
  process.env.LOFT=path.join(home,'git/loft/target/lab/loft')
  process.env.INSERTS_OUT=work
  process.env.INSERTS_TABLES=path.join(work,'tables')
  const m=require('./inserts.cjs')
  m.sourceHash.value=m.sourceHash()
  const movie=m.shotJobs(watch)
  const plates=module.exports.map(({frame,camera,name})=>{
    const job=camera?m.job(m.frameRows(watch,frame,camera),m.frameTime(watch,frame),
      m.plan.size,m.graphOf(watch).file,0,m.extraSpec(watch)):movie[frame]
    return {name,job}
  })
  fs.mkdirSync(path.join(out,'stills'),{recursive:true})
  function render(jobs){
    const pending=jobs.filter(j=>!fs.existsSync(j.png))
    for(let i=0;i<pending.length;i+=42){
      const manifest=path.join(work,'batch-'+process.pid+'.json')
      fs.writeFileSync(manifest,JSON.stringify(pending.slice(i,i+42)))
      run('--gpu-burst','--gpu-util','35','--cpu-cores','1','--mem','1','--max-wait','90',
          '--max-minutes','5','Serenity bridge plates and dolly',
          process.execPath,require.resolve('./inserts.cjs'),'batch',manifest)
    }
  }
  render(plates.map(p=>p.job))
  for(const {name,job} of plates)fs.copyFileSync(job.png,path.join(out,'stills',name+'-v4.png'))
  // Hold the same rectangular field across sets. The earlier aisle has
  // no centre stem, so re-centring on its nearest post would mislead.
  for(const [label,src] of [
    ['previous','../astra-v3/controls/6cec2803/bridge-wide.png'],
    ['v3','../astra-v3/stills/bridge-wide-v3.png'],
    ['v4','stills/bridge-wide-v4.png']
  ])execFileSync('magick',[path.join(out,src),'-crop','216x216+476+64','+repage','-resize','300%',
    path.join(out,'stills','bridge-column-crop-'+label+'.png')])
  render(movie)
  const list=path.join(work,'frames.ffconcat')
  fs.writeFileSync(list,movie.map(j=>'file .cache/'+path.basename(j.png)).join('\n')+'\n')
  run('--light','--cpu-cores','2','--max-wait','90','ffmpeg','-v','error','-y','-r',String(m.plan.fps),
    '-f','concat','-safe','0','-i',list,'-c:v','libx264','-threads','2','-crf','15',
    '-pix_fmt','yuv420p','-movflags','+faststart',path.join(out,'cockpit-v4.mp4'))
}
