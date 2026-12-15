// A swapped half-word can light a close-up plausibly yet erase the metal's
// roughness in orbit. Compare the packed rows directly with the raster donor.
const assert=require('node:assert/strict')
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
