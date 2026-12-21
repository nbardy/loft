// A grid on the same moving material at every stop. Use the full bed
// to classify contact before giving the observer a coarser terrain.
import {groundSurface} from './geometry.mjs'
import {createHash} from 'node:crypto'
import {deflateSync,inflateSync} from 'node:zlib'
import {existsSync,readFileSync,mkdirSync,writeFileSync,renameSync} from 'node:fs'
import {resolve} from 'node:path'
import assert from 'node:assert/strict'
const root=resolve(process.env.OUT||'out/sandworm_atlas')
const line=(n,start,step)=>Array.from({length:n},(_,i)=>start+i*step)
export const rows=[...line(101,0,4),...line(8,402,2),...line(40,420,4)]
export const around=80,unit=200
const x=line(97,16,2),z=line(73,24,2)
export const grid={x:x.length,z:z.length,body:rows.length*around}
export const stride=4*grid.body+x.length*z.length
const corner=(i,j)=>8*(150721+i+257*j)
function digest({t,live}){
    return createHash('sha256').update(JSON.stringify([t,Object.entries(live).sort(([a],[b])=>a<b?-1:a>b?1:0)])).digest('hex')
}
export function acquire(shell){
    assert.equal(shell.length,220826*8)
    const floor=groundSurface(shell)
    const values=new Int16Array(stride)
    let cursor=0
    function add(value){
       const v=Math.round(value*unit)
       if(!Number.isFinite(v)||v< -32768||v>32767)throw Error('Outside signed motion range '+value)
       values[cursor++]=v
       return (value-v/unit)**2
    }
    let error=0,clearance=0,highest=-Infinity
    for(const y of rows){
       const index=241*y
       for(let k=0;k<around;k++){
          const i=8*(index+3*k)
          const a=shell[i],b=shell[i+1],c=shell[i+2]
          const h=floor(a,c)
          if(h===null)throw Error('Off-centre motion sample at '+a+', '+c)
          error=Math.max(error,add(a)+add(b)+add(c))
          clearance=Math.max(clearance,add(b-h))
          highest=Math.max(highest,b-h)
       }
    }
    const u=x.map(i=>shell[corner(i,0)]),v=z.map(j=>shell[corner(0,j)+2])
    for(const j of z)for(const i of x)add(shell[corner(i,j)+1])
    assert.equal(cursor,values.length)
    return {u,v,values,highest,error:Math.sqrt(error),clearance:Math.sqrt(clearance)}
}
export function movement(name){
    const folder=resolve(root,'motion',name)
    mkdirSync(folder,{recursive:true})
    function file(n){return resolve(folder,String(n).padStart(3,'0')+'.bin')}
    function open(n,args){
        const path=file(n)
        if(!existsSync(path))return
        const bytes=readFileSync(path)
        const a=bytes.readUInt32LE()
        const header=JSON.parse(bytes.toString('utf8',4,4+a))
        if(args)assert.equal(header.key,digest(args),'Changed motion controls for '+name+' frame '+n)
        const data=inflateSync(bytes.subarray(4+a))
        assert.equal(data.length,2*stride)
        assert.equal(header.t,n/24)
        assert(header.error<=.00434&&header.clearance<=.00251)
        return {...header,values:new Int16Array(data.buffer,data.byteOffset,stride)}
    }
    function store(n,args,buffer){
       const {values,...info}=acquire(new Float32Array(buffer))
       const key=digest(args)
       assert.equal(n/24,args.t)
       const attached={key,t:args.t,...info}
       const data=Buffer.from(values.buffer,values.byteOffset,values.byteLength)
       const stamp=Buffer.from(JSON.stringify(attached))
       const size=Buffer.alloc(4)
       size.writeUInt32LE(stamp.length)
       const dest=file(n)
       const existing=open(n,args)
       if(existing){
           assert.deepEqual(existing.u,info.u)
           assert.deepEqual(existing.v,info.v)
           assert(Buffer.from(existing.values.buffer,existing.values.byteOffset,existing.values.byteLength).equals(data),
             'Repeated capture differs at '+name+' frame '+n)
           return 'checked'
       }
       const temporary=dest+'.'+process.pid
       writeFileSync(temporary,Buffer.concat([size,stamp,deflateSync(data,{level:1})]))
       renameSync(temporary,dest)
       return 'captured'
    }
    return {open,store}
}
