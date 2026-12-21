// Score colour independently of the trilinear readback test. The
// centre frame is fitted. The two exposure changes are held out.
import {readFileSync,writeFileSync} from 'node:fs'
import {resolve} from 'node:path'
import assert from 'node:assert/strict'
import {root,goal,reading,mean} from './umber.mjs'
const folder=resolve(root,'umberproof')
const jobs=JSON.parse(readFileSync(resolve(folder,'manifest.json')))
const papers=JSON.parse(readFileSync(resolve(root,'grades/swatches.json')))
const eligible=jobs.filter(j=>[7,12].includes(j.args.live.stock))
const records=eligible.map(({args,label})=>({label,paper:papers[args.live.stock][0],...reading(resolve(folder,args.out))}))
for(const v of records)console.log(v.label,v.paper,...v.colors,...[v.patch,v.haze,v.shadow].map(x=>+x.toFixed(3)))
const [o,u,a,b,c,d]=records
const before=mean([a.patch,c.patch]),after=mean([b.patch,d.patch])
const changes={before,after,improvement:1-after/before}
console.log(changes)
writeFileSync(resolve(root,'grades/umber.json'),JSON.stringify({goal,records,changes},null,2))
assert(records.length===6&&u.patch<2.5&&u.patch<o.patch&&u.haze<1.6)
assert(changes.improvement>1/3&&b.patch<a.patch&&d.patch<c.patch)
