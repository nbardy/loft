// After packaging fitted-web.cjs, from the repo root:
// tools/gpu_lock.sh --gpu-burst --gpu-util 35 --cpu-cores 2 --max-minutes 5 'Capture Serenity closeups' node tools/loft-verify/serenity-gallery.cjs
// --published reads the offline release instead. --only Ring,Band refreshes a subset.
const assert = require('node:assert/strict')
const {createHash} = require('node:crypto')
const {writeFileSync} = require('node:fs')
const {resolve} = require('node:path')
const {pathToFileURL} = require('node:url')
const {parseArgs} = require('node:util')
const {chromium} = require('playwright')
const {plates,studies} = require('../../design_docs/screen_studies/serenity-closeups/plates.js')
const rig = require('../../scenes/orbital_burn/fitted-lens.js')()
const {values} = parseArgs({options:{published:{type:'boolean'}, only:{type:'string'}}})
const directory = resolve('design_docs/screen_studies/serenity-closeups')
const url = pathToFileURL(values.published ? resolve(directory,'../serenity-loft.html') : resolve('out/fitted-loft/index.html'))
const all = Object.values(plates).flatMap(group=>Object.keys(group))
assert.deepEqual([...all].sort(),Object.keys(rig.views).sort(),'Expected one plate per camera')
for(const view of studies) assert(all.includes(view),'Unknown study camera '+view)
const selected = values.only?.split(',') ?? all
for(const view of selected) assert(all.includes(view),'Unknown view '+view)

async function main(){
  const browser = await chromium.launch({channel:'chrome',headless:true,args:['--enable-gpu']})
  try{
    const page = await browser.newPage()
    const errors = []
    page.on('pageerror',e=>errors.push(e.message))
    page.on('console',m=>{if(m.type()==='error') errors.push(m.text())})
    url.search = new URLSearchParams({view:selected[0],time:10.25})
    await page.goto(url.href,{timeout:120000})
    const info = await page.evaluate(async ()=>{
      const {plan} = await window.loftReady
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
      const shots=[{view,stem:view}]
      if(studies.includes(view))shots.push(
        {view,stem:'normals-'+view,channel:2},
        {view,stem:'roughness-'+view,channel:3},
        {view,stem:'no-return-'+view,local:3})
      return shots
    })
    for(const {stem,...options} of passes){
      const data = await page.evaluate(async options=>{
        const studio = await window.loftReady
        // Read the native surface in the submission callback. Waiting for
        // idle first can retire the swap-chain image before serialization.
        return studio.render({time:10.25,finish:0,channel:0,local:0,...options},canvas=>{
          if(canvas.width!==2400 || canvas.height!==1040) throw Error('Unexpected canvas dimensions')
          return canvas.toDataURL('image/webp',.95)
        })
      },options)
      assert.deepEqual(errors,[])
      assert.match(data,/^data:image\/webp;base64,/)
      const bytes = Buffer.from(data.split(',')[1],'base64')
      // A missed submission can save the previous camera under a new name.
      const key=createHash('sha256').update(bytes).digest('hex')
      assert(!frames.has(key),stem+' duplicated '+frames.get(key))
      frames.set(key,stem)
      writeFileSync(resolve(directory,stem.toLowerCase()+'.webp'),bytes)
      total+=bytes.length
      console.log(stem,bytes.length)
    }
    console.log(selected.length,'views,',passes.length,'plates for',total,'bytes')
  } finally {
    await browser.close()
  }
}
main().catch(error=>{console.error(error);process.exitCode=1})
