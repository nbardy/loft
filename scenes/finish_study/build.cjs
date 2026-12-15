// From the workspace root. The embedded plan is the only shader source.
const {readFileSync,writeFileSync,mkdirSync}=require('node:fs')
const {execFileSync}=require('node:child_process')
const src='scenes/finish_study',out='out/finish_study'
const plan=JSON.parse(execFileSync(process.env.LOFT || 'target/lab/loft',
  ['show',src+'/main.loft','--json','--plan'],{maxBuffer:2<<20}))
if(plan.passes.map(p=>p.Authored?.label).join(',')!=='wear_deposit,wear_reduce,finish_plate')
  throw Error('Expected two wear passes followed by finish_plate')

// Use the public settings and channel_id accessors. Slot order can change
// with unrelated compiler inputs even when these functions stay the same.
const code=plan.modules[plan.passes[2].Authored.module].wgsl
function slots(name,count){
  const body=code.match(new RegExp('fn loft_user_'+name+'\\s*\\(\\s*\\)[^{]*\\{([^}]*)\\}'))?.[1]
  const words=Array.from((body||'').matchAll(/loft_params\[(\d+)u\]\.x/g),m=>4*Number(m[1]))
  if(words.length!==count)throw Error('Unexpected parameter layout for '+name)
  return words
}
const offsets=[...slots('settings',4),...slots('channel_id',1)]
const payload=JSON.stringify({plan,offsets}).replaceAll('<','\\u003c')
const html=readFileSync(src+'/viewer.html','utf8').replace('/*PLAN*/',()=>payload)
mkdirSync(out,{recursive:true})
writeFileSync(out+'/index.html',html)
console.log(out+'/index.html',Buffer.byteLength(html),'bytes')
