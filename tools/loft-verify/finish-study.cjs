// Build the HTML first. Check the rendered plate, including the contract
// that a broken dielectric still exposes a dielectric on the last two blanks.
const {chromium}=require('playwright')
const {pathToFileURL}=require('node:url')
const {resolve}=require('node:path')
const assert=require('node:assert/strict')

async function main(){
  const browser=await chromium.launch({channel:'chrome',headless:true,args:['--enable-gpu']})
  try{
    const page=await browser.newPage({viewport:{width:1320,height:915}})
    const errors=[]
    page.on('pageerror',e=>errors.push(e.message))
    await page.goto(pathToFileURL(resolve(process.argv[2]||'out/finish_study/index.html')).href)
    const plate=page.locator('#plate')
    await page.waitForFunction(()=>document.getElementById('plate').dataset.ready!==undefined)
    assert.equal(await page.locator('#status').textContent(),'')
    async function act(change){
      const prev=+(await plate.getAttribute('data-frame'))
      await change()
      await page.waitForFunction(n=>+document.getElementById('plate').dataset.frame>n,prev)
    }
    const slider=(id,value)=>act(()=>page.locator(id).evaluate((input,v)=>{
      input.value=v
      input.dispatchEvent(new Event('input'))
    },value))
    const detail=await plate.screenshot()
    await slider('#amount',0)
    assert.ok(!detail.equals(await plate.screenshot()),'Surface detail is disconnected')
    await slider('#amount',1)
    await slider('#light',.6)
    assert.ok(!detail.equals(await plate.screenshot()),'Light is disconnected')
    for(const id of ['1','2','3','5','4'])await act(()=>page.selectOption('#channel',id))
    const metal=await plate.screenshot()
    const maxima=await page.evaluate(async png=>{
      const img=new Image()
      img.src='data:image/png;base64,'+png
      await img.decode()
      const canvas=document.createElement('canvas')
      const w=canvas.width=img.width,h=canvas.height=img.height
      const ctx=canvas.getContext('2d')
      ctx.drawImage(img,0,0)
      // Work inside each blank, away from the bevel and page background.
      return [.144,.381,.619,.856].map(x=>{
        const {data}=ctx.getImageData((x-.08)*w,.15*h,.16*w,.7*h)
        let high=0
        for(let i=0;i<data.length;i+=4)high=Math.max(high,data[i])
        return high
      })
    },metal.toString('base64'))
    console.log('Metallic channel, peak display bytes',maxima)
    assert.ok(maxima[0]>20 && maxima[1]>240)
    assert.deepEqual(maxima.slice(2),[0,0])
    await act(()=>page.selectOption('#channel','0'))
    for(const id of [0,1,2,3])await act(()=>page.click('[data-sample="'+id+'"]'))
    await slider('#width_mm',38)
    await page.setViewportSize({width:390,height:800})
    assert.ok(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth))
    await act(()=>page.click('#reset'))
    assert.equal(await page.locator('#width_mm').inputValue(),'320')
    assert.deepEqual(errors,[])
    console.log('Verified four samples, six channels, three sliders and mobile reset.')
  }finally{await browser.close()}
}
main().catch(e=>{console.error(e);process.exitCode=1})
