// One stale parent box can hide a moving part for an entire exposure.
// Check the actual packed traversal and refit order, including mixed panes.
const assert=require('node:assert/strict')
const indexedBvh=require('../../stdlib/mesh/indexed_bvh.js')
const stride=5,n=12000
const positions=new Float32Array(stride*3*n)
const indices=Uint32Array.from({length:3*n},(_,i)=>3*Math.floor(i/3)+(i+2)%3)
const group=i=>[0,0,0,0,1,3,128,255][i%8]
for(let i=0;i<n;i++){
  // Force some equal centroids, plus unbalanced binned partitions.
  const x=i%7===0?0:Math.pow(1.001,i)
  const y=i%7===0?0:i%37
  positions.set([x,y,1],stride*i*3)
  positions.set([x+1,y,1],stride*(i*3+1))
  positions.set([x,y+1,1],stride*(i*3+2))
}
const tree=indexedBvh({positions,indices,stride,group})
const bounds=new Float32Array(tree.buffer)
assert.equal(tree[1],n)
assert.equal(tree[3]*4,tree.length)
const schedule=new Map()
for(let layer=5;layer>=0;layer--){
  const start=tree[4+layer*4]*4,count=tree[5+layer*4]
  for(let j=0;j<count;j++){
    const desc=tree[start+j]
    const size=desc&31
    assert(size>0)
    for(let k=0;k<size;k++){
      const node=tree[4*(desc>>>5)+k]
      assert(node>=8 && node<tree[2]&&!schedule.has(node))
      schedule.set(node,{layer,block:j,k})
    }
  }
}
const seen=new Set(),visited=new Set()
function visit(node,depth){
  assert(depth<30&&!visited.has(node))
  visited.add(node)
  const task=schedule.get(node)
  if(task)assert.equal(task.layer,Math.floor(depth/5))
  const left=tree[4*node+3],right=tree[4*node+7]
  if(left>>>31){
    assert(right>0&&right<=4)
    let label
    for(let j=0;j<3*right;j++){
      const t=4*((left&0x3fffffff)+j)
      const vertex=tree[t+3],face=Math.floor(vertex/3)
      assert.equal(vertex,indices[3*face+j%3])
      if(j%3===0){assert(!seen.has(face));seen.add(face)}
      label??=group(face)
      assert.equal(group(face),label)
      for(let k=0;k<3;k++){
        assert.equal(bounds[t+k],positions[vertex*stride+k])
        assert(bounds[4*node+k]<=bounds[t+k]&&bounds[t+k]<=bounds[4*node+4+k])
      }
    }
    assert.equal((left>>>30)&1,label>>>7)
    assert.equal(!!task,(label&127)!==0)
    return
  }
  for(const child of [left,right]){
    for(let k=0;k<3;k++){
      assert(bounds[4*node+k]<=bounds[4*child+k])
      assert(bounds[4*node+4+k]>=bounds[4*child+4+k])
    }
    const before=schedule.get(child)
    if(before){
      assert(task)
      // Different blocks of one dispatch may run in either order.
      assert(before.layer>task.layer ||
        (before.layer===task.layer && before.block===task.block && before.k<task.k))
    }
    visit(child,depth+1)
  }
}
visit(tree[0],0)
assert.equal(seen.size,n)
for(const id of schedule.keys())assert(visited.has(id))
const good={positions:[0,0,0,1,0,0,0,1,0],indices:[0,1,2]}
for(const bad of [{stride:4.5},{indices:[0,1/3,2]},{indices:[0,1,3]},{group:()=>256},
  {positions:[0,0,0,1,0,0,0,1,1e40]}])assert.throws(()=>indexedBvh({...good,...bad}),RangeError)
console.log({triangles:n,nodes:visited.size,refitted:schedule.size})
