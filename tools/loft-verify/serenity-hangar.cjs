// Verify that the two finishes, orbit controls and camera presets affect
// real frames without disturbing the film's selected finish or position.
const {chromium}=require('playwright')
const {resolve}=require('node:path')
const {pathToFileURL}=require('node:url')
const fs=require('node:fs'),assert=require('node:assert/strict')
async function main() {
 const browser=await chromium.launch({channel:'chrome',headless:true})
 try {
  const p=await browser.newPage({viewport:{width:1400,height:910}})
  p.setDefaultTimeout(60000)
  const errors=[]
  p.on('pageerror',e=>{console.error(e.message);errors.push(e.message)})
  p.on('console',m=>{if(m.type()==='error')console.error(m.text().slice(0,1200))})
  const path=pathToFileURL(resolve(process.argv[2]||'out/orbital_burn/index.html')).href
  const dst=process.argv[3]||'out/serenity-hangar'
  fs.mkdirSync(dst,{recursive:true})
  await p.goto(path+'#hangar')
  await p.waitForSelector('#dock[open]')
  await p.waitForFunction(()=>!document.querySelector('#dock-status').textContent.startsWith('Preparing'))
  const status=await p.locator('#dock-status').textContent()
  assert.match(status,/Drag to orbit/)
  const frames=new Set()
  async function shot(name) {
   const code=await p.evaluate(async()=>{
    await new Promise(f=>requestAnimationFrame(()=>requestAnimationFrame(f)))
    const c=document.getElementById('dock-view'), gl=c.getContext('webgl2')
    if(gl.getError()!==gl.NO_ERROR)throw Error('Invalid WebGL state')
    return c.toDataURL('image/webp',.95).split(',')[1]
   })
   const bytes=Buffer.from(code,'base64')
   assert.ok(bytes.length>16000,name+' looks empty')
   assert.ok(!frames.has(code),name+' unexpectedly repeated')
   frames.add(code)
   fs.writeFileSync(dst+'/'+name+'.webp',bytes)
   console.log(name,bytes.length)
  }
  for(const angle of ['aft','quarter','gear','shoulder','bridge','dorsal','drive']){
   await p.click('[data-angle="'+angle+'"]')
   for(const coat of [0,1]){
    await p.click('[data-coat="'+coat+'"]')
    await shot(angle+'-'+coat)
   }
  }
  await p.click('[data-angle="gear"]')
  const control=p.locator('#dock-gear')
  await control.click()
  await p.waitForSelector('#dock-gear[aria-busy="true"]')
  await p.waitForSelector('#dock-gear[aria-busy="false"]')
  assert.equal(await control.textContent(),'Deploy gear')
  await shot('retracted')
  await p.click('[data-angle="quarter"]');await shot('hover')
  await p.keyboard.press('g')
  await p.waitForSelector('#dock-gear[aria-busy="false"]')
  assert.equal(await control.textContent(),'Retract gear')
  const repeat=await p.locator('#dock-view').evaluate(c=>c.toDataURL('image/webp',.95).split(',')[1])
  assert.ok(frames.has(repeat),'Landing changed parked lighting or geometry')
  assert.ok(Buffer.from(repeat,'base64').equals(fs.readFileSync(dst+'/quarter-1.webp')),'Did not land in the starting pose')
  const bounds=await p.locator('#dock-view').boundingBox()
  await p.mouse.move(bounds.x+300,bounds.y+150);await p.mouse.down()
  await p.mouse.move(bounds.x+425,bounds.y+202,{steps:3});await p.mouse.up()
  await shot('orbit')
  await p.keyboard.press('Minus');await shot('zoom')
  await p.keyboard.press('Escape')
  await p.waitForSelector('#dock',{state:'hidden'})
  assert.equal(await p.locator('#scrub').inputValue(),'21')
  assert.equal(await p.locator('#retro').getAttribute('aria-pressed'),'true')
  await p.click('#inspect');await p.click('#dock-close')
  assert.deepEqual(errors,[])
  console.log('Hangar passed. Saved',frames.size,'different views.')
 } finally {await browser.close()}
}
main().catch(e=>{console.error(e);process.exitCode=1})
