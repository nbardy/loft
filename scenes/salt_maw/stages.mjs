// Original sheet names select one of four authored graphs. New plans
// can reuse a shot from a different sheet without changing the graph.
import {readFileSync} from 'node:fs'
export function stage(name){
 return ['studio','scale','surface','hdr','micro','cortex','cards','limits','sediment','clasts','prisms','burnish','alveoli','crimp','layers','sheath','striations','patina','shieldproof','abrasive','fieldproof','emery','blendproof'].includes(name)?'studio.loft':
  ['clay','column','comb','clay8'].includes(name)?'main.loft':
  ['patchproof','survey','fans','slides'].includes(name)?'bed.loft':'story.loft'
}
export function settings(scene){
 let source=readFileSync(new URL(scene,import.meta.url),'utf8')
 if(source.includes('use self::sediment::'))source+='\n'+readFileSync(new URL('sediment.loft',import.meta.url),'utf8')
 return Object.fromEntries([...source.matchAll(/^(?:pub )?param (\w+): f = ([\d.-]+)/gm)].map(m=>[m[1],Number(m[2])]))
}
