// The review folder travels without the render caches or the sibling galleries.
const fs = require('node:fs')
const path = require('node:path')
const {homedir} = require('node:os')
const {execFileSync} = require('node:child_process')
const out = path.resolve(process.env.ASTRA_OUT || path.join(homedir(),'git/loft/out/serenity-studies/astra-v4'))
const leads = {Jet:'jet-14.2s', Bridge:'bridge-wide', Feed:'feed-f74', Engine:'engine-sparks-peak', Orbit:'planet-hero'}
const versions = ['Previous · 6cec2803','Astra v3 · 96010be4','★ Astra v4 Final Polish']
const locked = ['Previous','Astra 6.3 · 6cec2803','★ Locked · Astra v3']
const copies = new Map()
const plates = []
function archive(src,file) {
  copies.set(file,path.resolve(out,'..',src))
  return file
}
function control(id) {
  return archive('astra-v3/controls/6cec2803/'+id+'.png','controls/previous/'+id+'.png')
}
function v3(id,name=id+'-v3') {
  return archive('astra-v3/stills/'+name+'.png','controls/v3/'+id+'.png')
}
function add(group,id,label,note,a=control(id),b=v3(id),extra={}) {
  plates.push({group,id,label,note,paths:[a,b,'stills/'+id+'-v4.png'],...extra})
}
for (const [time,label,note] of [
  ['13.2','Ignition','Follow the narrow jet out of the nozzle. The shock cells sit inside the first layer of smoke.'],
  ['13.8','Expansion','Look down the bright axis as the outer flow starts to roll past it.'],
  ['14.2','Peak burn','Move the divider over the core. The near side of the plume absorbs light from the far side.'],
  ['14.7','Afterglow','Track the cooling folds against the stars. The solo clip follows the wake past 15 seconds.']
]) {
  const id='jet-'+time+'s'
  add('Jet',id,time+' s · '+label,note,
    archive('astra-v3/stills/'+id+'-final-tamed.png','controls/previous/'+id+'.png'),v3(id),
    {cuts:[.21,.42],versions:['Previous · final-tamed',...versions.slice(1)]})
}
add('Bridge','bridge-wide','Forward windows','Compare the spine where it crosses the green horizon and where it meets the sill.',
  undefined,undefined,{ref:'Owner · full column'})
add('Bridge','bridge-column-crop','Column detail','A 3× enlargement of the wide shot. Trace the gasket, the conduit clamps and the return along the bottom of the glass.',
  'stills/bridge-column-crop-previous.png','stills/bridge-column-crop-v3.png',{ref:'Owner · sill'})
add('Bridge','cockpit-wide-planet','Through the glass','Look for the change in the edges of the post between deep space and the ocean.',
  undefined,undefined,{ref:'Owner · full column'})
for (const [id,label,note] of [
  ['oblique','Across the aisle','Check the edge of the glass from the opposite side of the cabin. The older set has a different aisle centerline.'],
  ['beat44','44 · Reach','Watch the hand approach the lever.'],
  ['shoulder','84 · Over the shoulder','The movie camera holds the wrist and the switch bank in the same frame.'],
  ['beat84','84 · Grip','Follow the silhouette from the forearm to the heel of the hand as the fingers close.'],
  ['beat124','124 · Ignition','Check how the wrist follows the throw as the lever comes to its stop.']
]) add('Bridge','bridge-'+id,label,note)
for (const [id,label,note] of [
  ['36','36 · Strap','The original dolly starts above the strap. Step forward for a closer view at this same instant.'],
  ['36-glass','36 · Through quartz','The frame 74 camera holds on the early flow.'],
  ['58','58 · First sight','Watch the sparks enter under the brass collar.'],
  ['74','74 · Wall strike','The slower flow meets the v3 timing here. Compare the sparks through the flame along the lower wall.'],
  ['82','82 · Rebound','Look for the turn away from the wall and the last glow of the scrape.']
]) add('Feed','feed-f'+id,label,note)
for (const [id,t] of [['early','0.9'],['peak','2.0']]) {
  const name='engine-sparks-'+id
  add('Engine',name,t+' s · '+(id==='early'?'First sparks':'Dark chamber'),
    'A shows the earlier bright chamber study. B is opening-v3-before. C keeps B’s bore lighting and adds the bouncing fragments.',
    archive('opening-v4/stills/v4-'+t+'s.png','controls/previous/'+name+'.png'),'stills/'+name+'-before.png',
    {versions:['Previous · bright study',...versions.slice(1)]})
}
for (const [id,label,src,ref] of [
  ['planet-hero','Night Coast · 43','planet-night-sunglint-hero','ISS · Alps'],
  ['planet-cassini','Outbreak · 44','planet-cassini-v3','Cassini']
]) {
  plates.push({group:'Orbit',id,label,ref,versions:locked,note:'Locked at 96010be4. The last plate is the approved v3 render.',
    paths:[archive('astra-v3/controls/previous/'+id+'.png','controls/orbit/'+id+'.png'),control(id),v3(id,src)]})
}
const refs = [
  ['Owner · full column','refs/owner_column_crop_1.png','bridge-column-crop'],
  ['Owner · sill','refs/owner_column_crop_2.png','bridge-column-crop'],
  ...[['Bridge · wide','ref3_serenity_bridge.jpg','bridge-wide'],['ISS · Alps','ref1_iss_alps_night.jpg','planet-hero'],
    ['Cassini','ref3_cassini_pia14900.jpg','planet-cassini']].map(([label,file,id])=>[label,archive('astra-v3/refs/'+file,'refs/'+file),id])
]
function track(file,kind) {
  const src=copies.get(file)||path.join(out,file)
  const [stream]=JSON.parse(execFileSync('ffprobe',['-v','error','-select_streams',kind+':0','-show_streams','-of','json',src])).streams
  if (!stream) throw Error('Missing track in '+file)
  return stream
}
const movies = [
  ['Staged v3 / Volumetric v4','jet-v4-split.mp4',60],
  ['Volumetric jet','jet-final-volumetric.mp4',60,'Jet'],
  ['Bridge','cockpit-v4.mp4',127,'Bridge'],
  ['Feed tube','feed-v4.mp4',96,'Feed'],
  ['Chamber sparks','engine-sparks-v4.mp4',60,'Engine']
].map(([title,file,n,group])=>{
  const m=track(file,'v')
  const [num,den]=m.avg_frame_rate.split('/').map(Number)
  if (m.codec_name!=='h264'||num/den!==24||Number(m.nb_frames)!==n) throw Error('Invalid clip '+file)
  return [title,file,n+' frames · 24 fps',group && plates.find(p=>p.id===leads[group]).paths[2]]
})
const audio = ['aperture','firm','smooth-aperture'].map(name=>{
  const file='master-handover-'+name+'-nodoop.wav'
  const url=archive('helium-swarm/audio-mix/'+file,'audio/'+file)
  const m=track(url,'a')
  if (+m.sample_rate!==48000 || m.channels!==2 || +m.duration!==18) throw Error('Unexpected master '+file)
  return [name.replace('-',' '),url]
})
for (const p of plates) {
  const sizes=p.paths.map(file=>{
    const buf=fs.readFileSync(copies.get(file)||path.join(out,file))
    if (buf.toString('ascii',1,4)!=='PNG') throw Error('Invalid PNG '+file)
    return [buf.readUInt32BE(16),buf.readUInt32BE(20)]
  })
  p.size=sizes[0].join(' × ')
  if(sizes.some(s=>s.join(' × ')!==p.size)) throw Error('Unmatched sizes '+p.id)
  p.aspect=sizes[0][0]/sizes[0][1]
}
const files=new Set([...plates.flatMap(p=>p.paths),...[...refs,...movies,...audio].map(r=>r[1])])
for (const file of files) {
  const dest=path.join(out,file)
  if(copies.has(file)) {
    fs.mkdirSync(path.dirname(dest),{recursive:true})
    fs.copyFileSync(copies.get(file),dest,fs.constants.COPYFILE_FICLONE)
  }
  if(!fs.statSync(dest).size) throw Error('Empty file '+file)
}
const data={title:'Astra v4',groups:Object.keys(leads),leads,versions,plates,movies,refs,audio,alternates:[]}
const html=fs.readFileSync(path.join(__dirname,'../astra_synthesis/review.html'),'utf8')
const page=html.replace('/* STUDY */',()=>JSON.stringify(data))
const temp=path.join(out,'index.tmp.html')
fs.writeFileSync(temp,page)
fs.renameSync(temp,path.join(out,'index.html'))
console.log(plates.length,'comparisons,',files.size,'unique assets, 0 missing')
