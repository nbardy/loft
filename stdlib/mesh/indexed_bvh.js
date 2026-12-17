// SPDX-License-Identifier: Apache-2.0
// Upload the used prefix to a vec4u table. Node and triangle addresses
// are in rows. Original vertex indices survive reordering and pose changes.
// group(face) partitions independently moving parts before spatial splits.
// Class 0 is rigid, 1..127 move. Bit 7 marks thin transmission for shadows.
function indexedBvh({positions, stride=3, indices, group=()=>0}) {
  const n=indices.length/3
  if(!Number.isSafeInteger(n)||n<1||!Number.isSafeInteger(stride)||stride<3||positions.length%stride)
    throw RangeError('Expected indexed triangles and complete positions')
  const vertices=positions.length/stride
  const min=Math.min,max=Math.max
  const labels=new Uint8Array(n), counts=new Uint32Array(256)
  for(let i=0;i<n;i++){
    for(let j=0;j<3;j++){
      const v=indices[i*3+j]
      if(!Number.isInteger(v)||v<0||v>=vertices)throw RangeError('Invalid vertex index at triangle '+i)
    }
    const label=group(i)
    if(label!==(label&255))throw RangeError('Invalid triangle group at '+i)
    counts[label]++; labels[i]=label
  }
  const boundaries=[0], classes=[]
  for(let i=0;i<256;i++)if(counts[i]){
    classes.push(i)
    const k=boundaries.at(-1)
    boundaries.push(k+counts[i])
    counts[i]=k
  }
  const order=new Uint32Array(n), box=new Float32Array(n*6)
  for(let i=0;i<n;i++){
    order[counts[labels[i]]++]=i
    const a=indices[i*3]*stride,b=indices[i*3+1]*stride,c=indices[i*3+2]*stride
    for(let k=0;k<3;k++){
      const x=positions[a+k],y=positions[b+k],z=positions[c+k]
      const lo=min(x,y,z),hi=max(x,y,z)
      if(!Number.isFinite(Math.fround(lo)+Math.fround(hi)))throw RangeError('Invalid triangle at '+i)
      box[i*6+k]=lo;box[i*6+3+k]=hi
    }
  }
  // Twelve-bin SAH. Bin on the sum of the endpoints (twice the
  // centroid) to avoid subtraction of nearly equal half extents.
  const B=12, bins=new Float64Array(B*7),cost=new Float64Array(B)
  const center=new Float64Array(6)
  const area=(x,y,z)=>x*y+y*z+x*z
  function partition(start,end){
    let best=Infinity,axis=-1,lower=0,scale=0,last=0
    for(let k=0;k<3;k++){
      const lo=center[k],span=center[k+3]-lo
      if(span<=0)continue
      const inv=B/span
      for(let j=0;j<B*7;j+=7){
        bins[j]=0;bins[j+1]=bins[j+2]=bins[j+3]=Infinity
        bins[j+4]=bins[j+5]=bins[j+6]=-Infinity
      }
      for(let i=start;i<end;i++){
        const p=6*order[i],j=7*min(B-1,Math.floor((box[p+k]+box[p+k+3]-lo)*inv))
        bins[j]++
        for(let a=0;a<3;a++){
          bins[j+a+1]=min(bins[j+a+1],box[p+a])
          bins[j+a+4]=max(bins[j+a+4],box[p+a+3])
        }
      }
      for(let side=0;side<2;side++){
        let x=Infinity,y=x,z=x,u=-x,v=u,w=u,num=0
        for(let t=0;t<B-1;t++){
          const b=side?B-1-t:t,j=7*b
          num+=bins[j]
          x=min(x,bins[j+1]);y=min(y,bins[j+2]);z=min(z,bins[j+3])
          u=max(u,bins[j+4]);v=max(v,bins[j+5]);w=max(w,bins[j+6])
          const c=area(u-x,v-y,w-z)*num
          if(!side){cost[b]=c;continue}
          if(c+cost[b-1]<best){
            best=c+cost[b-1];axis=k;lower=lo;scale=inv;last=b
          }
        }
      }
    }
    let mid=start
    if(axis>=0)for(let i=start;i<end;i++){
      const j=6*order[i]+axis
      if((box[j]+box[j+3]-lower)*scale<last){
        const tmp=order[mid];order[mid++]=order[i];order[i]=tmp
      }
    }
    return mid===start||mid===end?(start+end)>>>1:mid
  }
  const buffer=new ArrayBuffer((8*n+64)*16)
  const u=new Uint32Array(buffer), f=new Float32Array(buffer)
  let cursor=8
  const layers=Array.from({length:6},()=>[])
  function build(a,b,start,end,depth,parent) {
    const node=cursor;cursor+=2
    const id=4*node
    const movable=a!==b||!!(classes[a]&127)
    const block=movable && depth%5===0?[]:parent
    const size=end-start
    const lo=[Infinity,Infinity,Infinity],hi=[-Infinity,-Infinity,-Infinity]
    center.fill(Infinity,0,3);center.fill(-Infinity,3)
    for(let i=start;i<end;i++){
      const j=6*order[i]
      for(let k=0;k<3;k++){
        const x=box[j+k],y=box[j+k+3]
        lo[k]=min(lo[k],x);hi[k]=max(hi[k],y)
        center[k]=min(center[k],x+y);center[k+3]=max(center[k+3],x+y)
      }
    }
    for(let k=0;k<3;k++){
      const pad=1e-6*max(1,Math.abs(lo[k]),Math.abs(hi[k]))
      f[id+k]=lo[k]-pad;f[id+4+k]=hi[k]+pad
    }
    if(a!==b){
      const split=(a+b+1)>>>1
      u[id+3]=build(a,split-1,start,boundaries[split],depth+1,block)
      u[id+7]=build(split,b,boundaries[split],end,depth+1,block)
    }else if(size>4){
      // A balanced finish is mandatory before exhausting the ray stack.
      if(depth>=29)throw RangeError('Too many triangles in one motion group')
      const mid=size>4*(2**(28-depth))?(start+end)>>>1:partition(start,end)
      u[id+3]=build(a,a,start,mid,depth+1,block)
      u[id+7]=build(a,a,mid,end,depth+1,block)
    }else{
      u[id+3]=0x80000000|((classes[a]&128)<<23)|cursor
      u[id+7]=size
      for(let i=start;i<end;i++)for(let j=0;j<3;j++){
        const vertex=indices[3*order[i]+j]
        const base=stride*vertex,t=4*cursor++
        f[t]=positions[base];f[t+1]=positions[base+1];f[t+2]=positions[base+2];u[t+3]=vertex
      }
    }
    if(movable){
      block.push(node)
      if(depth%5===0)layers[depth/5].push(block)
    }
    return node
  }
  u[0]=build(0,classes.length-1,0,n,0,null)
  u[1]=n;u[2]=cursor
  // One thread per postorder block. Consecutive dispatches are the
  // barriers between the roots of a layer and their parents.
  for(const [i,blocks] of layers.entries()){
    const table=cursor*4
    u[4+i*4]=cursor;u[5+i*4]=blocks.length
    cursor+=Math.ceil(blocks.length/4)
    for(const [j,block] of blocks.entries()){
      if(cursor>=2**27)throw RangeError('Pose list exceeds the 27-bit row address')
      u[table+j]=(cursor<<5)|block.length
      u.set(block,cursor*4);cursor+=Math.ceil(block.length/4)
    }
  }
  if(cursor>u.length/4)throw RangeError('Insufficient space for pose lists')
  u[3]=cursor
  return u.subarray(0,4*cursor)
}
if(typeof module!=='undefined')module.exports=indexedBvh
