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
