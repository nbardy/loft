// A distant sun is visible only on an unobstructed ray. The larger
// area light used in surface shading is fixed throughout this test.
import {execFileSync} from 'node:child_process'
import {readFileSync,writeFileSync} from 'node:fs'
import {resolve} from 'node:path'
import assert from 'node:assert/strict'
const root=resolve(process.env.OUT||'out/sandworm_atlas')
const load=key=>JSON.parse(readFileSync(resolve(root,key+'.json')))
const action=process.argv[2]
const cases=[['firstcut2',3],['firstcut2',5],['firstcut1',6],['firstcut2',18],['firstcut2',21],['firstcut2',23]]
const w=816,h=459
function plan(name){
    const table=cases.flatMap(([set,index],i)=>{
      const test=load(set)[index]
      assert.equal(test.size,w+'x'+h)
      const values={...test.live,diffusion:0,grain:0,stock:13,edition:0}
      const label=test.label
      return [{...values,stratus_tau:0,cloud_view:23},{...values,aureole:0},{...values,aureole:1}].map((live,j)=>({
        id:name+i+j,label,live,t:test.t,ext:'.png',size:test.size
      }))
    })
    writeFileSync(resolve(root,name+'.json'),JSON.stringify(table,null,2))
}
function pixels(name,i,j){
    const data=execFileSync('magick',['-limit','thread','1',resolve(root,name,name+i+j+'.png'),'-depth','8','rgb:-'],{maxBuffer:w*h*4})
    assert.equal(data.length,3*w*h)
    return data
}
function check(){
  const proof=[]
  const [a,b]=['oldorb','occluded']
  const headers=[a,b].map(k=>load(k+'/manifest'))
  assert.deepEqual(...headers.map(rows=>rows.map(({args:{out,...args}})=>args)))
  for(const [i,[name,index]] of cases.entries()){
    const [mask,low,high]=[0,1,2].map(j=>pixels(a,i,j))
    const [now,dark,lit]=[0,1,2].map(j=>pixels(b,i,j))
    assert(mask.equals(now))
    const q={name,index,solid:0,clear:0,previous:0,repaired:0,peak:0,sun:0,skyChange:0}
    for(let k=0;k<mask.length;k+=3){
       const delta=(x,y)=>Math.max(Math.abs(x[k]-y[k]),Math.abs(x[k+1]-y[k+1]),Math.abs(x[k+2]-y[k+2]))
       const solid=mask[k]<150
       assert(Math.abs(mask[k]-255*(solid?.388:.97))<1.1)
       if(solid){
          q.solid++
          q.previous+=delta(low,high)>0
          q.repaired+=delta(dark,lit)>0
          q.peak=Math.max(q.peak,delta(low,high))
       } else {
          q.clear++
          q.sun+=delta(dark,lit)>0
          q.skyChange+=delta(low,dark)+delta(high,lit)>0
       }
    }
    console.log(name,index,q.previous,q.repaired,q.peak,q.sun,q.skyChange)
    proof.push(q)
  }
  writeFileSync(resolve(root,b,'disc.json'),JSON.stringify(proof,null,2))
  assert(proof.some(x=>x.peak>12&&x.previous>500))
  assert(proof.every(x=>x.clear>0&&x.solid>0&&x.sun>0&&x.repaired===0&&x.skyChange===0))
}
switch(action){
   case 'plan':plan('oldorb');plan('occluded');break
   case 'score':check();break
   default:throw Error('Expected plan or score')
}
