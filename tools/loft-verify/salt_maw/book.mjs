// The PDF and the offline reader share the same image positions and
// links. A camera, a pose and a simulated section have different ways
// back into the trail.
import {existsSync,readFileSync,writeFileSync,statSync,renameSync} from 'node:fs'
import {resolve} from 'node:path'
import {fileURLToPath} from 'node:url'
import assert from 'node:assert/strict'
const root=resolve(process.env.OUT||'out/sandworm_atlas')
const at=p=>resolve(root,p)
const text=p=>readFileSync(at(p),'utf8')
const ui=()=>readFileSync(new URL('./book.html',import.meta.url),'utf8')
const key=n=>String(n).padStart(2,'0')
const starts={
 'anatomy.html':'Cut through this section',
 'cutting.html':'Watch the shot',
 'motion/movement.html':'Move the body',
 'grades/paint.html':'Mix the colours',
 'trail.html':'Visit the study'
}
function caption(href){
 const [name,hash]=href.split('#')
 const a=new URLSearchParams(hash)
 if(a.has('set'))return 'Open '+a.get('set')+' · '+a.get('frame')
 if(a.has('shot'))return 'Open shot '+key(a.get('shot'))
 if(name.endsWith('.webp'))return 'Open the full print'
 assert(Object.hasOwn(starts,name),name)
 return starts[name]
}
export function book(assets,proof=false){
 const edition='book/edition.txt'
 if(!proof&&!existsSync(at(edition)))return null
 const dir=proof?'tmp/pdfs/':'book/'+text(edition).trim()+'/'
 const link=file=>{
    assert(!file.includes('..')&&statSync(at(file)).size>0,file)
    assets.add(file)
    return file
 }
 if(!proof)link(edition)
 const pages=JSON.parse(text(link(dir+(proof?'proof':'index')+'.json')))
 const pdf=link(proof?'tmp/pdfs/first-impressions.pdf':'output/pdf/Salt-Maw.pdf')
 const mb=Math.ceil(statSync(at(pdf)).size/(1024*1024))
 assert.equal(pages.length,16)
 for(const [i,p] of pages.entries()){
    assert.equal(p.number,i+1)
    const file=tag=>link(proof?dir+'proof-'+key(i+1)+'.png':dir+key(i+1)+tag+'.webp')
    p.large=file('')
    p.small=file('-page')
    p.mini=file('-mini')
    p.label=caption(p.href)
    link(p.href.split('#')[0])
    for(const q of p.images){
       link(q.src)
       link(q.href.split('#')[0])
       q.label=caption(q.href)
       const [x,y,w,h]=q.rect
       assert(x>=0&&y>=0&&x+w<=1080.01&&y+h<=720.01)
    }
    if(p.links)for(const item of p.links)assert.equal(item.number,pages[item.number-1].number)
 }
 const file=proof?'book-proof.html':'book.html'
 const html=ui().replace('/*EDITION*/null',()=>JSON.stringify({pages,pdf,mb}).replaceAll('<','\\u003c'))
 new Function(html.split('<script>')[1].split('</script>')[0])
 writeFileSync(at(file+'.next'),html)
 renameSync(at(file+'.next'),at(file))
 return link(file)
}
if(process.argv[1]&&resolve(process.argv[1])===fileURLToPath(import.meta.url)){
 const assets=new Set()
 const name=book(assets,process.argv.includes('--proof'))
 assert(name)
 console.log(name,assets.size,'files')
}
