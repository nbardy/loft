// Run on the packaged 2400 px viewer before assembling the film player.
// tools/gpu_lock.sh --gpu-share --cpu-cores 2 --mem 2.4 node tools/loft-verify/serenity-cinema-check.cjs
const {chromium}=require('playwright')
const {readFileSync,writeFileSync}=require('node:fs')
const {resolve}=require('node:path')
const {pathToFileURL}=require('node:url')
const assert=require('node:assert/strict')
const file=name=>resolve(process.argv[2]||'out/fitted-loft',name)

async function expose({options,reference}){
  const studio=await window.loftReady
  const copy=document.createElement('canvas')
  copy.width=2400
  copy.height=1040
  const ctx=copy.getContext('2d',{alpha:false,willReadFrequently:true})
  await studio.render(options,canvas=>ctx.drawImage(canvas,0,0))
  const data=ctx.getImageData(0,0,copy.width,copy.height).data
  const digest=new Uint8Array(await crypto.subtle.digest('SHA-256',data))
  const rgba=Array.from(digest,b=>b.toString(16).padStart(2,'0')).join('')
  if(reference==='store')window.reference=data
  let changed=0,delta=0,bright=0
  for(let i=0;i<data.length;i+=4){
    if(data[i]+data[i+1]+data[i+2]>45)bright++
    if(reference!=='compare')continue
    const r=Math.abs(data[i]-window.reference[i])
    const g=Math.abs(data[i+1]-window.reference[i+1])
    const b=Math.abs(data[i+2]-window.reference[i+2])
    if(Math.max(r,g,b)>=4)changed++
    delta+=r+g+b
  }
  const pixels=data.length/4
  const difference=reference==='compare'?{fraction4:changed/pixels,meanRGB8:delta/(3*pixels)}:undefined
  return {rgba,samples:studio.sampleCount,difference,visible:bright/pixels}
}

async function main(){
  const browser=await chromium.launch({channel:'chrome',headless:true,args:['--enable-gpu']})
  const report={chrome:browser.version(),captures:[],errors:[],passed:false}
  try{
    const page=await browser.newPage({offline:true})
    const url=pathToFileURL(file('index.html'))
    url.search='view=Neck&manual=1'
    page.on('pageerror',e=>report.errors.push(e.message))
    page.on('console',m=>{if(m.type()==='error')report.errors.push(m.text())})
    await page.goto(url.href,{timeout:120000})
    const {size,bundleHash,adapter,passes}=await page.evaluate(async()=>{
      const {plan}=await window.loftReady
      const {vendor,architecture,isFallbackAdapter}=(await navigator.gpu.requestAdapter()).info
      return {size:plan.size,bundleHash:plan.sha256,adapter:{vendor,architecture,isFallbackAdapter},
        passes:plan.passes.map(p=>p.name)}
    })
    Object.assign(report,{adapter,bundleHash,size})
    assert.deepEqual(size,[2400,1040])
    assert.equal(bundleHash,JSON.parse(readFileSync(file('cinema.json'))).sha256)
    assert(!adapter.isFallbackAdapter)
    for(const pass of ['refit_5','refit_0','trace_mesh','expose_mesh','atrous_16'])assert(passes.includes(pass),pass)
    async function shot(label,overrides={},reference){
      const options={view:'Neck',time:10.25,samples:1,...overrides}
      const row=await page.evaluate(expose,{options,reference})
      report.captures.push({label,options,...row})
      console.log(label,row.samples,row.rgba.slice(0,16),row.difference||'')
      assert(row.visible>0,label+' has no light')
      assert.equal(row.samples,options.samples,label+' retained another exposure')
      assert.deepEqual(report.errors,[])
      return row
    }
    const one=await shot('First path')
    const coarse=await shot('Moving',{motion:true})
    assert.notEqual(one.rgba,coarse.rgba)
    assert.equal(one.rgba,(await shot('Stopped')).rgba,'Preview was accumulated into the settled image')
    const settled=await shot('Neck',{samples:8},'store')
    for(const [name,patch] of [['No glossy',{local:1}],['No diffuse',{local:2}],
        ['Direct',{local:3}],['Raw',{raw:true}]]){
      const row=await shot(name,{samples:8,...patch},'compare')
      assert(row.difference.fraction4>0,name+' has no effect on Beauty')
    }
    assert.equal(settled.rgba,(await shot('Clean',{samples:8})).rgba,'Filter or light masks destroyed history')
    assert.equal(settled.rgba,(await shot('Regenerated',{reset:true,samples:8})).rgba,'Split and continuous samples differ')
    const relit=await shot('Rake',{view:'Rake',samples:8},'compare')
    assert(relit.difference.fraction4>0,'Sun control did not move the light')
    for(const [channel,name] of [[1,'Pigment'],[2,'Normals'],[3,'Roughness']]){
      const a=await shot(name,{channel,samples:4})
      const b=await shot(name+' with sun turned',{channel,view:'Rake',samples:4})
      assert.equal(a.rgba,b.rgba,name+' moved when only the light moved')
    }
    const gear=await shot('Gear down',{view:'Gear',samples:2})
    const folded=await shot('Gear up',{view:'Gear',fold:1,samples:2})
    assert.notEqual(gear.rgba,folded.rgba,'Posed gear never moved')
    assert.equal(gear.rgba,(await shot('Gear restored',{view:'Gear',samples:2})).rgba,'Stale gear bounds')
    for(const view of ['Hinge','Vane','Wash','Rex','Flight'])
      await shot(view==='Flight'?'10.25 s':view,{view,samples:24})
    report.passed=true
  }catch(error){
    report.failure=error.message
    throw error
  }finally{
    writeFileSync(file('cinema-check.json'),JSON.stringify(report,null,2)+'\n')
    await browser.close()
  }
}
main().catch(error=>{console.error(error);process.exitCode=1})
