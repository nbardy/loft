// A swapped half-word can light a close-up plausibly yet erase the metal's
// roughness in orbit. Compare the packed rows directly with the raster donor.
const assert=require('node:assert/strict')
// A shared code once replaced the formed steel normals with the enamel
// painted on the eyes. Check the actual draws, independent of their pose.
{
  const dir='../../scenes/orbital_burn/'
  const {fittings}=require(dir+'orbit.cjs')
  const toys=new Set()
  require(dir+'miniatures.js')({grid:(nx,ny,position,paint)=>toys.add(paint[3])})
  assert.deepEqual(toys,new Set([158,159,166]),'Refresh the miniatureFinish palette')
  const parts=fittings.filter(name=>name!=='miniatures').map(name=>require(dir+name+'.js'))
  const body=require(dir+'mesh.js')(undefined,...parts)
  const gear=require(dir+'gear.js')(0)
  for(const {vertex} of [body,gear]){
    for(let i=9;i<vertex.length;i+=11){
      if(toys.has(vertex[i]))assert.fail('Airframe uses miniature finish '+vertex[i])
    }
  }
}
const stock=require('../../scenes/orbital_burn/alloy.js')()
const rows=stock.pack()
assert.equal(rows.byteLength,174762*20)
const half=new Float16Array(rows.buffer)
for(const offset of [0,87381]) {
  let energy=0
  for(let i=0;i<87381;i++) {
    const at=i+offset, j=10*at
    const u=half[j+2],v=half[j+3]
    const variance=half[j+6]+half[j+8]-u*u-v*v
    const r4=half[j+5]+.5*Math.max(0,variance)
    assert(Math.abs(u-stock.su[at])+Math.abs(v-stock.sv[at])<.0002)
    assert(Math.abs(r4-stock.rough[at]**4)<.0001)
    assert(Math.abs((rows[5*at]>>>24)/255-stock.chip[at])<.002)
    if(i<65536) energy+=half[j+5]+.5*(u*u+v*v)
  }
  const last=offset+87380
  assert(Math.abs(stock.su[last])+Math.abs(stock.sv[last])<1e-6)
  assert(Math.abs(energy/65536-stock.rough[last]**4)<1e-6)
  console.log(offset?'alloy':'enamel','terminal roughness',stock.rough[last])
}

// A centred bilinear footprint and its parent texel describe the same
// four samples. Check the fragment filter's raw-moment reconstruction
// against the independent, unquantized mip generator after byte packing.
const [child,parent]=require('../../stdlib/materials/rolled_alloy.js').mips()
for (const [layer,name] of ['enamel','alloy','pressed grain'].entries()) {
  const old=[],filtered=[]
  for(let y=0;y<128;y++)for(let x=0;x<128;x++) {
    let u=0,v=0,moment=0,rough=0
    for(const offset of [0,1,256,257]) {
      const i=4*(65536*layer+2*(256*y+x)+offset)
      const a=(child[i]-128)/480,b=(child[i+1]-128)/480,r=child[i+3]/255
      u+=a/4;v+=b/4;rough+=r/4
      moment+=(r**4+.5*(a*a+b*b))/4
    }
    const expected=parent[4*(16384*layer+128*y+x)+3]/255
    old.push(Math.abs(rough-expected))
    filtered.push(Math.abs((moment-.5*(u*u+v*v))**.25-expected))
  }
  const mean=a=>a.reduce((x,y)=>x+y,0)/a.length
  const p95=a=>a.sort((x,y)=>x-y)[Math.floor(.95*a.length)]
  console.log(name,'roughness error, mean and p95',mean(old),p95(old),'→',mean(filtered),p95(filtered))
  assert(mean(filtered)<.5/255 && p95(filtered)<1/255,name+' failed to conserve filtered slope energy')
}

// Repeatedly averaging the packed bytes biases the far roughness.
// Check the decoded terminal texel against the whole source tile.
const coatWear=require('../../stdlib/materials/weathered_coat.js')
for(const seed of [307,117,932]){
  const levels=coatWear(seed)
  assert.equal(levels.length,10)
  const words=seed===307 ? coatWear.pack() : coatWear.pack(seed)
  assert(words instanceof Uint32Array)
  assert.equal(words.length,349525)
  // Verify WGSL level addressing and unpack4x8unorm channel order against
  // every texel that the WebGL path uploads, including the terminal mip.
  levels.forEach((tile,i)=>{
    const side=512>>i, start=(1048576-4*side*side)/3
    assert.equal(tile.length,4*side*side)
    for(let j=0;j<tile.length;j++)
      assert.equal((words[start+(j>>2)]>>>(8*(j%4)))&255,tile[j])
  })
  const source=levels[0],last=levels.at(-1)
  assert.equal(last[0],128)
  assert.equal(last[1],128)
  for(const component of [2,3]){
    let sum=0
    for(let j=component;j<source.length;j+=4)sum+=source[j]
    assert(sum>0 && Math.abs(last[component]-sum/(512*512))<1)
  }
}
