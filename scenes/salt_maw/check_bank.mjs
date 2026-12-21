// Each forecast starts on the same first shower. The missing mass in
// the bank is the second shower in flight plus its open-boundary export.
import {tables} from './tables.mjs'
import {bed,smooth} from './bank.mjs'
import assert from 'node:assert/strict'
const {read,same,report}=tables('bankproof')
const {abs,min,max,floor}=Math
const count=49152,N=count*4,quantum=1360/100663296
const tags=['First','Second','Fourth','Eighth']
const metrics=['Eighth','Flat','Steep']
same('First','Eighth','FirstFall')
same('Lens','Eighth','BankError')
for(const f of ['BankError','LandingGrid','SandPatch'])same('Repeat','Eighth',f)
assert(read('Disabled','BankError').every(x=>x===0))
const all=read('Eighth','BankError')
const first=read('First','FirstFall',Uint32Array)
const early=read('First','Flights'),flights=read('Eighth','Flights')
assert.equal(first.reduce((s,v)=>s+v,0),100663296)
assert(early.subarray(0,98304*12).every((x,i)=>x===flights[i]))
for(const [k,label] of tags.entries()){
 const n=2**k
 const errors=read(label,'BankError')
 assert.deepEqual(errors.subarray(0,N*n),all.subarray(0,N*n))
 assert(errors.subarray(n*N).every(x=>x===0))
 const excavation=read(label,'Scour',Uint32Array)
 const arrivals=read(label,'LandingGrid',Uint32Array)
 let incoming=0,outgoing=0
 for(let j=0;j<arrivals.length;j++){
    assert(arrivals[j]>=first[j])
    incoming+=arrivals[j]-first[j]
    if(j<961536)outgoing+=excavation[j*2+1]
 }
 assert.equal(outgoing,50331648)
 assert.equal(incoming,outgoing)
}
function survey(label){
 const src=read(label,'BankError')
 assert.equal(src.length,8*N)
 assert(src.every(Number.isFinite))
 const passes=[]
 function score(k,j){
    const n=j===0?23040:count
    const a=Float32Array.from({length:n},(_,i)=>abs(src[k*N+4*i+j])).sort()
    return [a[floor(n/2)],a[floor(n*.95)],a[n-1]]
 }
 for(let k=0;k<8;k++){
    let jump=0,earliest=13,latest=0
    for(let i=0;i<23040;i++){
       const j=k*N+4*i+3,t=src[j]
       if(k)jump=max(jump,abs(t-src[j-N]))
       earliest=min(earliest,t);latest=max(latest,t)
    }
    passes.push({pass:k+1,contact:score(k,0),launch:score(k,1),landing:score(k,2),jump,earliest,latest})
 }
 return {label,passes}
}
const variants=metrics.map(survey)
const bank=read('Eighth','SandPatch'),prior=read('First','SandPatch'),forecast=read('Second','Scour')
const arrivals=read('Eighth','LandingGrid',Uint32Array),debits=read('Eighth','Scour',Uint32Array)
let difference=0,error=0,incoming=0,outgoing=0,lost=0
for(let tick=0;tick<=312;tick++){
 let sum=0
 for(let i=3072*tick;i<(tick+1)*3072;i++){
    assert.equal(prior[2*i],forecast[2*i])
    difference=max(difference,abs(prior[2*i]-bank[2*i]))
    incoming+=arrivals[i]
    outgoing+=debits[2*i+1]
    sum+=bank[2*i]*2.25
 }
 lost+=arrivals[961536+tick]
 const t=tick/24,offset=960*(smooth((t-.05)/1.35)-smooth((t-8.02)/4.51))
 const expected=offset-1360*smooth((t-1)/1.28)+(incoming-outgoing)*quantum
 error=max(error,abs(sum-expected))
}
const cut=read('Eighth','Pierce')
let residual=0
for(let i=0;i<23040;i++){
 const j=12*i,t=cut[j+3]*24,n=floor(t),u=t-n
 const h=k=>bed(bank,k,cut[j],cut[j+2])
 const difference=cut[j+1]-(1-u)*h(n)-u*h(n+1)
 residual=max(residual,abs(difference-all[7*N+4*i]))
}
report({error,difference,lost:lost*quantum,residual,variants})
assert(error<.003&&residual<.0001&&difference>.05)
for(const {label,passes} of variants){
 assert(passes[0].contact[1]>1)
 assert(passes.every(p=>p.earliest>5&&p.latest<10))
 assert(passes[7].contact[1]<(label==='Eighth'?.12:.30))
}
