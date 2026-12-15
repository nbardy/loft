// Run after build.cjs --beta. Check pre-display energy and compare uncompressed
// display pixels before archiving any WebP. A zero light control must be inert.
const {chromium}=require('playwright')
const {mkdirSync,writeFileSync}=require('node:fs')
const {resolve,join}=require('node:path')
const {pathToFileURL}=require('node:url')
const assert=require('node:assert/strict')
const root=resolve('out/orbital_burn/beta'), out=join(root,'study')

async function expose({width,height,samples,time,ceiling,variants,checkWear}){
  const scene=await makeFilm(await program(),weather,width,height,ceiling,0,{inspect:true})
  const board=document.createElement('canvas')
  board.width=width; board.height=height
  const ctx=board.getContext('2d'),frames=[]
  let last,wear
  try {
    for(const [label,options] of variants){
      const image=await scene.render(time,{...options,samples,quality:3})
      if(image.energy<=0 || image.counts.some(n=>n!==samples))throw Error('Bad exposure in '+label)
      let changed=0,peak=0
      if(last) for(let k=0;k<image.data.length;k+=4){
        const delta=Math.max(...[0,1,2].map(i=>Math.abs(image.data[k+i]-last[k+i])))
        peak=Math.max(peak,delta)
        changed+=delta>0
      }
      ctx.putImageData(image,0,0)
      const url=board.toDataURL('image/webp',.95)
      if(!url.startsWith('data:image/webp;'))throw Error('No WebP encoder')
      frames.push({label,changed,peak,energy:image.energy,url:url.split(',')[1]})
      last=image.data
    }
    if(checkWear){
      const gpu=await scene.readWear(),js=new Uint8Array(packWear().buffer)
      if(gpu.length!==js.length)throw Error('Missing wear levels')
      let peak=0,changed=0,absolute=0
      for(let j=0;j<gpu.length;j++){
        const diff=Math.abs(gpu[j]-js[j])
        peak=Math.max(peak,diff);absolute+=diff;changed+=diff>0
      }
      wear={peak,changed,absolute,bytes:gpu.length,tail:Array.from(gpu.slice(-4)),expected:Array.from(js.slice(-4))}
    }
    return {adapter:scene.adapter,frames,wear}
  }finally{scene.close()}
}
async function main(){
  mkdirSync(out,{recursive:true})
  const browser=await chromium.launch({channel:'chrome',headless:true,args:['--enable-gpu']})
  try{
    const page=await browser.newPage({viewport:{width:1440,height:900}})
    page.setDefaultTimeout(90000)
    const errors=[]
    page.on('pageerror',e=>errors.push(e.message))
    page.on('console',m=>{if(m.type()==='error')console.error(m.text().slice(0,500))})
    await page.goto(pathToFileURL(join(root,'index.html')).href+'#orbit')
    await page.waitForSelector('#play:enabled')
    assert.equal(await page.locator('#scrub').inputValue(),'246')
    assert.equal(await page.locator('#light-study').isVisible(),true)
    const log=[]
    const base=['original',{wear:0,strips:0}],full=['full',{}]
    async function study(name,time,width,height,samples,ceiling,variants,checkWear=false){
      const result=await page.evaluate(expose,{width,height,samples,time,ceiling,variants,checkWear})
      for(const frame of result.frames){
        writeFileSync(join(out,name+'-'+frame.label+'.webp'),Buffer.from(frame.url,'base64'))
        delete frame.url
      }
      const row={name,time,width,height,samples,ceiling,...result}
      console.log(JSON.stringify(row))
      log.push(row)
      writeFileSync(join(out,'reports.json'),JSON.stringify(log,null,2))
      return row
    }
    const a=await study('rig',10.25,432,188,1,1,[base,['wear',{strips:0}],
      ['open',{shadows:0,bounce:0}],['direct',{bounce:0}],full],true)
    assert.deepEqual(a.wear.tail,a.wear.expected)
    assert.ok(a.wear.peak<=1 && a.wear.changed<a.wear.bytes*.01)
    for(const pair of a.frames.slice(1))assert.ok(pair.changed>0,pair.label)
    assert.ok(a.frames[3].energy<a.frames[2].energy,'Occlusion failed to remove light')
    assert.ok(a.frames[4].energy>a.frames[3].energy,'Reflected strips contributed no energy')
    const b=await study('pair',10.25,432,188,1,8,[full])
    assert.ok(Math.abs(b.frames[0].energy/a.frames.at(-1).energy-1)<1e-5,'Fragment and compute disagree')
    await study('iris',7.75,720,312,4,8,[base,full])
    await study('orbit',10.25,960,416,4,8,[base,full])
    await page.click('#inspect')
    await page.waitForFunction(()=>!document.getElementById('dock-status').textContent.startsWith('Preparing'))
    assert.match(await page.locator('#dock-status').textContent(),/Drag to orbit/)
    for(const angle of ['quarter','registry','console','shoulder']){
      await page.click('[data-angle="'+angle+'"]')
      const image=await page.locator('#dock-view').evaluate(async c=>{
        await new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(r)))
        const gl=c.getContext('webgl2')
        if(gl.getError()!==gl.NO_ERROR||gl.isContextLost())throw Error('Bad hangar state')
        return c.toDataURL('image/webp',.95).split(',')[1]
      })
      writeFileSync(join(out,'dock-'+angle+'.webp'),Buffer.from(image,'base64'))
    }
    await page.click('#dock-close')
    assert.equal(await page.locator('#scrub').inputValue(),'246')
    // Exercise the actual player with adaptive sampling after returning
    // from the live mesh. A successful preview alone proves nothing here.
    await page.click('#bake')
    await page.waitForFunction(()=>document.querySelector('#bake').textContent==='Render with Loft',null,{timeout:90000})
    assert.match(await page.locator('#status').textContent(),/Beta · full lighting.*960 × 416/)
    assert.ok(await page.locator('#save').isVisible())
    assert.deepEqual(errors,[])
    console.log('Verified the bake, four lighting changes, fragment and compute, and four hangar angles.')
  } finally {await browser.close()}
}
main().catch(e=>{console.error(e);process.exitCode=1})
