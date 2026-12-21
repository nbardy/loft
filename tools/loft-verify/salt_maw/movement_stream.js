// Signed first spatial difference of the temporal motion. Lanes are
// integers modulo 2^16. A seam can never corrupt the following frame.
globalThis.MotionStream=(()=>{
 function encode(input,frames,body){
    const n=input.length,stride=n/frames,boundary=body*4
    const out=new Uint8Array(2*n)
    if(!Number.isInteger(stride))throw Error('Partial movement')
    for(let i=0;i<n;i++){
       const r=i%stride,step=r<boundary?4:1
       const paired=r<boundary?r>=4:r>boundary
       const left=paired?input[i-step]:0
       const above=i>=stride?input[i-stride]:0
       const diagonal=i>=stride&&paired?input[i-step-stride]:0
       const q=(input[i]-left-above+diagonal)<<16>>16
       const code=(q<<1)^(q>>31)
       out[i]=code&255
       out[n+i]=code>>8
    }
    return out
 }
 function decode(bytes,frames,body){
    const n=bytes.length/2,stride=n/frames,boundary=4*body
    if(!Number.isInteger(stride))throw Error('Short movement stream')
    const out=new Int16Array(n)
    for(let i=0;i<n;i++){
       const r=i%stride,step=r<boundary?4:1
       const paired=r<boundary?r>=4:r>boundary
       const left=paired?out[i-step]:0
       const above=i>=stride?out[i-stride]:0
       const diagonal=i>=stride&&paired?out[i-step-stride]:0
       const q=bytes[i]+256*bytes[i+n]
       out[i]=left+above-diagonal+((q>>>1)^-(q&1))
    }
    return out
 }
 return {encode,decode}
})()
