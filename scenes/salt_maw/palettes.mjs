// One negative under fourteen print responses. Read the actual exposures so
// the selective correction on Umber survives the trip into the paint box.
import {readFileSync,writeFileSync,renameSync} from 'node:fs'
import {execFileSync} from 'node:child_process'
import {resolve} from 'node:path'
import assert from 'node:assert/strict'
import {samples} from './check_colour.mjs'
import {root,sky,rgb,hex,avg,gap,mean} from './umber.mjs'
const read=path=>JSON.parse(readFileSync(resolve(root,path)))
const stocks=read('grades/swatches.json')
const shots=read('presshead/manifest.json').filter(j=>j.args.live.exposure===0)
const {goal,records:[oxide,umber]}=read('grades/umber.json')
const roles=['High sky','Low sky','Air','Horizon','Deep shade','Belly','Rust']
const folds=goal.map((_,i)=>'Fold '+String(i+1).padStart(2,'0'))
const groups=[]
function add(name,names,values,source){
    assert.equal(names.length,values.length)
    const swatches=names.map((label,i)=>{
        const color='#'+values[i].replace('#','').toUpperCase()
        assert(/^#[0-9A-F]{6}$/.test(color))
        return {label,color}
    })
    groups.push({name,source,swatches})
}
add('First light',roles,sky,'Reference I')
for(const [i,[name]] of stocks.entries()){
    const j=shots[i].args
    assert.equal(j.live.stock,i)
    const {stock,...live}=j.live
    const {stock:base,...negative}=shots[0].args.live
    assert.deepEqual(live,negative)
    assert.equal(j.t,shots[0].args.t)
    const source='presshead/'+j.out
    add(name,roles,samples(resolve(root,source)).map(a=>hex(avg(a))),source)
}
add('First fold',folds,goal,'Reference I')
for(const row of [oxide,umber])add(row.paper+' fold',folds,row.colors,'umberproof/u0s'+stocks.findIndex(x=>x[0]===row.paper)+'.png')
const swatches=groups.flatMap(({name,swatches})=>swatches.map(({label,color})=>[name+' '+label,color]))
assert.equal(swatches.length,135)
assert.equal(groups.length,18)
assert.equal(new Set(swatches.map(([n])=>n)).size,135)
const directory=resolve(root,'grades')
const path=ext=>resolve(directory,'Salt-Maw.'+ext)
const key=name=>'--salt-maw-'+name.toLowerCase().replaceAll(' ','-')
writeFileSync(path('json'),JSON.stringify({space:'sRGB',groups},null,2)+'\n')
writeFileSync(path('css'),':root {\n'+swatches.map(([n,c])=>'  '+key(n)+': '+c+';').join('\n')+'\n}\n')
writeFileSync(path('gpl'),'GIMP Palette\nName: Salt Maw\nColumns: 7\n#\n'+
  swatches.map(([n,c])=>rgb(c).map(a=>String(a).padStart(3)).join(' ')+'\t'+n).join('\n')+'\n')
function word(n){const b=Buffer.alloc(2);b.writeUInt16BE(n);return b}
function long(n){const b=Buffer.alloc(4);b.writeUInt32BE(n);return b}
function fraction(n){const b=Buffer.alloc(4);b.writeFloatBE(n/255);return b}
const title=name=>Buffer.concat([word(name.length+1),Buffer.from(name+'\0','utf16le').swap16()])
const blocks=[]
function block(tag,...v){
    const b=Buffer.concat(v)
    blocks.push(Buffer.concat([word(tag),long(b.length),b]))
}
for(const {name,swatches} of groups){
    block(0xc001,title(name))
    for(const {label,color} of swatches)block(1,title(name+' '+label),Buffer.from('RGB '),...rgb(color).map(fraction),word(2))
    block(0xc002)
}
writeFileSync(path('ase'),Buffer.concat([Buffer.from('ASEF'),word(1),word(0),long(blocks.length),...blocks]))
// Reopen the records and walk the recorded sizes rather than the writer's offsets.
const b=readFileSync(path('ase'))
assert.equal(b.toString('ascii',0,4),'ASEF')
assert.equal(b.readUInt32BE(4),65536)
let offset=12,group=-1,active=false
const found=[]
for(let j=0;j<b.readUInt32BE(8);j++){
    const tag=b.readUInt16BE(offset),length=b.readUInt32BE(offset+2)
    let k=offset+6
    offset=k+length
    if(tag===0xc002){assert(active);active=false;assert.equal(length,0);continue}
    const n=b.readUInt16BE(k)
    k+=2
    let s=''
    for(let i=0;i<n-1;i++){s+=String.fromCharCode(b.readUInt16BE(k));k+=2}
    assert.equal(b.readUInt16BE(k),0)
    k+=2
    if(tag===0xc001){
        assert(!active)
        assert.equal(s,groups[++group].name)
        active=true
    } else {
        assert(active&&s.startsWith(groups[group].name+' '))
        assert.equal(tag,1)
        assert.equal(b.toString('ascii',k,k+4),'RGB ')
        const c=[4,8,12].map(i=>255*b.readFloatBE(k+i))
        found.push([s,'#'+hex(c).toUpperCase()])
        assert.equal(b.readUInt16BE(k+16),2)
        k+=18
    }
    assert.equal(k,offset)
}
assert.equal(group,groups.length-1)
assert(!active)
assert.equal(offset,b.length)
assert.deepEqual(found,swatches)
assert.deepEqual(JSON.parse(readFileSync(path('json'))).groups,groups)
const css=readFileSync(path('css'),'utf8')
assert.deepEqual([...css.matchAll(/(--[a-z0-9-]+): (#[0-9A-F]{6});/g)].map(m=>m.slice(1)),swatches.map(([n,c])=>[key(n),c]))
assert.deepEqual(readFileSync(path('gpl'),'utf8').trimEnd().split('\n').slice(4).map(s=>{
    const [codes,name]=s.split('\t')
    return [name,'#'+hex(codes.trim().split(/ +/).map(Number)).toUpperCase()]
}),swatches)
const ramp=n=>groups.find(g=>g.name===n).swatches.map(x=>x.color)
const delta=(a,b,n)=>mean(ramp(a).slice(0,n).map((c,i)=>gap(rgb(c),ramp(b)[i])))
const values={oxide:delta('Oxide fold','First fold',10),umber:delta('Umber fold','First fold',10),sky:delta('Oxide','Umber',4)}
assert(values.umber<values.oxide&&values.sky<1)
const html=readFileSync(new URL('palettes.html',import.meta.url),'utf8').replace('/*PAINT*/null',()=>JSON.stringify(groups))
new Function(html.split('<script>')[1].split('</script>')[0])
writeFileSync(resolve(directory,'paint.html'),html)
writeFileSync(resolve(directory,'Read me.txt'),[
 'SALT MAW     /     PAINT & LIGHT',
 '',
 'Open grades/paint.html to compare a print with its palette. Select a swatch to copy its sRGB hex value.',
 'Salt-Maw.ase and Salt-Maw.gpl contain the same 135 colours as the CSS variables and JSON groups.',
 'All fourteen studies have the same light, 0 EV and 3.924 s pose. Only the print stock changes.',
 'The reference contributes aggregate colour readings. The photographs here are original Loft renders.',
 '',
 'Use the 33 x 33 x 33 cubes on full-range, display-encoded RGB. Choose one per shot.',
 'Start with a clean Camera image. Apply the stock before grain, bloom or print texture.',
 'The files do not perform a log or HDR conversion. Camera.cube is an identity check.',
 'Umber carries the warm crease. Oxide is the same base stock without that colour correction.',
 'The examples are finished proofs. Applying the cube a second time will distort their colour.',
 ''
].join('\n'))
const files=['grades/Read me.txt','grades/paint.html',...['css','ase','gpl','json'].map(e=>'grades/Salt-Maw.'+e),
             ...stocks.map(([n])=>'grades/'+n+'.cube'),...shots.map(j=>'presshead/'+j.args.out)]
const archive='paint-'+process.pid+'.zip'
execFileSync('zip',['-q','-6','-X',archive,...files],{cwd:root})
execFileSync('unzip',['-tq',archive],{cwd:root})
assert.deepEqual(execFileSync('unzip',['-Z1',archive],{cwd:root,encoding:'utf8'}).trimEnd().split('\n'),files)
renameSync(resolve(root,archive),resolve(root,'paint.zip'))
console.log({swatches:swatches.length,groups:groups.length,files:files.length,...values})
