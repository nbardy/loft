// Publish a portable file:// review. Archive the controls in this folder so even
// the two early feed frames survive removal of the old hidden render cache.
const fs = require('node:fs')
const path = require('node:path')
const {execFileSync} = require('node:child_process')
const {homedir} = require('node:os')
const out = process.env.ASTRA_OUT || path.join(homedir(),'git/loft/out/serenity-studies/astra-v3')
// Enter each sequence on the shot that shows the change. The filmstrip
// stays chronological, including the strap that hides the feed at frame 36.
const leads = {'Orbit':'planet-hero','Bridge':'bridge-wide','Feed tube':'feed-f74','Boost jet':'jet-14.2s'}
const groups = Object.keys(leads)
const versions = ['Previous Astra','Astra 6.3 · 6cec2803','★ Astra v3 Dial-In']
const plates = []
const controls = new Map()
const orbit = '../planet-v2/', synthesis = '../astra-synthesis/stills/', round3 = '../inserts-round3/'
function archive(src, file) {
  controls.set(file, src)
  return file
}
function plate(group, id, label, note, a, {b=synthesis+id, c=id+'-v3', ref}={}) {
  const paths = [a,b].map((src,i)=>archive(src+'.png','controls/'+['previous','6cec2803'][i]+'/'+id+'.png'))
  plates.push({group:groups[group],id,label,note,paths:[...paths,'stills/'+c+'.png'],ref})
}
plate(0,'planet-hero','The night coast',
  'Follow the edge of the water from the port lights to the snow line. Open the daylight view to compare the shape of the coast under the two light sources.',
  orbit+'stills/planet-iss-night-hero',{c:'planet-night-sunglint-hero',ref:'Sunglint · 41'})
plate(0,'flight-10.25s','Flight · 10.25 s',
  'Look along the green arc ahead of the bow, then between the nacelles for breaks in the clouds over the coast.',
  orbit+'stills/flight-10.25s-iss-night',{ref:'ISS · Alps'})
plate(0,'cockpit-wide-planet','Through the glass',
  'The first two views use the earlier cabin. The third looks out through the new windscreen at the moonlit coast on preset 43.',
  synthesis+'previous/cockpit-wide-planet',{ref:'Bridge · wide'})
plate(0,'planet-cassini','The outbreak',
  'Follow the spiral into its rust-colored wake. Compare the smaller curls on either side of the bright equator and the shadow below the rings.',
  orbit+'stills/planet-cassini-ringed',{ref:'Cassini'})

const probe = (version,id) => 'work/'+version+'/probe/'+id
for (const [id,label,note,ref] of [
  ['wide','Two stations','Start at the ribbed post between the windows. Follow it down to the equipment cases between the consoles.','Bridge · wide'],
  ['oblique','Across the aisle','This angle looks across the pilot’s station into the well. Check where each console turns the corner beside the seat.','Bridge · deck'],
  ['beat44','44 · First light','Watch the first cyan reflections reach the toys and the painted console.','Bridge · brow'],
  ['shoulder','Over the shoulder','The camera reaches the grip at frame 84. Compare the separation between the switch banks, the throttle and the seats.'],
  ['beat84','84 · The grip','A closer lens on the same beat shows the fingers closing over the handle and their reflection in the housing.'],
  ['beat124','124 · Ignition','The lever reaches its stop two frames before the cut. Look for the last travel lamp and the edge of the wrist.']
]) {
  const name = 'bridge-'+id
  if (id==='oblique') plate(1,name,label,note,probe('92f70308',name),{b:probe('6cec2803',name),ref})
  else plate(1,name,label,note,synthesis+'previous/'+name,{ref})
}
for (const [frame,label,note] of [
  [36,'The strap','The camera is still above the sight glass. The next view holds the same simulation time and moves in to the tube.'],
  [58,'First pass','Watch the first bright streaks slip under the brass collar as the camera descends.'],
  [74,'Inside the bore','Trace the bright fragments back through their torn wakes. The darker folds show how much light the gas absorbs.'],
  [82,'Wall graze','Look along the inside edge of the quartz for the flare and the change of direction.']
]) {
  const id = 'feed-f'+frame
  plate(2,id,frame+' · '+label,note,round3+'frames/feed/00'+frame,
    {b:frame<74?'../astra-synthesis/.feed/frames/00'+frame:synthesis+id})
  if (frame===36) {
    const close = id+'-glass'
    plate(2,close,'36 · Inside the glass','The frame 74 camera holds on the early flow at frame 36. All three versions use the same lens and clock.',
      probe('92f70308',close),{b:probe('6cec2803',close)})
  }
}
for (const [time,label,note] of [
  [13.2,'Ignition','Compare the width of the exhaust where it leaves the nozzle.'],
  [13.6,'Acceleration','Trace the straight core and the first ripples in the older gas.'],
  [13.8,'Shear','The edge of the wake starts to fold as it approaches the camera.'],
  [14.2,'Peak burn','Compare the brightest part of the gas and the texture that remains inside it.'],
  [14.6,'Cooling','Watch the wake widen into amber filaments.'],
  [14.7,'Afterglow','Check the remaining light against the stars. The split clip follows the wake beyond this frame.']
]) {
  const id = 'jet-'+time+'s'
  plates.push({group:groups[3],id,label:time+' s · '+label,size:'2400 × 1040',
    note:'A is final, B is final-tamed and C is final-staged. '+note,
    paths:['final','final-tamed','v3'].map(v=>'stills/'+id+'-'+v+'.png')})
}
const refs = [
  ['ISS · Alps',orbit+'refs/ref1_iss_alps_night.jpg','planet-hero'],
  ['ISS · Ocean',orbit+'refs/ref5_nasa_iss_sunglint_ocean.jpg','planet-hero'],
  ['Sunglint · 41',synthesis+'planet-sunglint.png','planet-hero'],
  ['Cassini',orbit+'refs/ref3_cassini_pia14900.jpg','planet-cassini'],
  ...['brow','deck','wide'].map((name,i)=>['Bridge · '+name,round3+'refs/ref'+(i+1)+'_serenity_bridge.jpg',i===1?'bridge-oblique':'bridge-wide'])
].map(([name,src,id])=>[name,archive(src,'refs/'+path.basename(src)),id])
const movies = [
  ['Bridge','cockpit-v3.mp4',127,leads.Bridge],['Feed tube','feed-v3.mp4',96,leads['Feed tube']],
  ['Boost · split','jet-v3-split.mp4',60],['Boost · staged','jet-final-staged.mp4',60,leads['Boost jet']]
].map(([name,file,min,poster])=>{
  const [m]=JSON.parse(execFileSync('ffprobe',['-v','error','-select_streams','v:0','-show_streams','-of','json',path.join(out,file)])).streams
  const [n,d]=m.avg_frame_rate.split('/').map(Number)
  if (m.codec_name!=='h264' || n/d!==24 || !(Number(m.nb_frames)>=min) || (min!==60 && Number(m.nb_frames)!==min))
    throw Error('Unexpected track in '+file)
  return [name,file,m.nb_frames+' frames · 24 fps',poster && plates.find(p=>p.id===poster).paths[2]]
})
const files = new Set([...plates.flatMap(p=>p.paths),...[...refs,...movies].map(r=>r[1])])
const errors = []
for (const file of files) {
  const src = path.resolve(out,controls.get(file)||file)
  if (!fs.existsSync(src) || !fs.statSync(src).size) { errors.push(src); continue }
  if (file.endsWith('.png')) {
    const data=fs.readFileSync(src)
    const scale=file.startsWith('stills/jet-')?2:1
    if (data.readUInt32BE(16)!==1200*scale || data.readUInt32BE(20)!==520*scale) errors.push('size '+src)
  }
}
if (errors.length) throw Error(errors.join('\n'))
for (const [file,src] of controls) {
  const dest=path.join(out,file)
  fs.mkdirSync(path.dirname(dest),{recursive:true})
  fs.copyFileSync(path.resolve(out,src),dest,fs.constants.COPYFILE_FICLONE)
}
const data = {title:'Astra v3 Dial-In',groups,leads,versions,plates,movies,refs,audio:[],alternates:[]}
const html = fs.readFileSync(path.join(__dirname,'../astra_synthesis/review.html'),'utf8')
fs.writeFileSync(path.join(out,'index.html'),html.replace('/* STUDY */',JSON.stringify(data)))
console.log(plates.length,'triptychs,',files.size,'unique assets, 0 missing')
