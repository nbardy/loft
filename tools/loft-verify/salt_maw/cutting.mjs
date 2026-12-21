// Build the viewing timeline from delivered exposures. The 108 stills
// provide the timing of an edit, never a measure of its render progress.
import {existsSync,readFileSync,renameSync,writeFileSync} from 'node:fs'
import {resolve} from 'node:path'
import assert from 'node:assert/strict'
const root=resolve(process.env.OUT||'out/sandworm_atlas')
const read=name=>JSON.parse(readFileSync(resolve(root,name+'.json')))
const notes=[
 'Keep the traveller on the right. The first few grains of sand appear beyond the stay just as we leave.',
 'The wake almost reaches the mast. At this distance the wind in the little pennant is still readable.',
 'The high fan opens on the right. A second spray rises behind the traveller. The mouth has to clear both of them.',
 'Give the three tongues time to separate against the light. The dark crescent below the lip carries into the close shot.',
 'Follow the red patch rather than the point above it. As the neck bends a thin line of light appears along the rim.',
 'This is the one clear look at the enamel in the film. Turn along the roots so the ranks overlap. Open the exposure four stops.',
 'The long tongue leads. Let the sand fall out of the frame. Hold the horizon while the body passes the sail.',
 'Drop to the height of the first bank. The jaw is still open when we see the first change in the sand beneath it.',
 'The long tongue digs in before the other two. Grains jump where the near lip bears down on the slope.',
 'Look out through the throat. The bright knot of sand separates into two streams as it comes towards the eye.',
 'Come out behind the neck. The shadow advances across the bank and a thickening passes down the animal.',
 'Hold on the mouth after it releases. A sliver of red comes back as the free tips draw apart again.',
 'Return to the top of the rise. This time the sun is behind the animal and the throat will close before it lands.',
 'Cross the bend in profile. The sail on the right gives the turn a scale that survives the cut to the next shot.',
 'Only fifteen frames here. The first pass stayed up on the ridge until the tip had already gone into the sand.',
 'Arrive 32 film frames sooner. See the last strip of light under the jaw, the point going in and the jets on both sides.',
 'Look through the gap before it closes. The animal has to occupy both openings long enough to see the arch.',
 'Let the last ring disappear. The sail is the only thing still crossing the ridge when we leave.'
]
function pack(){
 const {cuts}=read('overbank-cuts')
 const jobs=read('overbank')
 const shots=[]
 let offset=0
 for(let g=0;g<3;g++){
    const set='dailies'+g
    const current=read(set+'/manifest'),before=read('rush'+g+'/manifest')
    const views=read(set+'/bounds')
    assert(current.length===36&&before.length===36&&views.length===36)
    for(let r=0;r<6;r++){
       const j=6*g+r
       const {name,n,action,a,b,angle,pupil,count}=cuts[j]
       const stills=[]
       for(let i=0;i<6;i++){
          const index=6*r+i
          const {args,label}=current[index],v=views[index],old=before[index]
          const k=Math.round((n-1)*i/5)
          const f=jobs[offset+k]
          assert.equal(f.id,'f'+String(offset+k).padStart(4,'0'))
          assert.equal(v.status,0)
          for(const t of [args.t,f.t,v.t])assert(Math.abs(t-(a+(b-a)*k/n))<1.e-9)
          assert.equal(label.split(' / ')[0],name)
          assert.equal(old.label.split(' / ')[0],name)
          const live=args.live
          for(const key of ['yaw','height','exposure','focal_mm','roll','sun','sheet_lift','throw_m']){
             if(key in f.live)assert.equal(live[key],f.live[key],key+' on '+label)
          }
          const range=Math.hypot(...v.camera.map((z,k)=>z-v.tube[0].centre[k]))
          stills.push({pic:set+'/'+args.out,prior:'rush'+g+'/'+old.args.out,earlier:old.args.t,t:v.t,f:offset+k,
             range,lens:live.focal_mm,ground:v.clearance,open:v.tube[0].open,mouth:v.tube[0].area})
       }
       shots.push({name,begin:offset,n,action,a,b,angle,pupil,count,stills,note:notes[j]})
       offset+=n
    }
 }
 assert.equal(offset,912)
 assert.equal(notes.length,shots.length)
 assert.equal(shots[12].begin,572)
 return {shots,total:offset}
}
export function cutting(assets,films,extra){
 const data=pack()
 const full=films.find(f=>f.key==='overbank')
 data.master=full?.src
 data.stereo=!!full?.sound
 data.motion=extra.includes('motion/movement.html')
 if(!full&&existsSync(resolve(root,'overbank-rough.mp4')))assets.add('overbank-rough.mp4')
 for(const s of data.shots)for(const x of s.stills){
    assets.add(x.pic)
    assets.add(x.prior)
 }
 const code=JSON.stringify(data).replaceAll('<','\\u003c')
 const page=readFileSync(new URL('cutting.html',import.meta.url),'utf8').replace('/*EDIT*/null',()=>code)
 new Function(page.split('<script>')[1].split('</script>')[0])
 const path=resolve(root,'cutting.html')
 writeFileSync(path+'.next',page)
 renameSync(path+'.next',path)
 assets.add('cutting.html')
}
