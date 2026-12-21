// One offline document. All links stay relative to the preserved study tree.
const fs = require('node:fs')
const path = require('node:path')
const { homedir } = require('node:os')
const root = process.env.ASTRA_OUT || path.join(homedir(),'git/loft/out/serenity-studies/astra-synthesis')
const swarm = '../helium-swarm/', first = '../helium-challenge/', planet = '../planet-v2/'
const groups = ['Orbit','Bridge','Cinema','Engine']
const plates = []
function plate(group, id, label, note, before, helium) {
  const paths = [before || 'stills/previous/'+id, helium || 'stills/helium/'+id, 'stills/'+id]
  plates.push({group:groups[group], id, label, note, paths:paths.map(s=>s+'.png')})
}
plate(0,'planet-hero','The night coast','Follow the light inland from the bay. The new rail corridors connect towns by rank. Above them, sodium and oxygen brighten at different tangent heights.',
  planet+'stills/planet-iss-night-hero',swarm+'planet-hybrid/planet-hero')
plate(0,'flight-10.25s','Flight · 10.25 s','Watch the diagonal limb behind the bow and the water between the nacelles. The middle plate uses the intact Helium 39 exposure. The archived hybrid Flight frame is corrupt.',
  planet+'stills/flight-10.25s-iss-night',first+'planet/flight-10.25s')
plate(0,'cockpit-wide-planet','Through the glass','The cabin lighting is held fixed here. Compare the atmosphere in the left pane and the coastal lights behind the starboard controls.')
plate(0,'planet-sunglint','Sunglint','Look for breaks in the cloud streets, shadows displaced onto the water and the shallow shelf at the eastern edge of the glint.',
  planet+'stills/planet-iss-sunglint',swarm+'clouds-polish/planet-sunglint')
plate(0,'planet-cassini','The outbreak','Trace the leading edge of the storm, then follow the equatorial ice and its projected shadow through the terminator.',
  planet+'stills/planet-cassini-ringed',swarm+'clouds-polish/planet-cassini')
plate(1,'bridge-wide','Wide · two seats','The opening camera holds on the grip. Check the shoulders of the seats against the amber switches and the cool edge of the windscreen.')
plate(1,'bridge-beat44','44 · The flash','Follow the cyan reflection from the dinosaur across the shelf. The toy itself emits during the flash.')
plate(1,'bridge-shoulder','Shoulder','The moving camera reaches its second key. Look at the CRT faces, the gooseneck pools and the shadows under the switches.')
plate(1,'bridge-beat84','84 · The grip','A second camera on the same grip. Look for the wrist turning into the grip and the palm lighting the housing.')
plate(1,'bridge-beat124','124 · Ignition','Two frames from the cut, the hand brings the lever home and the travel lamps reach the stop.')
for (const [camera,label,note] of [
  ['Flight','Flight · 10.25 s','Look at the projected shadow across the drive collar and the tips of the petals. The far shore lies outside the focus plane.'],
  ['Neck','Neck','Track the shadow edges across the louvers, brackets and individual pipes. The original neck and paint remain in all three frames.'],
  ['Cover','Access cover','A close check on the sun angle. Follow the change in relief across the two recessed plates and their fasteners.']
]) plate(2,'cinema-'+camera,label,note,camera==='Cover'?'stills/cinema-Cover-before':first+'cinema/baseline_'+camera,swarm+'cinema-ship/helium-hero_'+camera)
for (const [slug,label,note] of [
  ['side','Collar · profile','Compare the waist between the open petals and the ribbed neck. Both later versions keep the 0.467 radius and the stock bulb.'],
  ['whole','Collar · fittings','Follow the brass sleeves past the transition. The loupe shows how the ferrules now sit square to each straight glass tube.'],
  ['10.25s','Collar · 10.25 s','Judge the silhouette at shot scale. All three frames use the same night planet on preset 35.']
]) plate(3,'thick-ring-'+slug,label,note,'stills/previous-thick-ring-'+slug,'stills/helium-thick-ring-'+slug)
for (const frame of [74,82]) plate(3,'feed-f'+frame,frame+' · Feed tube',
  'Watch how the hot cores turn at the wall and leave trails inside the glass. All three clips use the same frame index.',
  '../inserts-round3/frames/feed/00'+frame,swarm+'feed-comets/f'+frame)

const movies = [
  ['Bridge','cockpit.mp4','127 frames'],
  ['Feed tube','feed.mp4','96 frames'],
  ['Boost · A/B',swarm+'jet-end-sky/jet-ab-split.mp4','60 frames'],
  ['Starlight v4',swarm+'jet-end-sky/end-sky-15-16.125s-starlight-v4.mp4','15.000–16.125 s']
]
const audio = ['aperture','firm','smooth-aperture'].map(name=>[name.replace('-',' '),swarm+'audio-mix/master-handover-'+name+'-nodoop.wav'])
const refs = [
  ['Alps',planet+'refs/ref1_iss_alps_night.jpg'],['Airglow',planet+'refs/ref2_iss_caribbean_airglow.jpg'],
  ['Ocean',planet+'refs/ref5_nasa_iss_sunglint_ocean.jpg'],['Cassini',planet+'refs/ref3_cassini_pia14900.jpg'],
  ...[1,2,3].map(i=>['Bridge '+i,'../inserts-round3/refs/ref'+i+'_serenity_bridge.jpg'])
]
const alternates = [
  ['Helium 39',first+'planet/planet-hero.png'],['Helium cloud test',swarm+'clouds-polish/planet-iss-night.png'],
  ['Challenger bridge',first+'bridge/cockpit-wide.png'],['Helium dolly',swarm+'bridge-motion/cockpit.mp4'],
  ['Earlier feed',swarm+'feed-comets/before/feed-h264.mp4'],['Untamed jet',swarm+'jet-end-sky/jet-final-untamed.mp4'],
  ['Tamed jet',swarm+'jet-end-sky/jet-final-tamed.mp4']
]
const links = [...plates.flatMap(s=>s.paths), ...[...movies,...audio,...refs,...alternates].map(row=>row[1])]
const errors = []
for (const url of new Set(links)) {
  const file = path.resolve(root,url)
  if (!fs.existsSync(file) || !fs.statSync(file).size) { errors.push(url); continue }
  if (url.endsWith('.png')) {
    const data = fs.readFileSync(file)
    if (data.readUInt32BE(16)!==1200 || data.readUInt32BE(20)!==520) errors.push('size '+url)
  }
}
if (errors.length) throw Error(errors.join('\n'))
const html = fs.readFileSync(path.join(__dirname,'review.html'),'utf8')
fs.writeFileSync(path.join(root,'index.html'),html.replace('/* STUDY */',JSON.stringify({groups,plates,movies,audio,refs,alternates})))
console.log(plates.length,'triptychs,',new Set(links).size,'unique assets, 0 missing')
