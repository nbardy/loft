// node scenes/optics_aaa/serenity/tube.cjs fast aaa reflection transmission
const fs=require('node:fs'),path=require('node:path'),{execFileSync}=require('node:child_process')
const root=path.resolve(__dirname,'../../..')
const home=require('node:os').homedir()
const main=home+'/git/loft'
const out=root+'/out/aaa-serenity'
const gallery=main+'/out/optics_library_aaa'
const loft=main+'/target/lab/loft'
fs.mkdirSync(out,{recursive:true})
fs.mkdirSync(gallery,{recursive:true})
for(const mode of process.argv.slice(2)){
    const id={fast:0,aaa:0,reflection:1,transmission:2}[mode]
    if(id===undefined)throw Error('Unknown plate')
    const batch=mode==='fast'?2:4
    const samples=mode==='fast'?batch:Number(process.env.SPP||(id===0?64:12))
    const size=process.env.SIZE||'1600x900'
    const [w,h]=size.split('x').map(Number)
    if(w*h>1440000||samples<batch||samples%batch!==0)throw Error('Maximum 1.44 MP, multiple of four samples required')
    const steps=mode==='fast'?12:48
    const graph=out+'/tube-'+mode+'.loft'
    const png=out+'/tube-'+mode+'.png'
    fs.writeFileSync(graph,fs.readFileSync(__dirname+'/tube.loft','utf8')
      .replace('"tube.wgsl"','"../../scenes/optics_aaa/serenity/tube.wgsl"')
      .replace('cull: none, STEPS: 48u',`cull: none, STEPS: ${steps}u`)
      .replace('SAMPLES: 4u, STEPS: 48u, PASS_ID: 0u',`SAMPLES: ${batch}u, STEPS: ${steps}u, PASS_ID: ${id}u`))
    execFileSync(home+'/.local/bin/agent-build',['--gpu-burst',loft,'render',graph,'--size',size,'--repeat','bore..bore='+(samples/batch),'--out',png],{stdio:'inherit'})
    execFileSync('cwebp',['-quiet','-q','95',png,'-o',gallery+'/tube-'+mode+'.webp'])
}
