// One large portrait, a transverse section and two pieces at arm's
// length, with four times below. The swatches are read from the portrait.
import {execFileSync} from 'node:child_process'
import {readFileSync,mkdirSync} from 'node:fs'
import {resolve} from 'node:path'
import assert from 'node:assert/strict'
import {samples} from './check_colour.mjs'
const root=resolve(process.env.OUT||'out/sandworm_atlas')
const [folder,number,title]=process.argv.slice(2)
const jobs=JSON.parse(readFileSync(resolve(root,folder,'manifest.json')))
const file=i=>resolve(root,folder,jobs[i].args.out)
const sizes=['2520x2640','2664x1308','1320x1308','1320x1308',...Array(4).fill('1290x588')]
assert.deepEqual(jobs.map(j=>j.args.size),sizes)
const swatches=samples(file(0)).map(rows=>'#'+[0,1,2].map(k=>Math.round(rows.reduce((z,v)=>z+v[k],0)/rows.length).toString(16).padStart(2,'0')).join(''))
const W=5456,H=3854
const args=['-limit','thread','2','-limit','memory','512MiB','-limit','map','768MiB','-size',W+'x'+H,'xc:#181310','-gravity','NorthWest']
function type(text,x,y,size,font='Avenir-Book',color='#ebd4b5'){
  args.push('-font',font,'-pointsize',String(size),'-fill',color,'-annotate','+'+x+'+'+y,text)
}
const left=124,right=2668,top=337,stamp='Menlo-Regular'
type('S A L T   M A W       /       S E L E C T I O N        '+number,left,62,39,'Avenir-Heavy','#df8652')
type(title,left-3,111,157,'Baskerville','#ffe9c7')
swatches.forEach((c,i)=>{
  const x=right+i*382
  args.push('-fill',c,'-draw','rectangle '+x+',91 '+(x+369)+',202')
  type(c.toUpperCase(),x,224,34,stamp)
})
function put(i,x,y){args.push('(',file(i),')','-geometry','+'+x+'+'+y,'-composite')}
put(0,left,top)
put(1,right,top)
put(2,right,top+1332)
put(3,right+1344,top+1332)
type(jobs[0].label,left,3001,41)
type(jobs[2].label,right,3001,41)
type(jobs[3].label,right+1344,3001,41)
for(let i=0;i<4;i++){
  const x=left+1306*i
  put(i+4,x,3124)
  type(jobs[i+4].label,x,3742,37,stamp,'#da8b59')
}
mkdirSync(resolve(root,'boards'),{recursive:true})
const out=resolve(root,'boards',number+'-'+folder+'.webp')
execFileSync('magick',[...args,'-quality','95',out])
console.log(out,W,H)
