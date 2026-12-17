// Usage: tools/gpu_lock.sh node scenes/orbital_burn/fitted-native.cjs [Flight|Wash|...] [time] [WxH] [output.png] [channel] [local] [live|cinema] [samples]
const {prepare,dir}=require('./fitted-assets.cjs')
const rig=require('./fitted-lens.js')()
const {writeFileSync,readFileSync}=require('node:fs')
const {execFileSync}=require('node:child_process')
const [camera='Flight',second='10.25',size='2400x1040',out=dir+'/native.png',channel='0',local='0',engine='live',samples='1']=process.argv.slice(2)
const time=Number(second),[w,h]=size.split('x').map(Number)
if(!Number.isFinite(time)||time<0||time>18)throw Error('Time is outside the 18 second flight')
if(!/^[1-9][0-9]*x[1-9][0-9]*$/.test(size)||!Number.isSafeInteger(w*h))throw RangeError('Expected positive integer WxH')
const pose=rig.pose(camera,time)
pose.pass=Number(channel)
pose.local=Number(local)
if(!['live','cinema'].includes(engine))throw Error('Expected live or cinema')
const cinema=engine==='cinema'
if(!Number.isInteger(+samples)||+samples<1||+samples>65536||(!cinema&&+samples>1))
  throw RangeError('Use 1..65536 Cinema samples or 1 Live frame')
if(cinema&&w*h>8294400)throw RangeError('Cinema supports up to 8294400 pixels')
const {hashes}=prepare()
const args=['render','scenes/orbital_burn/'+(cinema?'cinema':'fitted')+'.loft','--size',size,'--time',String(time),'--out',out]
const tables={Lens:rig.pack(pose,w,h),Dials:rig.dials(),Gear:rig.gearRows(pose.fold)}
if(cinema){
  args.push('--set','cinema_pixels='+w*h)
  const load=(name,ArrayType)=>{
    const data=readFileSync(dir+'/'+name+'.bin')
    return new ArrayType(data.buffer,data.byteOffset,data.length/4)
  }
  const lens=new Float32Array(52)
  lens.set(tables.Lens)
  lens[2]=lens[3]=0
  lens[47]=1; lens[48]=pose.aperture*.026; lens[50]=5
  if(+samples>1)args.push('--repeat','open_exposure..expose_mesh='+Number(samples))
  tables.Lens=lens
  tables.Tree=require('./fitted-tree.js')(load('Vertices',Float32Array),load('Corners',Uint32Array),tables.Gear)
  if(tables.Tree.length>2900000*4)throw Error('Increase posed_mesh capacity in cinema.loft')
  delete hashes.Transfer
}
for(const [key,data] of Object.entries(tables))writeFileSync(dir+'/'+key+'.bin',data)
for(const key of [...Object.keys(hashes),...Object.keys(tables)])args.push('--table',key+'='+dir+'/'+key+'.bin')
// The complete render executes the last tick before the image passes.
args.push('--preroll','collect='+(rig.steps(time)-1))
execFileSync(process.env.LOFT||'target/lab/loft',args,{stdio:'inherit'})
console.log(out,camera,time,'s',rig.steps(time),'ticks')
