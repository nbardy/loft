import {readFileSync,readdirSync,writeFileSync,copyFileSync,existsSync} from 'node:fs'
import {resolve,dirname} from 'node:path'
import {fileURLToPath} from 'node:url'
const src=dirname(fileURLToPath(import.meta.url))
const root=resolve(process.env.OUT||'out/sandworm_atlas')
const read=p=>JSON.parse(readFileSync(resolve(root,p),'utf8'))
const titles=Object.fromEntries([...readFileSync(resolve(src,'boards.sh'),'utf8').matchAll(/^board (\w+) (\d+) "([^"]+)"/gm)].map(m=>[m[2]+'-'+m[1]+'.webp',m[3]]))
const groups=[
  [1,2,3,11,18,23,28,29,32,39,45,46,59,60],
  [10,14,16,19,20,24,25,31,33,40,41,42,43,44],
  [5,7,8,9,12,17,21,26,34,35,36,37,38,47,48],
  [4,6,13,15,22,27,30,49,50,51,52,53,54,55,56,57,58]
]
let count=0
const boards=readdirSync(resolve(root,'boards')).filter(x=>x.endsWith('.webp')).sort().map(x=>{
  const group=groups.findIndex(a=>a.includes(Number(x.slice(0,2))))+1
  if(!titles[x]||!group)throw Error('Unlabelled plate '+x)
  const study=x.slice(3,-5)
  count+=read(study+'/manifest.json').length
  return [x,titles[x],group]
})
if(boards.length!==Object.keys(titles).length)throw Error('Incomplete plate sequence, run boards.sh')
const stocks=read('grades/swatches.json')
const {target,results}=read('grades/reading2.json')
const tones=[['Reference',target.colors],['Sienna',results.find(x=>x.key==='fitted/fitted002.webp').colors]]
const {rows}=read('sand.json')
const ledger=read('patchproof/ledger.json')
const bytes=readFileSync(resolve(root,'patchproof/patchproof000.bin'))
// Inline the measured field so the book works even with file:// requests
// disabled. Round only the probe values. Volumes always come from f32.
if(bytes.length!==rows.length*3072*8||ledger.rows.length!==rows.length)throw Error('Incompatible sand histories')
const heights=Buffer.alloc(bytes.length/4)
for(let i=0;i<bytes.length/8;i++){
  const h=bytes.readFloatLE(8*i)
  if(!Number.isFinite(h))throw Error('Invalid sand height')
  heights.writeInt16LE(Math.round(h*1000),2*i)
}
const field={mm:heights.toString('base64'),net:ledger.rows.map(r=>r.sum),slip:ledger.rows.map(r=>r.exchange)}
const poses=read('action3/manifest.json').map(job=>({out:job.args.out,t:job.args.t}))
const beats=read('whip/manifest.json').filter((_,i)=>i%3===0).map(j=>j.args.t)
const html=readFileSync(resolve(src,'folio.html'),'utf8').replace('/*DATA*/null',()=>JSON.stringify({boards,stocks,rows,field,poses,beats,count,tones}))
const script=html.split('<script>')[1].split('</script>')[0]
new Function(script)
for(const file of ['NORTH_STAR.md','RESEARCH.md','README.md'])copyFileSync(resolve(src,file),resolve(root,file))
const assets=new Set(['README.md','height.webp','veil.webp','grades/swatches.json','grades/agreement.json','selected/manifest.json','spine/frames.json'])
for(const m of html.split('<script>')[0].matchAll(/(?:src|href|poster)="([^"#]+)"/g))assets.add(m[1])
for(const [src] of boards)for(const folder of ['boards','previews'])assets.add(folder+'/'+src)
for(const name of ['clay','whip','cards','cortex','bracket','action3','editions']){
  for(const {args} of read(name+'/manifest.json'))assets.add(name+'/'+args.out)
}
for(const [name] of stocks)assets.add('grades/'+name+'.cube')
for(const name of assets)if(!existsSync(resolve(root,name)))throw Error('Missing '+name)
writeFileSync(resolve(root,'index.html'),html)
writeFileSync(resolve(root,'assets.txt'),['index.html',...assets].join('\n')+'\n')
console.log({plates:boards.length,studies:count,assets:assets.size,bedSamples:rows.length})
