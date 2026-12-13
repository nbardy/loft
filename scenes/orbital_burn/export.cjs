// One frame at a time with no wall-clock playback, so slow shading cannot
// skip a flash or move the stereo transient relative to the picture.
const {chromium}=require('playwright')
const {spawn}=require('node:child_process')
const {once}=require('node:events')
const {pathToFileURL}=require('node:url')
const {resolve}=require('node:path')
const {renameSync}=require('node:fs')
const dir=resolve('out/orbital_burn')
const rushes=process.argv.includes('--preview')
const chrome=Number(process.argv.includes('--chrome'))
const dest=dir+(rushes?'/preview':'/serenity')+(chrome?'-chrome':'')
async function exportMovie() {
  const browser=await chromium.launch({channel:'chrome',headless:true,args:rushes?['--disable-gpu']:[]})
  let encoder
  try {
    const page=await browser.newPage()
    page.on('pageerror',e=>console.error(e))
    await page.goto(pathToFileURL(dir+'/index.html').href)
    await page.waitForFunction(()=>!document.getElementById('play').disabled)
    if (chrome) await page.locator('#chrome').click()
    if (!rushes) await page.evaluate(async()=>{
      window.outputFilm=await makeFilm(await program(),weather,1440,624,8,chromeFinish)
    })
    encoder=spawn('ffmpeg',['-v','error','-y','-f','image2pipe','-framerate','24','-i','pipe:0','-i',dir+'/score.wav',
      '-c:v','libsvtav1','-preset','10','-crf','42','-svtav1-params','lp=2','-pix_fmt','yuv420p',
      '-c:a','aac','-b:a','192k','-movflags','+faststart',dest+'.part.mp4'],{stdio:['pipe','inherit','inherit']})
    const done=once(encoder,'close')
    let error
    encoder.stdin.on('error',e=>{error=e})
    for(let i=0;i<432;i++){
      const png=await page.evaluate(async i=>{
        if(window.outputFilm) display(await outputFilm.render(i/24))
        else seek(i)
        return screenCanvas.toDataURL('image/png').split(',')[1]
      },i)
      if(error) throw error
      if(!encoder.stdin.write(Buffer.from(png,'base64'))) await once(encoder.stdin,'drain')
      if(i%24===0) console.log('Frame '+i+' / 432')
    }
    encoder.stdin.end()
    const [exit]=await done
    if(exit!==0) throw Error('FFmpeg exited with code '+exit)
    renameSync(dest+'.part.mp4',dest+'.mp4')
    console.log(dest+'.mp4')
  } finally {
    if(encoder && !encoder.stdin.writableEnded) encoder.stdin.end()
    await browser.close()
  }
}
exportMovie().catch(e=>{console.error(e);process.exitCode=1})
