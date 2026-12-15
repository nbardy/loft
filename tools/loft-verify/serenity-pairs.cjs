// A lost first probe or stale scratch tile changes refinement even when
// the tone-mapped image looks the same. Compare counts before display.
const {chromium}=require('playwright')
const {resolve}=require('node:path')
const {pathToFileURL}=require('node:url')
const assert=require('node:assert/strict')
async function verify() {
  const browser=await chromium.launch({channel:'chrome',headless:true})
  try {
    const page=await browser.newPage()
    page.on('console',m=>{if(m.type()==='error') console.error(m.text().slice(0,500))})
    await page.goto(pathToFileURL(resolve(process.argv[2] || 'out/orbital_burn/index.html')).href)
    await page.waitForSelector('#play:enabled')
    const checks=await page.evaluate(async()=>{
      const code=await program(),runs=[]
      // The two ceilings select fragment vs pairs in the original film,
      // or different tile boundaries in the heavier beta. Match the
      // actual cap at render time. The odd edge crosses multiple scratch tiles.
      for(const ceiling of [4,16]) {
        const scene=await makeFilm(code,weather,259,111,ceiling,0,{inspect:true})
        const frames=[]
        try {
          for(const [index,samples,quality] of [[58,4,1],[110,4,2],[247,4,3],[315,4,2]]) {
            const image=await scene.render(index/24,{samples,quality})
            frames.push({index,counts:image.counts,pixels:image.data,energy:image.energy})
          }
        } finally {scene.close()}
        runs.push(frames)
      }
      return runs[0].map(({index,counts,pixels,energy},i)=>{
        const other=runs[1][i]
        const changed=counts.reduce((s,n,j)=>s+(n!==other.counts[j]),0)
        const max=pixels.reduce((m,n,j)=>Math.max(m,Math.abs(n-other.pixels[j])),0)
        return {index,changed,max,energyDiff:Math.abs(energy-other.energy)/energy}
      })
    })
    for(const row of checks) {
      console.log(row)
      assert.equal(row.changed,0)
      assert.ok(row.max<=1 && row.energyDiff<1e-5)
    }
  } finally {await browser.close()}
}
verify().catch(e=>{console.error(e);process.exitCode=1})
