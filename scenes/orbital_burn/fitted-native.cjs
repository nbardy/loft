// Usage: tools/gpu_lock.sh node scenes/orbital_burn/fitted-native.cjs [Flight|Wash|...] [time] [WxH] [output.png] [channel] [local]
const {prepare,dir}=require('./fitted-assets.cjs')
const rig=require('./fitted-lens.js')()
const {writeFileSync}=require('node:fs')
const {execFileSync}=require('node:child_process')
const [camera='Flight',second='10.25',size='2400x1040',out=dir+'/native.png',channel='0',local='0']=process.argv.slice(2)
const time=Number(second),[w,h]=size.split('x').map(Number)
if(!Number.isFinite(time)||time<0||time>18)throw Error('Time is outside the 18 second flight')
const {hashes}=prepare()
const pose=rig.pose(camera,time)
pose.pass=Number(channel)
pose.local=Number(local)
const args=['render','scenes/orbital_burn/fitted.loft','--size',size,'--time',String(time),'--out',out]
const tables={Lens:rig.pack(pose,w,h),Dials:rig.dials(),Gear:rig.gearRows(pose.fold)}
for(const [key,data] of Object.entries(tables))writeFileSync(dir+'/'+key+'.bin',data)
for(const key of [...Object.keys(hashes),...Object.keys(tables)])args.push('--table',key+'='+dir+'/'+key+'.bin')
// The complete render executes the last tick before the image passes.
args.push('--preroll','collect='+(rig.steps(time)-1))
execFileSync(process.env.LOFT||'target/lab/loft',args,{stdio:'inherit'})
console.log(out,camera,time,'s',rig.steps(time),'ticks')
