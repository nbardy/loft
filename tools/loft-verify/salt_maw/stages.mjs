// Original sheet names select one of four authored graphs. New plans
// can reuse a shot from a different sheet without changing the graph.
import {readFileSync} from 'node:fs'
import {resolve} from 'node:path'
import {fileURLToPath} from 'node:url'
// A pinned take must read settings from its own version of the scene.
export const sceneDir=resolve(process.env.SALT_SCENE||fileURLToPath(new URL('../../../scenes/salt_maw/',import.meta.url)))
export function stage(name){
 return ['studio','scale','surface','hdr','micro','cortex','cards','limits','sediment','clasts','prisms','burnish','alveoli','crimp','layers','sheath','striations','patina','shieldproof','abrasive','fieldproof','emery','blendproof'].includes(name)?'studio.loft':
  ['clay','column','comb','clay8'].includes(name)?'main.loft':
  ['patchproof','survey','fans','slides'].includes(name)?'bed.loft':'story.loft'
}
export function settings(scene){
 let source=readFileSync(resolve(sceneDir,scene),'utf8')
 if(source.includes('use self::sediment::'))source+='\n'+readFileSync(resolve(sceneDir,'sediment.loft'),'utf8')
 const values=Object.fromEntries([...source.matchAll(/^(?:pub )?param (\w+): f = ([\d.-]+)/gm)].map(m=>[m[1],Number(m[2])]))
 // Early shots stored changes from the clay and sand defaults. Keep that
 // base fixed when the author promotes the selected look to the scene.
 if(scene==='story.loft'||scene==='bed.loft'){
   const original=JSON.parse(readFileSync(new URL('original.json',import.meta.url)))
   for(const key of Object.keys(values))if(key in original)values[key]=original[key]
 }
 return values
}
