// After packaging fitted-web.cjs, from the repo root:
// tools/gpu_lock.sh --gpu-share --cpu-cores 2 --mem 2.4 node tools/loft-verify/serenity-gallery.cjs --only Neck
// --convergence 128 measures unfiltered and filtered exposures against 128 raw paths.
// Use 256 or 512 as the reference for a longer study. Prints stay at 128.
// --check exercises the static HTML and decodes the saved files without a GPU.
// --published reads the offline release instead. --only Ring,Band refreshes a subset.
const assert = require('node:assert/strict')
const {createHash} = require('node:crypto')
const {readFileSync,writeFileSync,mkdirSync} = require('node:fs')
const {inflateRawSync}=require('node:zlib')
const {resolve} = require('node:path')
const {pathToFileURL} = require('node:url')
const {parseArgs} = require('node:util')
const {chromium} = require('playwright')
const {plates,studies,matched,prints} = require('../../design_docs/screen_studies/serenity-closeups/plates.js')
const rig = require('../../scenes/orbital_burn/fitted-lens.js')()
const {values} = parseArgs({options:{convergence:{type:'string'},check:{type:'boolean'},published:{type:'boolean'}, only:{type:'string'}}})
if(values.convergence!==undefined)assert(['128','256','512'].includes(values.convergence),'Use --convergence 128, 256 or 512')
const counts=values.convergence?[1,8,24,64,128,256,512].filter(n=>n<=Number(values.convergence)):[128]
const directory = resolve('design_docs/screen_studies/serenity-closeups')
const url = pathToFileURL(values.published ? resolve(directory,'../serenity-loft.html') : resolve('out/fitted-loft/index.html'))
const evidence=resolve('out/fitted-loft/pixel-diff')
const all = Object.values(plates).flatMap(group=>Object.keys(group))
assert.deepEqual([...all].sort(),Object.keys(rig.views).sort(),'Expected one plate per camera')
for(const view of [...studies,...prints]) assert(all.includes(view),'Unknown study camera '+view)
const selected = values.only?.split(',') ?? all
for(const view of selected) assert(all.includes(view),'Unknown view '+view)

const hash=bytes=>createHash('sha256').update(bytes).digest('hex')
// Take the earlier samples from the very same paths, so estimates
// measure convergence without confounding it with a new random seed.
function convergence(view){
  const read=label=>inflateRawSync(readFileSync(resolve(evidence,view+label+'.deflate')))
  const reference=read('-'+counts.at(-1)+'-raw')
  const errors={}
  for(const n of counts)for(const mode of ['raw','filtered']){
    const key=n+'-'+mode
    const image=read(key==='128-filtered'?'':'-'+key)
    let sum=0,squares=0
    for(let i=0;i<image.length;i+=4)for(let j=0;j<3;j++){
      const delta=image[i+j]-reference[i+j]
      sum+=Math.abs(delta)
      squares+=delta*delta
    }
    const channels=image.length/4*3
    errors[key]={mean:sum/channels,rms:Math.sqrt(squares/channels),reference:counts.at(-1)}
  }
  writeFileSync(resolve(evidence,view+'-errors.json'),JSON.stringify(errors,null,2)+'\n')
  console.log(view,'RGB8 error against',counts.at(-1),'unfiltered paths after display mapping')
  console.table(errors)
}

async function main(){
  const viewerHash=hash(readFileSync(url))
  mkdirSync(evidence,{recursive:true})
  const browser = await chromium.launch({channel:'chrome',headless:true,args:['--enable-gpu']})
  try{
    const page = await browser.newPage()
    const errors = []
    page.on('pageerror',e=>errors.push(e.message))
    page.on('console',m=>{if(m.type()==='error') errors.push(m.text())})
    url.search = new URLSearchParams({view:selected[0],time:10.25,cinema:1,manual:1})
    await page.goto(url.href,{timeout:120000})
    const info = await page.evaluate(async ()=>{
      const {plan} = await window.loftReady
      if(plan.tables.Tree===undefined)throw Error('Select the Cinema graph')
      const {vendor,architecture,isFallbackAdapter} = (await navigator.gpu.requestAdapter()).info
      return {vendor,architecture,isFallbackAdapter,size:plan.size,sha256:plan.sha256,
        views:[...document.querySelector('#view').options].map(option=>option.value)}
    })
    assert.deepEqual(info.size,[2400,1040])
    assert.deepEqual(info.views.sort(),Object.keys(rig.views).sort(),'Repackage the live page with the latest cameras')
    assert(!info.isFallbackAdapter)
    assert.doesNotMatch(info.architecture, /swiftshader|llvmpipe/i)
    console.log(browser.version(),info)
    const frames=new Map()
    let total=0
    const passes=selected.flatMap(view=>{
      const shots=[]
      for(const samples of counts){
        if(values.convergence)shots.push({view,stem:view+'-'+samples+'-raw',measure:true,raw:true,samples})
        if(samples===128){
          shots.push({view,stem:view,samples})
          // Develop twice before extending this very same sample history.
          if(studies.includes(view))shots.push({view,stem:'no-return-'+view,local:3,samples})
        }else shots.push({view,stem:view+'-'+samples+'-filtered',measure:true,samples})
      }
      if(studies.includes(view))shots.push(
        {view,stem:'normals-'+view,channel:2,samples:8},
        {view,stem:'roughness-'+view,channel:3,samples:8})
      return shots
    })
    for(const {stem,...options} of passes){
      const {data,source} = await page.evaluate(async ({measure,...options})=>{
        const studio = await window.loftReady
        // Read the native surface in the submission callback. Waiting for
        // idle first can retire the swap-chain image before serialization.
        const copy=document.createElement('canvas')
        copy.width=2400
        copy.height=1040
        const ctx=copy.getContext('2d',{willReadFrequently:true})
        const data=await studio.render({time:10.25,finish:0,channel:0,local:0,...options},canvas=>{
          if(canvas.width!==2400 || canvas.height!==1040) throw Error('Unexpected canvas dimensions')
          ctx.drawImage(canvas,0,0)
          if(!measure)return canvas.toDataURL('image/webp',.95)
        })
        if(studio.sampleCount!==options.samples)throw Error('Exposure did not settle')
        const raw=ctx.getImageData(0,0,2400,1040).data
        const packed=new Blob([raw]).stream().pipeThrough(new CompressionStream('deflate-raw'))
        const source=(await new Response(packed).bytes()).toBase64()
        return {data,source}
      },options)
      assert.deepEqual(errors,[])
      if(options.measure){
        writeFileSync(resolve(evidence,stem+'.deflate'),Buffer.from(source,'base64'))
        continue
      }
      assert.match(data,/^data:image\/webp;base64,/)
      const bytes = Buffer.from(data.split(',')[1],'base64')
      // A missed submission can save the previous camera under a new name.
      const input=Buffer.from(source,'base64')
      const rgba=inflateRawSync(input)
      assert.equal(rgba.length,2400*1040*4)
      const key=hash(rgba)
      // Rake moves only the light. Its material guides must match Neck.
      const subject=stem.replace(/^(normals|roughness)-Rake$/,'$1-Neck')
      if(frames.has(key))assert.equal(frames.get(key),subject,stem+' duplicated '+frames.get(key))
      frames.set(key,subject)
      writeFileSync(resolve(directory,stem.toLowerCase()+'.webp'),bytes)
      total+=bytes.length
      writeFileSync(resolve(evidence,stem+'.deflate'),input)
      // Gallery files survive a viewer rebuild. Tie each print to its
      // complete input page as well as the exact pre-compression pixels.
      const receipt={viewerHash,bundleHash:info.sha256,...options,rgba:key,webp:hash(bytes)}
      writeFileSync(resolve(evidence,stem+'.json'),JSON.stringify(receipt)+'\n')
      console.log(stem,options.samples,key,bytes.length)
    }
    if(values.convergence)for(const name of selected)convergence(name)
    console.log(selected.length,'views,',passes.filter(p=>!p.measure).length,'plates for',total,'bytes')
  } finally {
    await browser.close()
  }
}

// The player and the gallery have different boot paths. A broken inline
// script in the gallery can leave a blank page even with 72 valid pictures.
async function checkGallery(){
  const browser=await chromium.launch({channel:'chrome',headless:true,args:['--disable-gpu']})
  try{
    const page=await browser.newPage({offline:true})
    const errors=[]
    page.on('pageerror',e=>errors.push(e.message))
    const index=pathToFileURL(resolve(directory,'index.html'))
    index.hash='compare-Neck'
    await page.goto(index.href)
    assert.deepEqual(errors,[])
    const links=await page.locator('main figcaption a').evaluateAll(rows=>rows.map(a=>{
      const p=new URL(a.href).searchParams
      if(p.get('samples')!=='128'||p.get('time')!=='10.25')throw Error('Unmatched live view '+a.href)
      return p.get('view')
    }))
    assert.deepEqual(links,all)
    const count=await page.evaluate(async selected=>{
      const id=k=>document.getElementById(k)
      const pair=id('comparison')
      if(!pair.open||location.hash!=='#compare-Neck')throw Error('Neck comparison failed to open')
      const decoded=new Set()
      async function check(element,file,w=2400,h=1040){
        await element.decode()
        if(!element.src.endsWith('/'+file)||element.naturalWidth!==w||element.naturalHeight!==h)
          throw Error('Missing or mismatched plate '+file)
        decoded.add(file)
      }
      for(const [mode,left,right] of [['compare','before-',''],['light','no-return-',''],['surface','normals-','roughness-']]){
        const select=id('study')
        select.value=mode
        select.dispatchEvent(new Event('change'))
        const buttons=[...id('pairs').querySelectorAll('button')]
        const names=mode==='compare'?matched:studies
        if(buttons.map(b=>b.textContent).join()!==names.join())throw Error('Bad menu '+mode)
        for(const button of buttons){
          const name=button.textContent
          if(!selected.includes(name))continue
          button.click()
          if(location.hash!=='#'+mode+'-'+name)throw Error('Bad deep link '+location.hash)
          const file=name.toLowerCase()+'.webp'
          await check(id('before'),left+file)
          await check(id('after'),right+file)
        }
      }
      for(const x of ['0','100','50']){
        pair.querySelector('[data-cut="'+x+'"]').click()
        if(id('split').value!==x)throw Error('Comparison wipe failed')
      }
      id('dismiss').click()
      for(const name of selected){
        const link=document.querySelector('figure a[href="#'+name+'"]')
        const changed=new Promise(resolve=>addEventListener('hashchange',resolve,{once:true}))
        link.click()
        await changed
        if(!id('lightbox').open||id('title').textContent!==name)throw Error('Wrong camera for '+name)
        const base=name.toLowerCase()+'.webp'
        const print=prints.includes(name)
        if(print){
          const thumb=link.querySelector('img')
          thumb.loading='eager'
          await check(thumb,base)
        }
        const file=print?'print-'+base:base
        await check(id('photo'),file,print?3840:2400,print?1664:1040)
        if(id('save').href!==id('photo').src)throw Error('Wrong download for '+name)
        id('zoom').click()
        if(!id('frame').classList.contains('large')||
           id('photo').clientWidth!==id('photo').naturalWidth||
           id('photo').clientHeight!==id('photo').naturalHeight)
          throw Error('No actual-size image for '+name)
        id('close').click()
      }
      return decoded.size
    },selected)
    assert.deepEqual(errors,[])
    const expected=selected.length+3*selected.filter(name=>studies.includes(name)).length+
      selected.filter(name=>matched.includes(name)).length+selected.filter(name=>prints.includes(name)).length
    assert.equal(count,expected)
    if(selected.includes('Neck')){
      await page.locator('figure a[href="#Neck"]').click()
      await page.locator('#compareShot').click()
      await page.locator('#comparison[open]').waitFor()
      await page.keyboard.press('z')
      const pair=page.locator('#pair')
      const box=await pair.boundingBox()
      const positions=async()=>{
        const [before,after]=await Promise.all(['before','after'].map(k=>page.locator('#'+k).boundingBox()))
        assert.deepEqual(before,after,'The wipe must stay registered when panning')
        assert.deepEqual([after.width,after.height],[2400,1040])
        return after
      }
      const start=await positions()
      const drag=async (from,to)=>{
        await page.mouse.move(box.x+from,box.y+box.height/2)
        await page.mouse.down()
        await page.mouse.move(box.x+to,box.y+box.height/2,{steps:3})
        await page.mouse.up()
      }
      await drag(150,210)
      const offset=await positions()
      assert.equal(offset.x,start.x+60)
      assert.equal(await page.inputValue('#split'),'50')
      await drag(box.width/2,box.width*.75)
      assert.equal(await page.inputValue('#split'),'75')
      await page.selectOption('#study','light')
      assert.deepEqual(await positions(),offset,'Switching lighting must preserve the camera crop')
      await page.keyboard.press('z')
      assert.equal(await page.textContent('#pairZoom'),'1:1')
      assert.deepEqual(errors,[])
    }
    console.log(links.length,'cameras,',count,'decoded plates, gallery controls passed')
  }finally{
    await browser.close()
  }
}
const run=values.check?checkGallery:main
run().catch(error=>{console.error(error);process.exitCode=1})
