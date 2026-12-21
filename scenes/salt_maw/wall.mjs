// Mount three original camera plates and three matching inserts at
// full resolution. The small colour chips are averages in the top print.
import {execFileSync} from 'node:child_process'
import {readFileSync,writeFileSync,mkdirSync} from 'node:fs'
import {resolve} from 'node:path'
import assert from 'node:assert/strict'
import {samples} from './check_colour.mjs'
const root=resolve(process.env.OUT||'out/sandworm_atlas')
const [folder,number,title]=process.argv.slice(2)
const read=dir=>JSON.parse(readFileSync(resolve(root,dir,'manifest.json')))
const out=resolve(root,folder)
mkdirSync(out,{recursive:true})
mkdirSync(resolve(root,'boards'),{recursive:true})
const close=read('insets')
const output=[]
const width=2616,gutter=60,margin=144
const W=2*margin+3*width+2*gutter,H=5268
const args=['-limit','thread','2','-limit','memory','612MiB','-limit','map','1024MiB','-size',W+'x'+H,'xc:#181410','-gravity','NorthWest']
const paper='#f7dfba',accent='#dd8752',sub='#d4baa1'
const type=(text,x,y,size,font='Avenir-Book',colour=paper)=>args.push('-font',font,'-pointsize',String(size),'-fill',colour,'-annotate','+'+x+'+'+y,text)
const slab=(x,y,w,h,c)=>args.push('-fill',c,'-draw','rectangle '+x+','+y+' '+(x+w-1)+','+(y+h-1))
const chips=src=>samples(src).map(s=>'#'+[0,1,2].map(k=>Math.round(s.reduce((a,c)=>a+c[k],0)/s.length).toString(16).padStart(2,'0')).join('').toUpperCase())
const jobs=[
 ['oxide','I','Rock','Oxide','10.83 m','Three rows in cross light'],
 ['claybank','II','Lift','Oxide','14.36 m','The rolled lower lip'],
 ['indigo','III','Rock','Azurite','10.83 m','The warm side of the tongue']]
type('S A L T   M A W      /      L O F T       +       S E L E C T E D    S T U D I E S',margin,63,44,'Avenir-Heavy',accent)
type(title,margin-5,116,198,'Baskerville')
type('PLATE     '+number,W-673,68,43,'Menlo-Regular',accent)
type('Two postures, three exposures',W-2763,146,73,'Baskerville',paper)
type('Sky, dust and shadow sampled from each finished print',W-2760,249,47,'Avenir-Book',sub)
for(const [i,[key,number,animal,stock,level,caption]] of jobs.entries()){
 const wide=read(key+'-print')[0]
 const part=close[i]
 const x=margin+i*(width+gutter)
 const src=resolve(root,key+'-print',wide.args.out)
 for(const k of ['stock','shoulder','jaw','lean','reach','twist','roll','cusp','row_depth','travel','brow','chine','carapace'])assert.equal(wide.args.live[k],part.args.live[k],k+' changed in '+key)
 assert.equal(wide.args.size,'2616x2736')
 assert.equal(part.args.size,'2616x1272')
 const colours=chips(src)
 for(const [j,take] of [wide,part].entries()){
   const file=j?resolve(root,'insets',take.args.out):src
   const name=key+(j?'-detail':'')+'.webp'
   args.push('(',file,')','-geometry','+'+x+'+'+(j?3360:382),'-composite')
   execFileSync('magick',['-limit','thread','2',file,'-quality','95',resolve(out,name)])
   output.push({label:take.label,args:{...take.args,out:name},colours})
 }
 type(number+'    /    '+animal,x,3143,94,'Baskerville')
 type(stock+'     ·     eye at '+level,x+1513,3178,51,'Avenir-Book',sub)
 slab(x,3295,width,3,'#654d3b')
 type(caption,x,4668,63,'Baskerville')
 type('DETAIL',x+width-180,4687,39,'Menlo-Regular',accent)
 for(let j=0;j<7;j++){
   const a=x+376*j
   slab(a,4817,360,180,colours[j])
   type(colours[j],a,5035,40,'Menlo-Regular',sub)
 }
}
writeFileSync(resolve(out,'manifest.json'),JSON.stringify(output,null,2))
const dest=resolve(root,'boards',number+'-'+folder+'.webp')
execFileSync('magick',[...args,'-quality','95',dest])
console.log(dest,W,H)
