import {execFileSync} from 'node:child_process'
import {writeFileSync} from 'node:fs'
import assert from 'node:assert/strict'
const [image,report]=process.argv.slice(2)
const bytes=execFileSync('magick',['-limit','thread','1',image,'-depth','8','rgb:-'],{maxBuffer:1600000})
assert.equal(bytes.length,512*961*3)
// Positive binary16 values are ordered by their bits. Evaluate in
// binary64 and include the last step on either side of every bucket.
function linear(i){
   const exponent=i>>15,fraction=(i&32767)/32768
   return exponent===0?fraction*2**-14:(1+fraction)*2**(exponent-15)
}
const bins=Array.from({length:256},()=>({lo:1,hi:0}))
const encode=v=>255*(v<=.0031308?12.92*v:1.055*v**(1/2.4)-.055)
let last=0,peak=0
for(let i=0;i<=491520;i++){
   const c=bytes[3*i]
   assert.equal(c,bytes[3*i+1]);assert.equal(c,bytes[3*i+2])
   assert(c>=last&&c<=last+1)
   if(c!==last){
      bins[c].lo=linear(i-1)
      bins[last].hi=linear(i)
      last=c
   }
   peak=Math.max(peak,Math.abs(encode(linear(i))-c))
}
assert.equal(last,255)
bins[0].lo=0;bins[255].hi=1
assert(bins.every(p=>p.lo<p.hi)&&peak<1.1)
const widths=bins.slice(0,16).map(({lo,hi})=>(3294.6*(hi-lo)).toFixed(4))
console.log({peak,widths})
writeFileSync(report,JSON.stringify({peak,widths,bins},null,2))
