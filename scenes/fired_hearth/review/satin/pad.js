"use strict"
// Reduced cross-section of the blanket. Units are millimetres. This is a
// static contact experiment, independent of the renderer and its frame rate.
function padSection(){
  const n=65, x=Array.from({length:n},(_,i)=>2040*(i/64-.5))
  const clip=(v,l,h)=>Math.max(l,Math.min(h,v))
  function smooth(a,b,x){
    const t=clip((x-a)/(b-a),0,1)
    return t*t*(3-2*t)
  }
  const free=x.map(p=>1-smooth(790,1000,Math.abs(p)))
  const weights=free.slice()
  // Local compression, bending and partial recovery of displaced area.
  // Form the normal matrix once. Each row only touches its 12 neighbours
  // on either side, regardless of the pin weights or current strap depth.
  const A=x.map(()=>new Float64Array(n))
  function penalty(kernel,k){
    for(let start=0;start<=n-kernel.length;start++)
      kernel.forEach((a,i)=>kernel.forEach((b,j)=>A[start+i][start+j]+=k*a*b))
  }
  penalty([1],1)
  penalty([1,-2,1],.65)
  penalty(Array(13).fill(1/13),4)
  function bounds(depth,roll){
    const load=[depth*(1+roll),depth*(1-roll)]
    const roof=x.map(p=>-load[Number(p>0)]+180*smooth(105,180,Math.abs(Math.abs(p)-415)))
    const carrier=roof.map(v=>Math.min(0,v))
    // A pinned point follows its already compressed carrier. Anchoring
    // it at unloaded thickness would conflict with the moving contact.
    const lo=carrier.map((v,i)=>Math.max(16-123,v-70*weights[i]))
    const hi=carrier.map((v,i)=>Math.min(roof[i],v+70*weights[i]))
    return {load,lo,hi,roof,carrier}
  }
  function solve(depth,roll,sweeps=40){
    const {load,lo,hi,roof,carrier}=bounds(depth,roll)
    const d=carrier.slice()
    let last=0
    for(let s=0;s<sweeps;s++){
      last=0
      for(let j=0;j<n;j++){
        const i=s%2?j:n-1-j, row=A[i]
        let grad=0
        for(let k=Math.max(0,i-12);k<=Math.min(n-1,i+12);k++) grad+=row[k]*d[k]
        const next=clip(d[i]-grad/row[i],lo[i],hi[i])
        last=Math.max(last,Math.abs(next-d[i]))
        d[i]=next
      }
    }
    return {load,d,lo,hi,roof,carrier,last}
  }
  // Bake independent left and right contact depths. Interpolating
  // compression and roll instead would add a product term to the roof.
  function bake(){
    const steps=16, step=97.5/steps, stride=(steps+1)*n
    const table=new Int16Array((steps+1)*stride)
    for(let a=0;a<=steps;a++) for(let b=0;b<=steps;b++){
      const {d}=solve((a+b)*step/2,a+b?(a-b)/(a+b):0)
      for(let i=0;i<n;i++) table[a*stride+b*n+i]=Math.round(d[i]*256)
    }
    function sample(depth,roll){
      const {load,hi,lo}=bounds(depth,roll)
      const [u,v]=load.map(x=>x/step)
      const a=clip(Math.floor(u),0,steps-1), b=clip(Math.floor(v),0,steps-1)
      const r=u-a, t=v-b
      return x.map((_,i)=>{
        const k=a*stride+b*n+i
        const left=(1-t)*table[k]+t*table[k+n]
        const right=(1-t)*table[k+stride]+t*table[k+stride+n]
        // Quantization can push a sample just beyond the contact plane.
        return clip(((1-r)*left+r*right)/256,lo[i],hi[i])
      })
    }
    return {bytes:table.byteLength,sample}
  }
  return {solve,bake,free,weights,clip,smooth,x,n}
}

if(typeof module==='object' && module.exports) module.exports=padSection
else {
  const section=padSection()
  const {solve,free,weights,clip,smooth,x,n}=section
  const svg=by('profileCut'), rail=by('weights')
  let cache
  const X=i=>32+i*13, base=i=>196+42*(x[i]/1020)**2
  const line=y=>x.map((_,i)=>[X(i),y(i).toFixed(3)].join(',')).join(' ')
  function drawPad(){
    const depth=Number(by('depth').value), roll=Number(by('roll').value)/100
    const {load,d:reference}=solve(depth,roll)
    const d=cache?cache.sample(depth,roll):reference
    by('bake').textContent=cache?'Use full solve':'Bake this map'
    const difference=Math.max(...d.map((v,i)=>Math.abs(reference[i]-v)))
    by('error').textContent=cache?'Cached · peak difference '+difference.toFixed(3)+' mm':'Full solve · 40 sweeps'
    const face=i=>base(i)-.94*(123+d[i])
    const top=line(face), bottom=line(base)
    const body=bottom.split(' ').reverse().join(' ')
    // Draw each strap on the solved surface, including the outer bevel.
    const bands=[19,45].map(c=>{
      const points=Array.from({length:7},(_,j)=>c+j-3)
      const under=points.map(i=>[X(i),face(i)]).join(' ')
      const crown=points.map(i=>[X(i),face(i)-25+Math.max(0,Math.abs(i-c)-2)*5]).join(' ')
      return '<polygon fill="url(#hide)" stroke="#df9962" points="'+under+' '+crown.split(' ').reverse().join(' ')+'"/>'+
        '<polyline points="'+crown+'" transform="translate(0 6)" stroke="#f1ca96" stroke-width="2" stroke-dasharray="5 4" fill="none"/>'
    }).join('')
    svg.innerHTML='<defs>'+
      '<linearGradient id="felt" x2="0" y2="1"><stop stop-color="#506380"/><stop offset="1" stop-color="#202d40"/></linearGradient>'+
      '<linearGradient id="hide" x2="0" y2="1"><stop stop-color="#bd7441"/><stop offset="1" stop-color="#663520"/></linearGradient></defs>'+
      '<polygon fill="#513b36" points="'+bottom+' 864,272 32,272"/>'+
      '<polygon fill="url(#felt)" stroke="#829bb6" points="'+top+' '+body+'"/>'+
      '<polyline points="'+top+'" stroke="#c7d7e5" stroke-width="2.5" fill="none"/>'+
      '<polyline points="'+line(i=>base(i)-.94*123)+'" stroke="#ddd2c3" stroke-dasharray="6 5" fill="none" opacity=".74"/>'+
      bands+'<g fill="#f4cd98" text-anchor="middle" font-family="system-ui" font-size="21">'+
      load.map((v,k)=>'<text x="'+X(k?45:19)+'" y="29">'+v.toFixed(0)+' mm ↓</text>').join('')+'</g>'
    by('mm').value=depth+' mm'
    by('balance').value=roll===0?'Equal':Math.abs(roll*100).toFixed(0)+'% '+(roll>0?'left':'right')
    by('thinnest').textContent=(123+Math.min(...d)).toFixed(1)+' mm'
    by('rise').textContent=Math.max(0,...d).toFixed(1)+' mm'
    for(let i=0;i<n;i++) rail.children[i].style.opacity=.12+.88*weights[i]
  }
  for(let i=0;i<n;i++) rail.append(document.createElement('span'))
  function paint(e){
    cache=null
    const r=rail.getBoundingClientRect()
    const j=clip(Math.round(64*(e.clientX-r.left)/r.width),0,64)
    for(let i=Math.max(0,j-4);i<=Math.min(64,j+4);i++){
      const t=1-smooth(1,5,Math.abs(i-j))
      weights[i]+=t*(Number(by('brush').value)-weights[i])
    }
    drawPad()
  }
  rail.onpointerdown=e=>{rail.setPointerCapture(e.pointerId);paint(e)}
  rail.onpointermove=e=>{if(rail.hasPointerCapture(e.pointerId))paint(e)}
  by('bake').onclick=()=>{cache=cache?null:section.bake();drawPad()}
  by('pin').onclick=()=>{cache=null;weights.fill(0);drawPad()}
  by('release').onclick=()=>{cache=null;weights.splice(0,n,...free);drawPad()}
  by('depth').oninput=by('roll').oninput=drawPad
  drawPad()
}
