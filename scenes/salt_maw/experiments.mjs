import {readFileSync,mkdirSync,writeFileSync} from 'node:fs'
import {papers} from './papers.mjs'
import {resolve} from 'node:path'
const root=resolve(process.env.OUT||'out/sandworm_atlas')
mkdirSync(root,{recursive:true})
// Each planned set owns one contact sheet and its loose exposures.
const studies=new Set()
function saveSet(path,body){
  const name=path.slice(root.length+1,-5)
  if(studies.has(name))throw Error('Duplicate exposure set '+name)
  studies.add(name)
  writeFileSync(path,body)
}
function plan(name,entries,size){
  const jobs=entries.map(([label,live,t=0],i)=>({id:name+String(i).padStart(3,'0'),label,live,t,size}))
  saveSet(resolve(root,name+'.json'),JSON.stringify(jobs,null,2))
}
const shapes=[
  ['Stem',{lean:.25,crown:.21,shoulder:.64}],
  ['Hook',{lean:1.14,crown:-.89,shoulder:.89}],
  ['Reed',{lean:.89,crown:-.45,shoulder:.66,spacing:1.07}],
  ['Buttress',{lean:1.18,crown:-.53,shoulder:1.33,spacing:2.35}],
  ['Shear',{lean:1.3,crown:-.14,shoulder:1.12,spacing:1.8}],
  ['Bow',{lean:.52,crown:-1.03,shoulder:.96,pitch:.14}],
]
plan('column',shapes.flatMap(([name,p])=>[0,-.59,.58].map(yaw=>[name+'   /   '+Math.round(57.296*yaw)+' deg',{sun:-.18,altitude:.65,pan:0,rise:.03,height:62,...p,yaw}])),'608x704')
const teethCam={yaw:-.61,elevation:.49,closeup:1,pan:0,rise:0,height:22,altitude:1.05,sun:-.88}
plan('comb',[0,.7,1.25,2.8].flatMap(teeth=>[.54,.84,1.08].map(jaw=>['Lift '+teeth+'    /    Gape '+jaw,{...teethCam,teeth,jaw}])),'720x640')
import {wide} from './animation.mjs'
const variants=[
 ['Saddle',{}],['Chalice',{roll:-1.24,notch:.58,jaw:.97,reach:12}],
 ['Tusk',{jaw:.65,reach:13,notch:1.35,roll:-2.02,bias:.42}],
 ['Scoop',{roll:-.98,jaw:1.06,reach:11,bias:.29,notch:1.1}],
]
plan('light',variants.flatMap(([name,p])=>[-.62,.22,.71,1.23].map(sun=>[name+'   /   '+Math.round(57.296*sun)+' deg',{...p,sun}])),'640x704')
plan('prints',['Kiln','Saffron','Salt','Carmine','Night','Silver'].flatMap((name,stock)=>[-.65,0,.65].map(exposure=>[name+'   /   '+exposure+' EV',{stock,exposure,strength:1}])),'672x704')
plan('interior',variants.flatMap(([name,p])=>[-1.19,-.6,.02,.64].map(sun=>[name+'   /   '+Math.round(57.296*sun)+' deg',{...p,yaw:-.29,elevation:.34,closeup:1,height:31,pan:0,rise:.03,sun,altitude:.78}])),'704x640')
const beats=[0,.7,1,1.25,1.52,1.86,2.24,2.66,3.1,3.57,4.1,4.7,5.36,5.87,6.26,6.69,7.1,7.5,7.86,8.25,8.77,9.26,9.86,10.51,11.2,11.9,12.45,12.99]
plan('motion',beats.map(t=>[t.toFixed(2)+' s',{action:1,...wide(t)},t]),'768x432')
const path=resolve(root,'motion.json')
const frames=JSON.parse(readFileSync(path))
frames[0].dump='SandHistory'
writeFileSync(path,JSON.stringify(frames,null,2))
const stock=['Mantle','Lining','Lip','Enamel']
plan('studio',stock.flatMap((label,specimen)=>[[0,0],[1,0],[1,1]].map(([detail,rig])=>[label+'    /    '+(!detail?'Control':rig?'Rake':'Soft'),{specimen,detail,rig}])),'768x432')
plan('scale',stock.flatMap((label,specimen)=>[10000,1800,480,96,12].map(width_mm=>[label+'   /   '+width_mm+' mm',{specimen,width_mm,flat:1,rig:1}])),'512x448')
plan('surface',stock.flatMap((label,specimen)=>[0,1,2,3].map(channel=>[label+'    /    '+['Beauty','Base','Normal','Roughness'][channel],{specimen,channel,width_mm:720}])),'640x384')
const cameras=[
 ['Below',{yaw:-.14,elevation:-.11,height:59,rise:.085,pan:-.11}],
 ['Crest',{yaw:-.42,elevation:-.055,height:56,rise:.1,pan:-.03}],
 ['Lean',{yaw:.085,elevation:-.05,height:57,rise:.087,pan:-.11}],
 ['Eye',{yaw:-.05,elevation:.055,height:54,rise:.105,pan:-.106}],
 ['Flank',{yaw:-.73,elevation:-.09,height:58,rise:.075,pan:.06}],
]
const next=[
 ['Saddle',{roll:-1.91,notch:.88}],
 ['Reed',{roll:-1.74,reach:8.4,shoulder:.76,spacing:1.23,jaw:.81,lean:1.15,crown:-.49}],
 ['Hook',{roll:-2.06,reach:9.8,notch:1.23,jaw:.96,lean:1.24,crown:-.69,bias:.28,shoulder:.86}],
 ['Shell',{roll:-2.22,notch:.56,reach:8.8,jaw:.94,bias:.37,spacing:1.8,shoulder:1.15}],
 ['Blade',{roll:-1.44,reach:11,bias:.29,notch:1.33,jaw:.82,crown:-.72,shoulder:.87}],
]
plan('poses',next.flatMap(([label,p])=>cameras.map(([camera,view])=>[label+'   /   '+camera,{...p,...view}])),'704x736')
plan('second',next.flatMap(([name,p])=>[.05,.39,.79,1.17].map(sun=>[name+'    /    '+Math.round(sun*57.3)+' deg',{...p,sun,altitude:.62,yaw:-.33,elevation:.23,closeup:1,rise:.04,pan:0,height:34}])),'768x672')
plan('relight',[-.38,.15,.5,.83,1.17].flatMap(sun=>[.17,.43,.79,1.13].map(altitude=>['Az '+Math.round(57.3*sun)+'   /   El '+Math.round(57.3*altitude),{sun,altitude,...cameras[0][1]}])),'640x704')
plan('motion2',beats.map(t=>[t.toFixed(2)+' s',{action:1,...wide(t)},t]),'832x468')
plan('cuts',[1.86,2.54,3.48,6.38,7.55,11.65].flatMap(t=>[0,1,2].map(edition=>[t.toFixed(2)+' s    /    '+['Print','Linocut','Graphite'][edition],{action:1,...wide(t),edition},t])),'832x468')
plan('sandline',[7.1,7.8,8.51,9.3].flatMap(t=>[[.28,.22],[-.77,.24],[-1.74,.32],[-2.35,.1]].map(([yaw,elevation])=>[t.toFixed(2)+' s   /   '+Math.round(57.3*yaw)+' deg',{action:1,closeup:1,pan:0,rise:0,height:33,yaw,elevation,sun:-.41},t])),'736x512')
plan('micro',stock.flatMap((label,specimen)=>[480,96,24,12].map(width_mm=>[label+'    /    '+width_mm+' mm',{specimen,width_mm,flat:1,rig:1}])),'608x512')
plan('hdr',stock.flatMap((label,specimen)=>[0,1].map(rig=>[label+'    /    '+rig,{specimen,rig,channel:5}])),'512x320')
const anatomy=[
 ['Saddle',{roll:-1.91,notch:.88,lean:1.08,crown:-.56}],
 ['Cowl',{roll:-1.98,notch:1.03,reach:9.3,shoulder:.86,spacing:1.55,jaw:.82,lean:1.17,crown:-.55,bias:.3}],
 ['Barb',{roll:-1.57,notch:.85,reach:9.6,jaw:.94,lean:1.25,crown:-.78,bias:.32,shoulder:.92}],
 ['Crown',{roll:-1.74,notch:1.15,reach:9.8,shoulder:.88,spacing:1.63,jaw:.83,lean:1.12,crown:-.50,bias:.19,pitch:.64}],
]
const keys=[
 ['Red',{sun:-.22,altitude:.33,yaw:-.07}],
 ['Amber',{sun:.18,altitude:.53,yaw:.055}],
 ['Rim',{sun:.54,altitude:.34,yaw:.12}],
 ['Low',{sun:.23,altitude:.27,yaw:.024,elevation:-.143,rise:.11,height:55}],
 ['High',{sun:.32,altitude:.89,yaw:.055,elevation:.02,pan:-.075,height:56,rise:.088}],
]
plan('portrait3',anatomy.flatMap(([name,p])=>keys.map(([key,l])=>[name+'   /   '+key,{...p,...l}])),'848x896')
plan('feeding',[7.37,7.91,8.65,9.3,9.95].flatMap(t=>[[-.61,.11],[-1.43,.13],[-2.36,.055],[2.83,.14]].map(([yaw,elevation])=>[t.toFixed(2)+' s    /    '+Math.round(yaw*57.3)+' deg',{action:1,closeup:1,pan:0,rise:0,height:28,yaw,elevation,sun:-.32,dust:.74},t])),'800x512')
plan('action3',beats.map(t=>[t.toFixed(2)+' s',{action:2},t]),'896x504')
plan('lining',anatomy.flatMap(([name,p])=>[0,.64,1.12,1.67].map(amber=>[name+'   /   Return '+amber,{...p,amber,closeup:1,pan:0,height:31,rise:.05,elevation:.29,yaw:-.37,sun:.48,altitude:.68}])),'832x736')
plan('prints3',['Kiln','Saffron','Salt','Carmine','Night','Silver'].flatMap((name,stock)=>[-.65,0,.65].map(exposure=>[name+'   /   '+exposure+' EV',{stock,exposure,strength:1,...anatomy[1][1],...keys[1][1]}])),'768x832')
plan('finalists',anatomy.flatMap(([name,p])=>keys.map(([key,l])=>[name+'   /   '+key,{...p,...l}])),'848x896')
const keyTimes=[1.22,1.68,1.93,2.12,2.34,2.54,2.81,3.17,3.57,4.4,5.72,6.38,6.91,7.42,7.98,8.64,9.2,9.85,10.22,11.4]
plan('arc',keyTimes.map(t=>[t.toFixed(2)+' s',{action:2},t]),'960x540')
plan('flow',[7.37,7.91,8.65,9.3,9.95].flatMap(t=>[[-.61,.11],[-1.43,.13],[-2.36,.055],[2.83,.14]].map(([yaw,elevation])=>[t.toFixed(2)+' s    /    '+Math.round(yaw*57.3)+' deg',{action:1,closeup:1,pan:0,rise:0,height:28,yaw,elevation,sun:-.32,dust:.74},t])),'800x512')
plan('recess',anatomy.flatMap(([name,p])=>[-.47,.05,.48,.94].map(sun=>[name+'   /   '+Math.round(57.296*sun)+' deg',{...p,closeup:1,pan:0,height:31,rise:.05,elevation:.29,yaw:-.37,sun,altitude:.68}])),'832x736')
plan('reprint',['Kiln','Saffron','Salt','Carmine','Night','Silver'].flatMap((name,stock)=>[-.65,0,.65].map(exposure=>[name+'   /   '+exposure+' EV',{stock,exposure,strength:1,...anatomy[1][1],...keys[1][1]}])),'768x832')
// Changes in curvature and light are isolated before choosing a new take.
const flexes=[
 ['Circle',{}],['Early',{bow:-.24}],['Late',{bow:.21}],
 ['Away',{bank:-.42,bow:-.09}],['Forward',{bank:.46,bow:.08}],['Roll',{bank:.55,bow:-.19}],
]
const bodyViews=[[-.12,-.04],[-.86,.04],[.45,.12],[-.21,.9]]
const checks=[
 ['Constant bend',{}],['Straight',{lean:.32,crown:.32}],['Reverse',{lean:-.81,crown:.71}],['Pitch',{pitch:.94,travel:42.5}],
 ...flexes.slice(1),
 ...[2.74,3.43,4.7,5.86,6.32,7.5,8.5,9.5,10.4,11.75,12.8].flatMap(t=>[0,1].map(sway=>[t+' s   /   '+(sway?'Free':'Planar'),{sway,bow:sway*.095,bank:sway*.21,action:2},t]))
]
function reads(name,items,table,frame){
 plan(name,items,frame)
 const file=resolve(root,name+'.json')
 const a=JSON.parse(readFileSync(file))
 a.forEach(j=>{j.dump=table})
 writeFileSync(file,JSON.stringify(a,null,2))
}
reads('spine',checks.map(([name,p,t])=>[name,{channel:1,height:75,pan:0,...p},t]),'BurrowSpine','352x224')
reads('gradegrid',['Kiln','Saffron','Salt','Carmine','Night','Silver'].map((name,stock)=>[name,{stock,strength:1}]),'Grade','192x192')
plan('body',flexes.flatMap(([label,p])=>bodyViews.map(([yaw,elevation])=>[label+'   /   '+Math.round(yaw*57.3)+' deg',{...p,channel:1,height:64,pan:0,rise:.05,yaw,elevation,sun:-.08,altitude:.75}])),'656x672')
plan('pressure',[0,.3,.64,1.24].flatMap(weathering=>[0,1,3,5].map(channel=>['Wear '+weathering+'    /    '+['Key','Form','','Normal','','Shadow'][channel],{...anatomy[1][1],...keys[1][1],weathering,channel}])),'704x768')
plan('bendlight',flexes.flatMap(([name,p])=>[[-.22,.39],[.10,.67],[.32,.38],[.59,.25]].map(([sun,altitude])=>[name+'   /   '+Math.round(57.3*sun)+' deg',{...p,roll:-1.95,lean:1.04,crown:-.58,shoulder:.92,pitch:.39,bias:.26,spacing:1.59,weathering:.55,sun,altitude,height:60,pan:-.11,rise:.086}])),'784x848')
plan('whip',[1.94,2.94,3.68,4.6,5.43,6.19,7.22,8.74,10.52,11.59,12.52].flatMap(t=>[[0,0,0],[1.13,.095,.21],[.81,-.13,-.26]].map(([sway,bow,bank])=>[t.toFixed(2)+' s   /   '+(sway===0?'Circle':bow>0?'Toward':'Away'),{action:2,sway,bow,bank},t])),'800x450')
const hold={lean:1.035,crown:-.58,shoulder:.9,spacing:1.56,pitch:.439,weathering:.34,teeth:.71,relief:.57,reach:10.15,bias:.29,jaw:.87,roll:-1.984,notch:.82,amber:1.1}
const faces=[
 ['Saddle',{...hold,bow:.043,bank:.186}],
 ['Crook',{...hold,bow:.105,bank:.195,lean:.96,crown:-.72,roll:-1.85,bias:.36}],
 ['Hood',{...hold,bow:-.124,bank:.166,reach:9.81,bias:.32,roll:-1.88}],
 ['Fin',{...hold,bow:.023,bank:.09,roll:-2.18,bias:.38,reach:9.88,crown:-.54,notch:1.02}],
 ['Hook',{...hold,bow:.123,bank:.11,roll:-1.69,reach:9.4,lean:.98,crown:-.76}],
 ['Rush',{...hold,roll:-1.91,reach:10.2,bank:.29,bow:.075,lean:1.18,crown:-.42,pitch:.27}]
]
const portraitKeys=[
 ['Furnace',{yaw:.118,sun:.17,altitude:.405,height:55.2,rise:.11,pan:-.113,elevation:-.137,dust:.95}],
 ['Return',{yaw:.078,sun:.225,altitude:.547,height:56,rise:.098,pan:-.11,elevation:-.089,dust:1.11}],
 ['Copper',{yaw:-.046,sun:-.151,altitude:.29,height:58,rise:.092,pan:-.103,elevation:-.14,dust:.84}],
 ['Veil',{yaw:.142,sun:.41,altitude:.579,height:56,rise:.092,pan:-.087,elevation:-.078,dust:1.31}],
 ['Side',{yaw:-.19,sun:.41,altitude:.86,height:55,rise:.127,pan:-.02,elevation:.01,dust:.74}],
]
plan('silk',faces.flatMap(([form,c])=>portraitKeys.map(([key,p])=>[form+'    /    '+key,{...c,...p}])),'840x896')
const drams=[
 ['From below',{height:51,pan:-.11,rise:.12,elevation:-.17,yaw:-.14,sun:.22,altitude:.56}],
 ['Crosswind',{height:49,pan:-.24,rise:.15,elevation:.01,yaw:.259,sun:-.18,altitude:.48}],
 ['Distant',{height:68,pan:-.33,rise:.08,elevation:-.127,yaw:-.45,sun:.21,altitude:.44}],
 ['Backlight',{height:46,pan:.049,rise:.075,elevation:-.13,yaw:-.871,sun:.92,altitude:.39}],
]
plan('gust',[1.82,2.21,2.69,3.19,3.48].flatMap(t=>drams.map(([label,cam])=>[label+'   /   '+t.toFixed(2)+' s',{...faces[0][1],...cam,action:1,sway:.71,dust:1.11,ejecta:1.15},t])),'960x540')
plan('cortex',stock.flatMap((label,specimen)=>[10000,1800,480,96,24,12].map(width_mm=>[label+'    /    '+width_mm+' mm',{specimen,width_mm,flat:1,rig:1}])),'656x528')
plan('cards',stock.flatMap((label,specimen)=>[[0,0,0],[1,0,0],[1,1,0],[1,0,3]].map(([detail,rig,channel])=>[label+'    /    '+(!detail?'Control':channel?'Roughness':rig?'Rake':'Soft'),{specimen,detail,rig,channel}])),'784x448')
plan('limits',stock.flatMap((label,specimen)=>[0,1].map(rig=>[label+'    /    '+rig,{specimen,rig,channel:5}])),'512x320')
const details=[
 ['Fold',{yaw:-.47,elevation:.26,pan:-.28,rise:.29,closeup:1,height:13.9,sun:-.47,altitude:.63}],
 ['Lining',{yaw:-.77,elevation:.527,pan:.19,rise:.14,closeup:1,height:16,sun:-.69,altitude:.93}],
 ['Gullet',{yaw:-.56,elevation:.36,pan:-.03,rise:.055,closeup:1,height:29,sun:.39,altitude:.67}],
 ['Lip',{yaw:-.29,elevation:.42,pan:0,rise:-.211,closeup:1,height:15,sun:-.95,altitude:.65}],
 ['Flank',{yaw:.57,elevation:-.04,pan:.26,rise:-.21,closeup:1,height:23,sun:.12,altitude:.47}],
]
const hush={...faces[0][1],roll:-2.018,bank:.108,weathering:.39}
plan('cutsurface',details.flatMap(([name,p])=>[[0,0],[1,0],[1,4],[1,8]].map(([detail,channel])=>[name+'   /   '+(!detail?'Bare':channel===4?'Roughness':channel===8?'Strain':'Tissue'),{...hush,...p,detail,channel}])),'848x624')
plan('enamel',[0,.64,.98,1.53,2.21].flatMap(teeth=>[-1.24,-.64,-.18,.45].map(sun=>['Lift '+teeth+'   /   '+Math.round(sun*57.3)+' deg',{...hush,...details[1][1],teeth,sun}])),'784x624')
plan('transmission',details.flatMap(([name,p])=>[[0,0],[.85,0],[1.44,0],[1.44,9]].map(([amber,channel])=>[name+'   /   '+(channel?'Transmission':'Amber '+amber),{...hush,...p,amber,channel}])),'752x528')
plan('keepers',[faces[0],faces[2],faces[3],['Long',{...hush,crown:-.49,reach:10.44,bow:.026,bank:.165,lean:1.067,roll:-2.011,weathering:.46,pitch:.42,shoulder:.92,notch:.93,bias:.4}]].flatMap(([name,p])=>portraitKeys.slice(0,4).map(([label,key])=>[name+'   /   '+label,{...p,...key}])),'928x992')
// The edition is rendered directly from the chosen setups. Keep the
// oversampled inputs lossless for the print and coverage comparisons.
const issue=[]
function pull(id,label,group,number,size,overrides={},seconds){
 const j=JSON.parse(readFileSync(resolve(root,group+'.json')))[number]
 issue.push({id,label,size,t:seconds??j.t,live:{...j.live,...overrides},ext:'.png'})
}
pull('portrait','The long tongue','keepers',15,'2574x2754',{pitch:.433,yaw:.06,sun:.158,altitude:.501,weathering:.36,amber:1.32,reach:10.4,lean:1.074,roll:-2.024,bank:.144,height:56.3,rise:.108,pan:-.103,elevation:-.112,bias:.366,dust:1.16})
pull('veil','Veil','keepers',3,'2574x2754')
pull('breach','Above the spray','gust',8,'3456x1944',{height:52,rise:.122,amber:1.31,weathering:.49},2.81)
pull('valve','The wet fold','recess',2,'2880x2550',{teeth:.86,amber:1.1,weathering:.62})
pull('bite','The draw','flow',4,'3456x1944',{weathering:.53,dust:.67,teeth:.78},8.028)
pull('lining','Under the ridge','cutsurface',1,'3030x2232')
pull('cut','Crest, a drypoint','gust',10,'3456x1944',{edition:1,sun:.601})
pull('height','Buried light','silk',13,'2574x2754',{bank:.215,sun:.31,amber:1.22})
saveSet(resolve(root,'selected.json'),JSON.stringify(issue,null,2))
reads('patchproof',[
 ['Normal',{view_mode:1},5.8],['Seek',{view_mode:1},1.3],
 ['Left',{view_mode:1,wind_x:-4},5.8],['Right',{view_mode:1,wind_x:4},5.8],
 ['Repeat',{view_mode:1},5.8],['Loose',{view_mode:2,repose:.46},8.55],
 ['Firm',{view_mode:2,repose:.77},8.55]
],'SandPatch','448x336')
plan('survey',[1.17,2.3,3.72,5.8,8.64,10.92].flatMap(t=>[0,1,2,3].map(view_mode=>[t.toFixed(2)+' s   /   '+['Relief','Change','Transport','Difference'][view_mode],{view_mode},t])),'704x528')
plan('fans',[-5.2,-1.65,0,4.8].flatMap(wind_x=>[.71,1,1.28].map(spread=>['Wind '+wind_x+' m/s    /    Reach '+spread,{wind_x,spread,view_mode:1},6.14])),'800x600')
plan('slides',[.39,.48,.6,.81].flatMap(repose=>[1.4,6.1,8.6,10.1].map(t=>['Slope '+repose+'   /   '+t+' s',{repose,view_mode:0},t])),'704x528')
plan('crosswind',[1.79,2.42,3.2,4.22,5.27].flatMap(t=>[-5.2,0,4.8].map(wind_x=>[t.toFixed(2)+' s    /    '+wind_x+' m/s',{...faces[0][1],action:2,wind_x,sway:.81,dust:1.11,spread:1.09},t])),'896x504')
plan('bank',[6.96,7.57,8.48,9.31,10.17].flatMap(t=>[[0,0],[1,0],[1,.6],[1,1]].map(([bed_field,rake])=>[t.toFixed(2)+' s   /   '+(bed_field?'Lobe '+rake:'Radial'),{action:1,closeup:1,height:31,rise:-.04,pan:0,elevation:.27,yaw:-1.153,sun:-.34,dust:.42,bed_field,rake},t])),'800x512')
// Eighth sculpt. Compare the same mouth in clay, against the sun and
// illuminated from within. All poses preserve the envelope of the 7th rig.
const longTongue=issue[0].live
const faceStudy={...longTongue,closeup:1,pan:0,rise:.057,height:32.45,yaw:-.49,elevation:.29}
const oldValve={skew:0,scars:0,palate:0,plating:0,tooth_tip:.14}
const lips=[
  ['Even',oldValve],
  ['Underbite',{skew:-.84,scars:.55,palate:.81,jaw:.97}],
  ['Nipped',{skew:.46,scars:1.03,palate:.66,notch:1.09}],
  ['Vault',{skew:.8,scars:.58,palate:1.18,notch:.92}],
  ['Spade',{skew:1.19,scars:.73,palate:1.,notch:.67,jaw:.82}],
  ['Scissor',{skew:1.33,scars:1.3,palate:.34,notch:1.21,jaw:.71}],
]
const anatomyAngles=[
  ['Axial',{channel:1,yaw:-.79,elevation:.78,sun:-.33,altitude:1.08}],
  ['Profile',{channel:1,yaw:.58,elevation:.02,sun:-.28,altitude:.91}],
  ['Lit',{sun:-.16,altitude:.63}],['One rim',{yaw:.06,elevation:-.112,sun:.19,altitude:.55}],
]
plan('muscle',lips.flatMap(([label,p])=>anatomyAngles.map(([angle,cam])=>[label+'    /    '+angle,{...faceStudy,...p,...cam}])),'784x784')
plan('mantle',[-1,-.5,0,.38,.93,1.4].flatMap(plating=>[[-.71,1],[.08,1],[.08,0],[.74,0]].map(([yaw,channel])=>['Plating '+plating+'   /   '+(channel?'Clay':'Kiln')+' '+Math.round(57.3*yaw)+' deg',{...longTongue,height:61,rise:.068,pan:-.066,plating,channel,yaw}])),'672x816')
plan('vault',[0,.4,.81,1.13,1.5].flatMap(palate=>[0,1,9,11].map(channel=>['Hood '+palate+'   /   '+({0:'Kiln',1:'Clay',9:'Red',11:'Anatomy'})[channel],{...longTongue,...details[0][1],pan:-.19,rise:.23,skew:.7,palate,channel,height:17}])),'768x640')
plan('tips',[.14,.43,.68,.91].flatMap(tooth_tip=>[.61,1.06,1.6,2.4].map(teeth=>['End '+tooth_tip+'   /   Lift '+teeth,{...longTongue,...details[1][1],tooth_tip,teeth,skew:.61,palate:.93}])),'864x648')
plan('backlight',[-.81,-.21,.37,1.06,2.2].flatMap(sun=>[0,5,10,9].map(channel=>[Math.round(57.3*sun)+' deg   /   '+({0:'Kiln',5:'Sun',9:'Combined',10:'Through skin'})[channel],{...faceStudy,yaw:-.315,elevation:.127,height:30,skew:.76,scars:.61,palate:1,sun,channel}])),'736x672')
plan('alcove',[-2.62,-1.4,.13,1.67,2.91].flatMap(sun=>[7.77,8.55,9.86,11.22].map(t=>[Math.round(57.3*sun)+' deg   /   '+t+' s',{...longTongue,action:1,sun,altitude:.3,height:29,elevation:.38,yaw:-1.367,pan:-.13,rise:-.13,closeup:1,dust:.27,rake:.94,wind_x:-3.7},t])),'832x520')
plan('redwall',lips.flatMap(([label,p])=>[-.13,.14,.35].map(sun=>[label+'   /   '+Math.round(sun*57.3)+' deg',{...longTongue,...p,sun}])),'880x944')
plan('seam8',[.73,1.74,2.38,3.57,6.68,7.52,8.81,9.61,10.57,12.8].flatMap(t=>[0,3,5].map(i=>[lips[i][0]+'   /   '+t+' s',{...longTongue,...lips[i][1],action:2,sway:.81},t])),'512x288')
const mould={...longTongue,skew:.578,scars:.79,palate:.81,plating:.178,tooth_tip:.665,teeth:.8,notch:.823,jaw:.889,amber:1.14}
const negativeViews=[
 ['Test',{}],['Turn',{skew:.89,sun:.366,height:58,roll:-1.94,crown:-.63}],
 ['Rise',{skew:.433,sun:.21,altitude:.608,bank:.073,lean:.98}],
 ['Wet',{...faceStudy,amber:.9,skew:.76,scars:.79,palate:.93,plating:.178,teeth:.82,tooth_tip:.67}],
 ['Eruption',{...issue[2].live,action:1,skew:.59,scars:.73,palate:.71,sway:.88,plating:.23},2.74],
 ['Down',{...issue[4].live,action:1,sun:1.67},8.13]
]
saveSet(resolve(root,'ungraded.json'),JSON.stringify(negativeViews.map(([label,extra,t=0],i)=>({
  id:'ungraded'+String(i).padStart(3,'0'),label,size:i<4?'1104x1182':'1352x760',t,live:{...mould,...extra,grain:0,diffusion:0,strength:0},ext:'.png'
})),null,2))
const stockNames=['Kiln','Saffron','Salt','Carmine','Night','Silver','Sienna']
const galleryStocks=[...stockNames,...papers.map(p=>p.name)]
const plates82=[...galleryStocks,'Umber','Camera']
reads('cubeproof',plates82.map((label,stock)=>[label,{stock,strength:1}]),'Grade','192x192')
plan('bracket',stockNames.flatMap((name,stock)=>[-.65,0,.65].map(exposure=>[name+'   /   '+exposure+' EV',{...mould,stock,strength:1,exposure}])),'768x832')
plan('fitted',negativeViews.flatMap(([key,p,t])=>[['Neutral',0,0],['Kiln',0,1],['Sienna',6,1],['Light stain',6,.72]].map(([name,stock,strength])=>[key+'   /   '+name,{...mould,...p,grain:0,diffusion:0,stock,strength},t])),'832x888')
plan('pigment',[-.37,.09,.24,.52,1.13].flatMap(sun=>[.47,.93,1.39,1.88].map(amber=>[Math.round(sun*57)+' deg   /   Return '+amber,{...mould,skew:.64,roll:-1.998,notch:.793,sun,stock:6,strength:1,amber}])),'784x816')
const sienna={...mould,stock:6,strength:1}
const printSubjects=[
 ['Gate',sienna],
 ['Valve',{...faceStudy,...lips[3][1],stock:6,strength:.94,amber:1.18,skew:.51,notch:.74,yaw:-.183,elevation:.09}],
 ['Dry neck',{...sienna,lean:.95,pitch:.373,bank:-.063,plating:.51,yaw:.39,height:58,pan:-.113,rise:.125,altitude:.416,sun:.49}],
 ['Jet',{...sienna,...issue[2].live,action:1,sway:.88,height:56,rise:.077},2.74],
 ['Turn',{...sienna,action:2,sway:.93,sun:-.49,dust:1.36},5.48],
 ['Return',{...sienna,action:1,sun:1.67,height:28,rise:0,pan:0,elevation:.254,yaw:-1.57,closeup:1,dust:.51},8.57]
]
plan('scatter',printSubjects.slice(0,4).flatMap(([name,p,t])=>[0,.65,1.22,1.94].map(diffusion=>[name+'   /   Spill '+diffusion,{...p,grain:.19,diffusion},t])),'816x872')
plan('tooth',[[0,0],[.65,.4],[1,.75],[1.31,1.1],[1.69,1.47]].flatMap(([grain,diffusion])=>[0,3,4].map(edition=>['Grain '+grain+'   /   '+['Scan','','','Gouache','Chalk'][edition],{...sienna,grain,diffusion,edition,brush:6.2}])),'832x888')
plan('wash',printSubjects.flatMap(([name,p,t])=>[[0,1],[3,4.2],[3,10],[4,8.4]].map(([edition,brush])=>[name+'   /   '+(edition===0?'Scan':(edition===3?'Gouache ':'Chalk ')+brush),{...p,grain:.86,diffusion:.76,edition,brush},t])),'792x848')
plan('editions',printSubjects.flatMap(([name,p,t])=>[0,1,2,3,4].map(edition=>[name+'   /   '+['Scan','Engraving','Graphite','Gouache','Chalk'][edition],{...p,grain:.79,diffusion:.83,edition,brush:6.7},t])),'640x680')
plan('vantage',[.2,.48,.74,1.07].flatMap(skew=>[.36,.72,1.18,1.45].map(palate=>['Skew '+skew+'   /   Hood '+palate,{...sienna,skew,palate,roll:-2.08,notch:.766,altitude:.478,sun:.048,amber:1.29,diffusion:.97}])),'928x992')
plan('clay8',lips.flatMap(([name,profile])=>anatomyAngles.map(([angle,p])=>[name+'   /   '+angle,{closeup:1,height:34,pan:0,rise:.04,channel:1,...p,...profile}])),'640x640')
saveSet(resolve(root,'fibre.json'),JSON.stringify([.67,1.,1.33,1.66,1.97].map((grain,i)=>({
  id:'fibre'+i,label:'Grain '+grain,size:'1248x1332',live:{...sienna,diffusion:.97,grain},ext:'.png'
})),null,2))
const erupt={...sienna,action:1,bank:.139,sway:.81,roll:-2.063,notch:.792,grain:.56,skew:.54,palate:.78,sun:.17,altitude:.425,wind_x:-2.1,dust:.86}
const blast={...erupt,height:60,rise:.021,pan:-.11,yaw:-.19,elevation:-.018}
const turnover={...erupt,closeup:2,height:27,rise:.084,pan:0,elevation:.48,yaw:-1.865,sun:1.65,altitude:.379,dust:.51}
const flightRuns=[
 ['Riding',{},3.25,'Flights'],['Seek',{yaw:.61,sun:-.86},2,'Flights'],
 ['Wind',{wind_x:5.3},3.25,'Flights'],['Return',{},3.25,'Flights'],
 ['Impact',{},4.13,'LandingGrid'],['Bed',{},7.92,'SandPatch'],
 ['Track',{},3.25,'BurrowSpine'],['No coat',{coat:0},3.25,'Flights'],
 ['No coat / impact',{coat:0},4.13,'LandingGrid'],['No coat / bed',{coat:0},4.25,'SandPatch'],
 ['Gale',{wind_x:-6.8,wind_z:4.1,spread:1.41,impulse:1.28},4.25,'Flights'],
 ['Gale / impact',{wind_x:-6.8,wind_z:4.1,spread:1.41,impulse:1.28},4.25,'LandingGrid'],
 ['Gale / bed',{wind_x:-6.8,wind_z:4.1,spread:1.41,impulse:1.28},4.25,'SandPatch'],
 ['Shed',{},3.25,'LandingGrid'],['Rebuild',{},4.79,'SandPatch']
]
saveSet(resolve(root,'delivery.json'),JSON.stringify(flightRuns.map(([label,p,t,dump],i)=>({
 id:'delivery'+String(i).padStart(3,'0'),label,live:{...blast,...p},size:'512x288',dump,t
})),null,2))
const airborne=[1.81,2.29,2.93,3.54,4.32,5.45]
plan('riding',airborne.flatMap(t=>[0,.48,1].map(coat=>[t.toFixed(2)+' s   /   Coat '+coat,{...blast,coat},t])),'944x532')
plan('clinging',[.01,.32,.77,1.22].flatMap(cling=>[2.4,2.94,3.55,4.57].map(t=>[t.toFixed(2)+' s   /   Delay '+cling,{...blast,cling,dust:.37},t])),'800x488')
plan('throwing',[.07,.28,.49,.74].flatMap(carry=>[2.68,3.41,4.18,5.12].map(t=>[t.toFixed(2)+' s   /   Carry '+carry,{...blast,carry,dust:.54},t])),'800x488')
plan('fall',[1.84,2.58,3.19,4.07,4.96].flatMap(t=>[-1.24,-.58,.09,1.1].map(yaw=>[t.toFixed(2)+' s   /   '+Math.round(57.3*yaw)+' deg',{...blast,yaw,height:47,rise:.025,pan:0,sun:.51,impulse:1.24,cling:.44,carry:.39},t])),'848x544')
plan('hollow',[-2.22,-1.13,.52,1.67].flatMap(sun=>[7.03,8.78,9.89,11.48,12.7].map(t=>[Math.round(57.3*sun)+' deg   /   '+t+' s',{...turnover,sun,rake:.935,wind_x:-3.7},t])),'688x448')
plan('core',[.37,.56,.73,.89].flatMap(elevation=>[7.57,9.21,10.48,11.88].map(t=>[Math.round(57.3*elevation)+' deg   /   '+t+' s',{...turnover,yaw:-1.173,elevation,height:24,dust:.38},t])),'816x510')
// The comparison strip reuses the measured parameters. The camera can
// change across shutter times without changing the flight cache.
const fieldRuns=[0,7,10].map(i=>flightRuns[i])
const tracked=t=>{
 const v=wide(t)
 return {...v,height:v.height*1.08,rise:v.rise+.027}
}
plan('tracked',fieldRuns.flatMap(([label,p])=>Array.from({length:53},(_,i)=>[label+'   /   '+(i/4).toFixed(2)+' s',{...blast,...p,...tracked(i/4)},i/4])),'640x360')
plan('pairs',[1.87,2.43,2.94,3.46,3.85,4.46,5.12].flatMap(t=>fieldRuns.map(([label,p])=>[label+'   /   '+t.toFixed(2)+' s',{...blast,...p,...tracked(t)},t])),'944x532')
const stormCam=t=>({...blast,...tracked(t),grain:.45,dust:.87,opacity:1.35,suspension:1,ejecta:.71})
const fogTimes=[1.89,2.67,3.54,4.77,7.78,8.59,9.83]
const fogCam=t=>t<7?stormCam(t):{...turnover,height:29,grain:.48,elevation:.24,opacity:1.35,ejecta:.7,dust:.79}
const optics=[]
for(const t of [2.67,3.54,8.59])for(const [dump,extra] of [
 ['DustDensity',{}],['HazeField',{}],['DustDensity',{sun:-2.67}],['HazeField',{sun:-2.67}],
 ['HazeField',{opacity:2.7}],['AirGrains',{}]]){
 optics.push({id:'optics'+String(optics.length).padStart(3,'0'),label:t+'   /   '+dump,t,dump,live:{...fogCam(t),...extra},size:'496x288'})
}
saveSet(resolve(root,'optics.json'),JSON.stringify(optics,null,2))
plan('turbid',fogTimes.flatMap(t=>[[0,1.35],[1,.53],[1,1.35],[1,2.76]].map(([suspension,opacity])=>[t.toFixed(2)+' s   /   '+(suspension?'Density '+opacity:'Analytic'),{...fogCam(t),suspension,opacity},t])),'832x468')
plan('inlight',fogTimes.flatMap(t=>[0,1,2,3].map(cloud_view=>[t.toFixed(2)+' s   /   '+['All','Scattered','Particles','Sun / shadow'][cloud_view],{...fogCam(t),cloud_view,grain:0,diffusion:0},t])),'704x396')
plan('beams',[-1.42,-.37,.64,1.57,2.73].flatMap(sun=>[2.18,3.19,4.11,8.5].map(t=>[Math.round(sun*57.3)+' deg   /   '+t+' s',{...fogCam(t),sun,backlight:1.24,altitude:.339},t])),'864x486')
plan('motes',[.12,.46,.78,1.33].flatMap(ejecta=>[2.5,3.75,7.87,9.18].map(t=>[t.toFixed(2)+' s   /   Grain '+ejecta,{...fogCam(t),ejecta,opacity:1.82,stock:0,strength:.96},t])),'848x480')
plan('billow',[1.66,2.19,2.63,3.26,3.98,4.62].flatMap(t=>[[.33,.167],[-.2,-.035],[-.72,.08]].map(([yaw,elevation])=>[t.toFixed(2)+' s   /   '+Math.round(yaw*57.3)+' deg',{...stormCam(t),yaw,elevation,height:58,rise:.106,pan:-.073,sun:.98,backlight:1.32,impulse:1.2,carry:.416},t])),'832x552')
plan('muzzle',[7.17,7.73,8.29,8.88,9.56,10.21].flatMap(t=>[-1.05,-1.735,-2.15].map(yaw=>[t.toFixed(2)+' s   /   '+Math.round(yaw*57.3)+' deg',{...fogCam(t),yaw,closeup:1.65,rise:.023,height:22,sun:-1.48,opacity:1.47},t])),'848x512')
const wetCam={...turnover,gather:.81,crust:1.24,grain:.52,splay:.8,ejecta:.91,intake_dust:.34,dust:.77,closeup:1.53,height:22,elevation:.177,yaw:-1.76,sun:1.42,rise:.027}
const pressTimes=[7.5,8.25,9,9.75]
const contactTests=[
 ['History',{},7,'ContactLog'],['Seek',{yaw:.17},11.24,'ContactLog'],
 ['Reverse jaw',{roll:-1.05},9.3,'ContactLog'],['Rebuild',{},8,'ContactLog'],
 ...pressTimes.flatMap(t=>[0,.8].map(splay=>['Stroke '+splay,{splay},t,'Shell']))
]
saveSet(resolve(root,'contactproof.json'),JSON.stringify(contactTests.map(([label,p,t,dump],i)=>({
 id:'contactproof'+String(i).padStart(3,'0'),label,live:{...wetCam,...p},size:'512x288',dump,t
})),null,2))
plan('yielding',[7.32,7.76,8.42,9.1,9.7].flatMap(t=>[0,.42,.83].map(splay=>[t.toFixed(2)+' s   /   Splay '+splay,{...wetCam,splay,dust:.24,ejecta:0,height:20,crust:0},t])),'928x544')
plan('trace',[7,7.5,8.25,9.5,10.5,11.75,13].flatMap(t=>[0,1,12].map(channel=>[t.toFixed(2)+' s   /   '+(channel===0?'Print':channel===1?'Shape':'Contact'),{...wetCam,channel,closeup:1,sun:-.76,height:29,yaw:-1.24,elevation:.32},t])),'848x528')
plan('drag',[0,.49,.85,1].flatMap(gather=>[7.65,8.11,8.76,9.19].map(t=>[t.toFixed(2)+' s    /   Gather '+gather,{...wetCam,gather,yaw:-1.92,sun:-.544,elevation:.025,closeup:1.3,rise:-.087},t])),'816x494')
plan('intake',[.13,.28,.56,1].flatMap(intake_dust=>[7.76,8.19,8.67,9.34].map(t=>[t.toFixed(2)+' s    /   Dust '+intake_dust,{...wetCam,intake_dust,closeup:1.12,yaw:-1.63,sun:-.49,elevation:.134,rise:-.052,height:25},t])),'816x494')
plan('flour',[7.69,8.62,9.46,10.12,11.03,12.11].flatMap(t=>[0,1,1.71].map(crust=>[t.toFixed(2)+' s    /   Grit '+crust,{...wetCam,crust,closeup:1,height:22.8,yaw:-.87,sun:-.975,elevation:.176,rise:.01},t])),'848x526')
plan('sediment',[0,.37,.7,1.15].flatMap(crust=>['Mantle','Lining','Lip','Enamel'].map((name,specimen)=>[name+'   /   Grit '+crust,{specimen,width_mm:1024,rig:1,crust}])),'784x488')
plan('clasts',[1800,480,96,24,12].flatMap(width_mm=>[0,.31,.58,1].map(crust=>[width_mm+' mm   /   Grit '+crust,{specimen:2,width_mm,rig:1,flat:1,crust}])),'726x540')

const pullCam={...wetCam,source_cells:1,gather:.936,spiral:.449,ejecta:.8,crust:1.32,grain:.41,shutter:.018,
 yaw:-2.091,sun:-.54,altitude:.26,elevation:.143,height:13.36,rise:.096,pan:0,closeup:1.961,dust:.46,intake_dust:.27,opacity:1.13}
const sourceTests=[
 ['Sources',{},8.4],['Sources',{sun:2.33,spiral:0},12.4],['Sources',{rake:.01},8],['Sources',{},7],
 ['AirGrains',{},8.4],['AirGrains',{},8.382],['AirGrains',{shutter:0},8.4],
 ...[7.25,7.58,7.91,8.89,9.48,10.12,10.74].map(t=>['AirGrains',{},t]),
 ['SandPatch',{},8.4],['LandingGrid',{},8.4]
]
saveSet(resolve(root,'sourceproof.json'),JSON.stringify(sourceTests.map(([dump,p,t],i)=>({
 id:'sourceproof'+String(i).padStart(3,'0'),label:dump+' / '+t,live:{...pullCam,...p},size:'512x288',dump,t
})),null,2))
plan('rills',[7.65,8.14,8.69,9.28,9.91].flatMap(t=>[0,.67,.954,1].map((gather,i)=>[t.toFixed(2)+' s   /   '+(i?'Gather '+gather:'Ring'),{...pullCam,source_cells:i?1:0,gather:i?gather:.92},t])),'864x504')
plan('gapstudy',[-2.848,-2.45,-2.124,-1.83,-1.41,-.994].flatMap(yaw=>[.042,.21,.382,.565].map(elevation=>[Math.round(57.3*yaw)+' deg    /    Eye '+Math.round(57.3*elevation),{...pullCam,yaw,elevation,height:16.9},8.56])),'768x496')
plan('sweep',[-1.4,-.76,0,.57,1.25].flatMap(spiral=>[7.93,8.28,8.86,9.62].map(t=>[t.toFixed(2)+' s   /   '+Math.round(57.3*spiral)+' deg',{...pullCam,yaw:-2.338,elevation:.206,height:12.68,sun:.28,spiral},t])),'848x486')
plan('crackle',[-1,-.34,.25,1.01,1.94].flatMap(sun=>[0,.008,.019,.04].map(shutter=>[Math.round(57.3*sun)+' deg   /   '+Math.round(shutter*1000)+' ms',{...pullCam,yaw:-1.35,elevation:.131,shutter,sun,height:12.2,rise:.11},8.43])),'800x480')
plan('undertow',[7.58,7.93,8.28,8.63,8.98,9.33].flatMap(t=>[0,1,2,3].map(cloud_view=>[t.toFixed(2)+' s   /   '+['Print','Light','Density','Shadow'][cloud_view],{...pullCam,cloud_view,elevation:.228,spiral:-.65,yaw:-1.93,sun:.7,opacity:1.2,intake_dust:.55},t])),'736x450')
plan('grit',[9.84,10.1,10.36,10.62,10.88].flatMap(t=>[0,.94,1.82,-1].map(crust=>[t.toFixed(2)+' s   /   '+(crust<0?'Contact':'Grit '+crust),{...pullCam,crust:crust<0?1.5:crust,channel:crust<0?12:0,yaw:-1.32,sun:2.324,altitude:.19,elevation:.119,height:14.06,closeup:1,rise:-.236,pan:.155},t])),'816x538')

const windowCam={...pullCam,yaw:-2.52,closeup:1.914,height:15.7,elevation:.103,rise:.063,pan:0,sun:.118,altitude:.361,dust:.6,gather:.914}
const focusTests=[]
for(const intake_cell of [1,.61,.42,.38])for(const [dump,extra] of [
 ['DustDensity',{}],['HazeField',{}],['DustDensity',{sun:-2.67}],['HazeField',{sun:-2.67}],
 ['HazeField',{opacity:2.7}],['AirGrains',{}]]){
 focusTests.push({id:'focusproof'+String(focusTests.length).padStart(3,'0'),label:intake_cell+' m   /   '+dump,t:8.4,dump,live:{...windowCam,intake_cell,opacity:1.35,...extra},size:'416x272'})
}
saveSet(resolve(root,'focusproof.json'),JSON.stringify(focusTests,null,2))
const streaks=[]
for(const t of [2.85,3.65,7.87,8.42,9.4])for(const [shutter,ejecta] of [[0,.82],[.008,.82],[.018,.82],[.028,.82],[.04,.82],[.04,0],[0,.82]]){
 streaks.push({id:'trails'+String(streaks.length).padStart(3,'0'),label:t+' s   /   '+shutter,t,live:{...(t>7?windowCam:stormCam(t)),shutter,ejecta,grain:0,diffusion:0,cloud_view:6},size:'768x432',ext:'.png'})
}
saveSet(resolve(root,'trails.json'),JSON.stringify(streaks,null,2))
const amberCam={...pullCam,yaw:-1.35,elevation:.131,height:12.2,rise:.11,sun:1.94,grain:.56,opacity:1.35,intake_dust:.49,glint:.62}
plan('wick',[7.88,8.43,8.91,9.45,10.21].flatMap(t=>[0,.008,.019,.04].map(shutter=>[t.toFixed(2)+' s    /    '+Math.round(1000*shutter)+' ms',{...amberCam,shutter},t])),'800x480')
plan('narrow',[1,.72,.52,.42,.38].flatMap(intake_cell=>[0,1,2,3].map(cloud_view=>[Math.round(intake_cell*100)+' cm   /   '+['Print','Light','Density','Shadow'][cloud_view],{...windowCam,cloud_view,grain:.39,intake_cell,intake_dust:.63,spiral:-.66,sun:-.5},8.36])),'824x494')
plan('parallax',[2.24,3.46,7.91,8.45,9.46].flatMap(t=>[0,4,5].map(cloud_view=>[t.toFixed(2)+' s   /   '+(cloud_view===0?'Print':cloud_view===4?'Coverage':'Depth'),{...(t<7?stormCam(t):windowCam),cloud_view,grain:.24,grain_depth:1.7,glint:.41,ejecta:1},t])),'856x481')
plan('clarity',[0,.6,1.33,2.1,3.42].flatMap(grain_depth=>[2.17,3.1,7.97,8.85].map(t=>[t.toFixed(2)+' s    /    Depth '+grain_depth,{...(t<7?stormCam(t):windowCam),grain_depth,glint:.48,grain:.46,ejecta:1},t])),'812x488')
plan('swallow',[7.32,7.81,8.17,8.53,8.91,9.26,9.64,10.17].flatMap(t=>[[windowCam,-2.54],[windowCam,-2.12],[amberCam,-1.35]].map(([style,yaw])=>[t.toFixed(2)+' s    /    '+Math.round(yaw*57.3)+' deg',{...style,yaw,shutter:.014,grain_depth:1.49,glint:.57,spiral:.44,grain:.55},t])),'848x510')

const amberGap={...amberCam,glint:1.53,grain:.429,dust:.44,intake_dust:.21,opacity:.87,grain_depth:2.59,ejecta:1.19,shutter:.0085}
plan('balance',[[.06,.32],[.19,.75],[.23,1.21],[.28,1.87],[.58,1.71]].flatMap(([intake_dust,glint])=>[.6,.93,1.25,1.6].map(ejecta=>['Haze '+intake_dust+'   /   Glint '+glint+'   /   Size '+ejecta,{...amberGap,intake_dust,glint,ejecta},8.43])),'810x482')
plan('drop',[7.67,8.06,8.45,8.84,9.23,9.62].flatMap(t=>[[-2.49,2.848],[-2.22,2.55],[-1.73,-.18],[-1.38,1.94]].map(([yaw,sun])=>[t.toFixed(2)+' s   /   '+Math.round(yaw*57.3)+' deg',{...amberGap,yaw,sun,altitude:.257,elevation:.132,closeup:1.927,height:15.4},t])),'824x492')

const knife={...sienna,diffusion:.83,grain:.72,saddle:0,lip_roll:0,vault:0,lamellae:0}
const pocket={...knife,saddle:.67,lip_roll:.74,vault:.82,lamellae:.81,spacing:1.67,skew:.463,weathering:.49,bias:.318,amber:1.22}
const anatomy16=[
 ['Previous',knife],
 ['Blunt',{...pocket,saddle:.98,lip_roll:1.08,vault:.66,skew:.27,notch:.58,roll:-1.962,bias:.218}],
 ['Curl',{...pocket,saddle:.5,lip_roll:1.22,vault:1.21,skew:.72,notch:.71,reach:11.14}],
 ['Fork',{...pocket,saddle:-.56,lip_roll:.61,vault:.64,reach:11.83,skew:.59,roll:-2.146,notch:.92}],
 ['Spoon',pocket],
 ['Cowl',{...pocket,roll:-1.806,saddle:.89,lip_roll:.826,vault:1.17,teeth:.72,notch:.998,reach:10.98,bias:.403,shoulder:1.034,spacing:1.89}],
 ['Sling',{...pocket,roll:-2.19,saddle:.372,lip_roll:.534,vault:1.07,teeth:.72,notch:.69,reach:9.87,bias:.411,crown:-.574,bank:.248,bow:.065}]
]
const quarter16=[
 ['Face',{yaw:-.782,elevation:.498,height:32.7,pan:0,rise:.049,closeup:1}],
 ['Three quarters',{yaw:-.314,elevation:.122,height:34.36,pan:0,rise:.053,closeup:1}],
 ['Profile',{yaw:.227,elevation:.012,height:36.44,pan:0,rise:.033,closeup:1}],
 ['Reverse',{yaw:.94,elevation:.1,height:36.4,pan:0,rise:0,closeup:1}]
]
plan('faces',anatomy16.flatMap(([label,p])=>quarter16.map(([angle,v])=>[label+'   /   '+angle,{...p,...v,channel:1,altitude:.74,sun:-.24}])),'748x622')
plan('cups',[-1,-.49,0,.53,.981].flatMap(saddle=>[0,.43,.81,1.26].map(lip_roll=>['Width '+saddle+'   /   Curl '+lip_roll,{...pocket,saddle,lip_roll,...quarter16[1][1],yaw:-.089,elevation:.064,grain:.52}])),'846x744')
plan('roof',[0,.36,.79,1.04,1.35].flatMap(vault=>[0,1,9,13].map(channel=>['Rise '+vault+'    /    '+({0:'Colour',1:'Clay',9:'Return',13:'Fold'})[channel],{...pocket,vault,...quarter16[1][1],yaw:-.329,elevation:.278,height:22,rise:.187,pan:-.13,channel,sun:.54}])),'752x544')
plan('scales',[0,.45,.779,1.04,1.31].flatMap(lamellae=>[1.14,1.48,1.81,2.22].map(spacing=>['Overlap '+lamellae+'   /   Pitch '+spacing+' m',{...pocket,lamellae,spacing,height:43,rise:-.018,pan:-.186,sun:.02,yaw:.138}])),'740x744')
plan('gait',anatomy16.flatMap(([label,p])=>[[-.28,.48],[.124,.445],[.31,.557]].map(([sun,altitude])=>[label+'   /   '+Math.round(57.296*sun)+' deg',{...p,sun,altitude}])),'828x892')
plan('ropes',anatomy16.slice(1).flatMap(([label,p])=>[1.91,3.62,6.11,8.64,10.88].map(t=>[label+'   /   '+t.toFixed(2)+' s',{...blast,...p,action:1,...tracked(t),sway:.77,height:tracked(t).height*1.08,grain_depth:2.5,ejecta:1.07},t])),'736x446')
plan('notches',anatomy16.slice(1).flatMap(([label,p])=>[-.72,-.295,.08,.46].map(sun=>[label+'   /   '+Math.round(sun*57.3)+' deg',{...p,...quarter16[0][1],yaw:-.57,elevation:.421,height:21.39,rise:.154,pan:-.093,sun,altitude:.747,grain:.51}])),'780x606')
reads('formproof',[0,3.62,8.41].flatMap(t=>anatomy16.map(([label,p])=>[label,{...p,channel:1,action:t===0?0:1,grain:0,dust:0,sway:.77},t])),'Shell','384x288')
reads('bendproof',[
 ...[0,3.62,8.41].flatMap(t=>anatomy16.map(([label,p])=>[label,{...p,channel:1,action:t===0?0:1,grain:0,dust:0,sway:.77},t])),
 ...[2.2,4.07,5.6,6.57,7.49,8.11,9.6,10.58,11.42,12.3].map(t=>['Long undercut',{...anatomy16[5][1],channel:1,action:1,sway:1.29,lamellae:1.35,spacing:1.8},t])
],'Shell','368x232')
plan('thrust',[1.15,2.04,3.63,6.38,7.51,8.46,10.37].flatMap(t=>[0,.8,1.35].map(lamellae=>[t.toFixed(2)+' s   /   Overlap '+lamellae,{...pocket,action:1,lamellae,...tracked(t),sway:.77,channel:1,sun:-.19,altitude:.7,height:tracked(t).height*.89},t])),'876x506')

const highLip={...anatomy16[6][1],lip_roll:.496,skew:.438,saddle:.52,bias:.362,weathering:.455,
  scars:.62,vault:.824,palate:.91,amber:1.26,spacing:1.71,lamellae:.59,grain:.735,
  exchange:1,absorption:.873,return_gain:1.71,bounces:2}
const sectionCam={...highLip,...quarter16[1][1],yaw:-.57,elevation:.426,height:29.35,pan:-.053,rise:.089,grain:.43}
const panelproof=[]
for(const [p,t] of [[sectionCam,0],[{...sectionCam,action:1,sway:.8},3.53],[{...sectionCam,action:1,sway:.8,closeup:1.6,height:27},8.35]]){
 for(const [dump,extra] of [
 ['Panels',{}],['Irradiance',{}],['ViewSums',{}],['Panels',{yaw:.6,rise:-.17}],['Irradiance',{yaw:.6,rise:-.17}],
 ['Panels',{absorption:2*p.absorption}],['Irradiance',{absorption:2*p.absorption}],
 ['Panels',{sun:-1.94}],['Irradiance',{sun:-1.94}]]){
 panelproof.push({id:'panelproof'+String(panelproof.length).padStart(3,'0'),label:dump,t,live:{...p,...extra},size:'418x288',dump})
 }
}
saveSet(resolve(root,'panelproof.json'),JSON.stringify(panelproof,null,2))
plan('transport',[-1.65,-.44,.06,.61,1.29].flatMap(sun=>[0,14,15,16,17].map(channel=>[Math.round(sun*57.3)+' deg    /    '+({0:'Print',14:'Transmitted',15:'First ×5',16:'Second ×16',17:'Coverage'})[channel],{...sectionCam,sun,channel}])),'678x536')
plan('absorption',[.32,.57,.94,1.43,2.36].flatMap(absorption=>[-.43,-.05,.35,.972].map(sun=>['Loss '+absorption+'   /   '+Math.round(sun*57.3)+' deg',{...sectionCam,absorption,sun}])),'812x674')
plan('resonance',[0,.49,1,1.61,2].flatMap(bounces=>[0,.64,1.5,3.3].map(return_gain=>['Pass '+bounces+'   /   Return '+return_gain,{...sectionCam,absorption:1.02,bounces,return_gain,sun:-.641,altitude:.77,elevation:.35,height:25}])),'736x630')
plan('furnace',[-.52,-.25,.055,.337,.612,1.027].flatMap(sun=>[0,.42,.78,1].map(exchange=>[Math.round(57.3*sun)+' deg   /   Exchange '+exchange,{...highLip,sun,exchange}])),'764x832')
plan('torch',[1.92,3.28,4.11,5.88,7.27,8.51,10.89].flatMap(t=>[0,.6,1].map(exchange=>[t.toFixed(2)+' s   /   Exchange '+exchange,{...highLip,action:1,sway:.8,exchange,closeup:1,height:34,rise:.019,pan:0,elevation:.136,yaw:-.43-.98*Math.min(1,Math.max(0,(t-5)/1.8)),sun:-.23,ejecta:.87},t])),'822x514')

const plunge={...highLip,action:3,sway:.84,bank:.091,dust:.83,opacity:1.26,backlight:1.043,exchange:.568,grain:.54,
  grain_depth:2.49,ejecta:1.076,shutter:.0108,sun:.268,altitude:.388,arch:.144,kick:1,wind_x:-1.86,wind_z:.59}
const spans=[-.26,-.075,.144,.315]
const headOn={height:48,pan:-.453,rise:-.112,yaw:.08,elevation:.17}
const archProof=[]
function proof18(live,t,dump){
 archProof.push({id:'diveproof'+String(archProof.length).padStart(3,'0'),label:dump+'    /    '+t,t,live:{...plunge,...headOn,...live},size:'512x288',dump})
}
for(const arch of spans){
 for(const dump of ['BurrowSpine','Flights','LandingGrid','SandPatch'])proof18({arch},7.5,dump)
 for(const t of [6.58,7.03,13])proof18({arch},t,'Shell')
}
proof18({action:1},7.5,'BurrowSpine')
proof18({action:1},7.5,'Flights')
proof18({arch:spans[0],sun:-1.87},9.75,'LandingGrid')
saveSet(resolve(root,'diveproof.json'),JSON.stringify(archProof,null,2))
const downTimes=[0,.93,1.61,2.37,3.26,3.87,4.72,5.11,5.55,5.97,6.31,6.62,6.86,7.12,7.37,7.69,8.05,8.46,8.93,9.34,9.79,10.19,10.59,11.04,11.56,12.24,13]
plan('dive',downTimes.map(t=>[t.toFixed(2)+' s',{...plunge,action:4},t]),'908x510')
plan('spans',spans.flatMap(arch=>[5.42,6.09,6.67,7.32,8.2,10.28].map(t=>[t.toFixed(2)+' s   /   '+Math.round(15.75*(1+Math.sin(arch))/Math.cos(arch)*10)/10+' m',{...plunge,...headOn,arch,yaw:-.038,height:56,pan:-.39,rise:-.06,sun:-.055,channel:1},t])),'664x472')
plan('pierce',[6.34,6.78,7.08,7.39,7.81,8.34,8.76].flatMap(t=>[[-2.45,.217],[-1.16,.062],[-.38,-.014]].map(([yaw,elevation])=>[t.toFixed(2)+' s   /   '+Math.round(57.3*yaw)+' deg',{...plunge,closeup:2,height:33,rise:.232,pan:0,yaw,elevation,sun:-.368,altitude:.274},t])),'864x498')
plan('recoil',[.43,.7,1,1.23,1.43].flatMap(kick=>[7.24,7.83,8.42,9.01].map(t=>['Kick '+kick+'    /    '+t.toFixed(2)+' s',{...plunge,kick,closeup:2,height:43,rise:.18,pan:.195,yaw:-.315,elevation:.074,sun:.57},t])),'822x470')
plan('wake',[6.62,7.29,7.96,8.63,9.30,9.97,10.64,11.31,11.98,12.65].flatMap(t=>[[-.25,.091],[.184,.782],[.47,1.424]].map(([yaw,elevation])=>[t.toFixed(2)+' s   /   '+Math.round(57.3*elevation)+' deg',{...plunge,...headOn,elevation,yaw,pan:-.419,rise:elevation>.5?-.04:-.112,sun:.66,altitude:.27,height:54},t])),'796x480')
plan('choice',[4.48,5.44,6.4,7.36,8.32,9.28,10.24,11.2,12.16,13].flatMap(t=>[1,3].map(action=>[(action===1?'Feed':'Dive')+'    /    '+t.toFixed(2)+' s',{...plunge,action,...headOn,pan:-.286,height:69,rise:.031,sun:.17,elevation:.166},t])),'1088x612')

const pressureproof=[]
for(const [run,settings] of [{heave:0},{heave:3.8},{heave:6.8},{heave:3.8,action:1},{heave:6.8,action:0},{heave:3.8,yaw:-1.03,sun:.67}].entries()){
  for(const dump of ['Sections','Pressure','ForcedGrid','LandingGrid','SandPatch']){
    pressureproof.push({id:'p'+run+'-'+dump,label:dump,t:9.7,live:{...plunge,...headOn,...settings},size:'368x220',dump})
  }
}
saveSet(resolve(root,'pressureproof.json'),JSON.stringify(pressureproof,null,2))
const lastBank={...plunge,...headOn,pan:-.454,rise:-.285,sun:-.62,altitude:.198,dust:.48,kick:.796}
const bankTimes=[8.18,9.02,9.97,10.53,11.13,11.67,12.49]
plan('shoal',bankTimes.flatMap(t=>[0,2.1,3.8,6.5].map(heave=>[t.toFixed(2)+' s   /   Pressure '+heave,{...lastBank,heave},t])),'832x486')
plan('rimwake',bankTimes.flatMap(t=>[0,3.8,6.5].map(heave=>[t.toFixed(2)+' s   /   Pressure '+heave,{...lastBank,yaw:-.212,height:29,pan:-.797,rise:-.51,elevation:.431,heave,sun:.34,altitude:.232},t])),'938x478')
plan('afterimage',[9.56,10.37,10.87,11.42,12,13].flatMap(t=>[0,3.8,6.8].map(heave=>[t.toFixed(2)+' s   /   Pressure '+heave,{...lastBank,yaw:.01,height:40,pan:-.538,rise:-.15,elevation:1.494,heave,channel:18,altitude:.36,sun:.88},t])),'962x536')
plan('relief19',spans.flatMap(arch=>[9.69,10.19,10.69,11.19,11.69,13].map(t=>[t.toFixed(2)+' s   /   '+Math.round(15.75*(1+Math.sin(arch))/Math.cos(arch)*10)/10+' m',{...lastBank,yaw:.302,height:32,pan:-.57,rise:-.43,elevation:.369,arch,heave:5.4,altitude:.23,sun:.42},t])),'710x482')
plan('reliefmap',[7.54,8.39,9.46,10.16,10.71,11.23,11.65,12.35,13].flatMap(t=>[0,3.8,6.8].map(heave=>[t.toFixed(2)+' s   /   Pressure '+heave,{...lastBank,yaw:.0,height:43,pan:-.5,rise:-.116,elevation:1.54,heave,channel:19},t])),'762x426')

const crest20={...lastBank,yaw:-.289,elevation:.267,pan:.337,closeup:2,height:19,rise:.13,dust:.739,grain:.364,
  sun:-.031,altitude:.318,heave:3.8,shutter:.018,kick:.767,ejecta:1.34,grain_depth:2.61}
const pourTimes=[8.45,9.36,9.92,10.43,10.86,11.3,11.74,12.18]
const pressureCamera={...lastBank,yaw:.082,elevation:.498,pan:-.659,closeup:0,height:31.6,rise:-.384,dust:.68,sun:.48,altitude:.214,kick:.66}
plan('saltation',pourTimes.flatMap(t=>[0,1,2.72].map(saltation=>[t.toFixed(2)+' s   /   Hop '+saltation,{...crest20,saltation},t])),'904x508')
plan('avalanches',pourTimes.flatMap(t=>[0,1,2.72].map(saltation=>[t.toFixed(2)+' s   /   Hop '+saltation,{...pressureCamera,saltation},t])),'862x485')
plan('drifts',pourTimes.flatMap(t=>[0,2,4,5].map(cloud_view=>[t.toFixed(2)+' s   /   '+['Print','','Dust','','Solid grains','Distance'][cloud_view],{...pressureCamera,yaw:-.048,elevation:.94,rise:-.121,height:38,pan:-.562,cloud_view,saltation:2.18},t])),'774x436')
plan('nearbank',[[1.61,.24],[-.51,.25],[-.19,.62],[.574,.184],[.12,1.42]].flatMap(([yaw,elevation])=>[10.25,10.81,11.24,11.63].map(t=>[Math.round(57.3*yaw)+' deg   /   '+t.toFixed(2)+' s',{...crest20,closeup:0,yaw,elevation,height:22,pan:(-21.75*Math.cos(yaw)+4.9*Math.sin(yaw))/22,rise:Math.max(-.96,(-14*Math.cos(elevation)+Math.sin(elevation)*(21.75*Math.sin(yaw)+4.9*Math.cos(yaw)))/22),saltation:2.21,heave:4.27,sun:-.38,altitude:.291},t])),'808x466')
const saltproof=[]
for(const [i,[name,t,saltation,more]] of [
 ['Pressure',10.58,1],['SandPatch',10.58,1],['SandPatch',9.36,0],
 ['AirGrains',10.58,1],['AirGrains',10.562,1],['AirGrains',10.58,0],['AirGrains',10.58,1,{yaw:.84,sun:1.71}],
 ['DustDensity',10.58,0],['DustDensity',10.58,1],['DustDensity',10.58,2],
 ...[5.48,7.64,8.47,9.54,10.94,11.48,12.15].map(t=>['AirGrains',t,1]),
 ['AirGrains',10.58,1,{action:1}]
].entries())saltproof.push({id:'s'+String(i).padStart(2,'0'),label:name,size:'418x244',t,dump:name,live:{...crest20,saltation,...more}})
saveSet(resolve(root,'saltproof.json'),JSON.stringify(saltproof,null,2))

const distance21={...highLip,exchange:.418,foredune:1,horizon:1.08,dune_shift:0,clarity_m:65,sun:.337,altitude:.501,grain:.596}
const horizonCam={...distance21,action:1,yaw:.014,elevation:-.046,pan:-.094,rise:-.038,height:46,dust:1.03}
plan('ridge',[-.061,-.094,-.112,-.137,-.16].flatMap(elevation=>[0,.76,1.035,1.29].map(foredune=>[Math.round(57.296*elevation*10)/10+' deg   /   Dune '+foredune,{...distance21,elevation,foredune}])),'762x824')
plan('gap',[.83,1.047,1.19,1.335].flatMap(foredune=>[-11,-5,0,4.8,11.1].map(dune_shift=>['Height '+foredune+'   /   Shift '+dune_shift+' m',{...distance21,foredune,dune_shift,elevation:-.124}])),'692x752')
plan('country',[0,.6,.99,1.24,1.5].flatMap(horizon=>[-1.714,-.82,.2,1.12].map(sun=>['Distant '+horizon+'   /   '+Math.round(sun*57.296)+' deg',{...horizonCam,horizon,sun,altitude:.205,clarity_m:87.5},0])),'870x464')
plan('terrainlight',[.196,.29,.386,.51,.71].flatMap(altitude=>[-.57,-.159,.344,.782].map(sun=>[Math.round(altitude*57.296)+' up   /   '+Math.round(57.296*sun)+' deg',{...distance21,sun,altitude,foredune:1.08,dune_shift:1.7,elevation:-.139,clarity_m:77.8}])),'714x764')
plan('crossing',[.37,1.28,1.86,2.34,2.89,3.56,4.18,4.79].flatMap(t=>[-.159,-.112,-.048].map(elevation=>[t.toFixed(2)+' s   /   '+Math.round(57.296*elevation)+' deg',{...distance21,...plunge,elevation,height:64,pan:-.071,rise:.129,sun:.28,foredune:1.078,clarity_m:62.5},t])),'896x490')
const terrainProof=[]
for(const [i,[dump,extra]] of [
  ['Shell',{}],['Shell',{foredune:0,horizon:0}],['Shell',{elevation:-.15}],['SandPatch',{}],
  ['SandPatch',{foredune:0,horizon:0}],['LandingGrid',{foredune:0,horizon:0}],['LandingGrid',{}],
  ['Shell',{foredune:1.53,horizon:1.47,dune_shift:-5}]
].entries())terrainProof.push({id:'ground'+i,label:dump,t:3.14,live:{...distance21,action:3,...extra},size:'412x446',dump})
saveSet(resolve(root,'countryproof.json'),JSON.stringify(terrainProof,null,2))

const wind22={...distance21,dune_ribs:1,blowing_sand:.91,foredune:1.031,dune_shift:2.8,clarity_m:57.3,elevation:-.138,sun:.236,altitude:.463}
const low22={...wind22,action:1,dust:.94,pan:-.49,rise:-.377,height:30,elevation:.006,yaw:-.019}
const bankSun=[[-.37,.22],[.126,.35],[.41,.48],[.71,.24],[1.04,.483]]
plan('dunegrain',bankSun.flatMap(([sun,altitude])=>[0,.54,1,1.45].map(dune_ribs=>[Math.round(57*sun)+' deg   /   Ribs '+dune_ribs,{...low22,sun,altitude,dune_ribs,blowing_sand:0},.47])),'866x464')
plan('saltwind',bankSun.flatMap(([sun,altitude])=>[0,.63,1.42,2.62].map(blowing_sand=>[Math.round(57*sun)+' deg   /   Haze '+blowing_sand,{...low22,sun,altitude,blowing_sand},.47])),'866x464')
plan('slipface',[-.147,-.119,-.063,.045].flatMap(sun=>[0,.41,.82,1.31].map(dune_ribs=>['Sun '+Math.round(57*sun)+'   /   Relief '+dune_ribs,{...wind22,sun,dune_ribs,blowing_sand:dune_ribs*.86,dune_shift:2.15,altitude:.565}])),'768x830')
plan('warmbank',[[.082,.33],[.193,.508],[.314,.727],[.477,.253],[.682,.46]].flatMap(([sun,altitude])=>[0,.71,1.24,2.5].map(blowing_sand=>[Math.round(57*sun)+' deg   /   Haze '+blowing_sand,{...wind22,blowing_sand,sun,altitude}])),'738x806')
plan('windlift',[0,.72,1.48,1.91,2.32,2.77,3.38].flatMap(t=>[-3.65,-1.316,1.649].map(wind_x=>[t.toFixed(2)+' s   /   '+wind_x+' m/s',{...wind22,action:1,blowing_sand:1.25,wind_x,wind_z:.546,pan:-.12,rise:.131,height:60,elevation:-.141,altitude:.415,sway:.76,bank:.094},t])),'852x474')
const windproof=[]
for(const camera of [wind22,low22]){
 for(const [blowing_sand,extra] of [[0,{}],[.46,{}],[1.84,{}],[.46,{foredune:0}],[.46,{}],[.46,{wind_x:4.85}]]){
    const id=windproof.length
    windproof.push({id:'air'+id,ext:'.png',label:'Dune attenuation '+id,t:.426,size:'780x510',live:{...camera,blowing_sand,cloud_view:7,diffusion:0,grain:0,...extra}})
 }
}
saveSet(resolve(root,'windproof.json'),JSON.stringify(windproof,null,2))

const rise23={...wind22,sun:.314,altitude:.727,blowing_sand:.71,rise:.082}
const bevel23={...rise23,beak:1,turn_in:.681,haunch:.47,annuli:.829,shoulder:.844}
const shapes23=[
 ['Round',rise23],
 ['Bevel',{...rise23,beak:1}],
 ['Turned',bevel23],
 ['Blade',{...bevel23,beak:1.316,turn_in:.42,annuli:.94,haunch:.22,roll:-2.132,notch:.93,lip_roll:.214,reach:10.59}],
 ['Barrel',{...bevel23,haunch:1.14,crown:-.649,turn_in:1.12,roll:-2.212,notch:.581,beak:.637}],
 ['Barb',{...bevel23,haunch:.731,turn_in:-.32,reach:9.773,beak:1.136,roll:-2.065,annuli:.463,bias:.48,shoulder:.78}],
 ['Rill',{...bevel23,haunch:.821,turn_in:.284,saddle:.153,beak:.81,annuli:.955,notch:.84,roll:-2.21,spacing:1.43,bank:.168,pitch:.313,lean:1.096,crown:-.528}]
]
const views23=[['Through',{yaw:-.73,elevation:.69}],['Edge',{yaw:-.22,elevation:.126}],['Skirt',{yaw:.39,elevation:-.16}],['Reverse',{yaw:-1.79,elevation:.07}]]
plan('beaks',shapes23.flatMap(([title,live])=>views23.map(([view,c])=>[title+'  /  '+view,{...live,channel:1,pan:0,rise:.05,height:35,sun:-.282,closeup:1,...c}])),'674x612')
plan('annuli',[0,.39,.74,1].flatMap(annuli=>[0,.37,.8,1.285].map(lamellae=>['Arc '+annuli+'    /    Shift '+lamellae,{...bevel23,annuli,lamellae,closeup:0,pan:.387,rise:.469,yaw:.49,height:17.68,elevation:.178,sun:.37,altitude:.272}])),'752x714')
plan('haunch',[-.77,-.25,.26,.77,1.27].flatMap(haunch=>[.66,.824,1,1.186].map(shoulder=>['Barrel '+haunch+'   /   Root '+shoulder,{...bevel23,shoulder,haunch,height:59.3,pan:-.079,rise:.075,channel:18,sun:.024,altitude:.567}])),'716x772')
plan('bevels',[0,.31,.68,.99,1.31].flatMap(beak=>[-.55,0,.64,1.26].map(turn_in=>['Length '+beak+'   /   Turn '+turn_in,{...bevel23,turn_in,beak,closeup:1,pan:0,rise:.082,height:33,yaw:-.122,elevation:.009,sun:.081,altitude:.588}])),'760x640')
plan('carving',shapes23.flatMap(([title,p])=>[[-.031,.44],[.318,.714],[.69,.367]].map(([sun,altitude])=>[title+'    /    '+Math.round(57*sun)+' deg',{...p,sun,altitude}])),'846x914')
plan('headturn',shapes23.flatMap(([title,p])=>[2.47,3.57,6.29,7.37,8.46,10.584].map(t=>[title+'  /  '+t.toFixed(2)+' s',{...p,action:1,sway:.842,closeup:1,height:36,pan:0,rise:.018,yaw:-.16-1.2*Math.min(1,Math.max(0,(t-4.64)/2.72)),elevation:.15,sun:-.22,altitude:.521,foredune:0,blowing_sand:0},t])),'670x422')
reads('cutproof',[0,3.57,7.64,8.54,11.07].flatMap(t=>shapes23.map(([name,p])=>[name,{...p,action:t===0?0:1,channel:1,sway:.842,grain:0,dust:0},t])),'Shell','370x380')

const head24={...shapes23[3][1],beak:.955,turn_in:.438,annuli:.88,haunch:.346,reach:10.317,roll:-2.157,
  weathering:.392,bias:.373,lip_roll:.36,plating:.077,sun:.228,altitude:.547,amber:1.41}
const flex24={...head24,action:1,sway:.842,inertia:1,spring_hz:.84,damping:.58,bank:.118,foredune:0,blowing_sand:0,
   grain:.398,ejecta:.871,grain_depth:2.24,dust:.734,exchange:.548,shutter:.0151}
const flexCamera={closeup:1,height:37,pan:0,rise:.061,yaw:-.233,elevation:.123}
const flexProof=[]
function record24(dump,t,p={}){
  flexProof.push({id:'flex'+String(flexProof.length).padStart(2,'0'),label:dump,size:'410x282',dump,t,live:{...flex24,...flexCamera,...p}})
}
for(const [spring_hz,damping,action] of [[.84,.58,1],[.84,1,1],[.67,1.32,1],[.84,.58,3],[1.18,.24,1]]){
  for(const dump of ['SpringTargets','SpringLag'])record24(dump,2.947,{spring_hz,damping,action})
}
record24('SpringLag',8.388,{yaw:.84,sun:-2.3})
record24('SpringTargets',9.33)
record24('Shell',3.46)
record24('Shell',3.46,{inertia:0})
record24('Shell',6.48)
record24('Shell',3.46,{yaw:1.21,dust:0})
record24('Shell',3.46,{action:3})
record24('Flights',8.4)
record24('Flights',8.4,{inertia:0})
record24('Flights',3.4)
record24('ContactLog',8.4)
record24('ContactLog',8.4,{inertia:0})
saveSet(resolve(root,'flexproof.json'),JSON.stringify(flexProof,null,2))
const escapes=[['Fixed',{inertia:0}],['Heavy',{spring_hz:.491}],['Loaded',{}],['Light',{spring_hz:1.61}]]
plan('lag',[1.65,2.03,2.56,3.09,3.44,3.82,4.17,4.61].flatMap(t=>escapes.map(([label,setting])=>[t.toFixed(2)+' s   /   '+label,{...flex24,...flexCamera,...setting,channel:1,sun:-.41,altitude:.674},t])),'732x510')
plan('damping',[.22,.37,.58,1,1.42].flatMap(damping=>[2.26,3.43,3.87,5.41,6.784].map(t=>['Damping '+damping+'    /    '+t.toFixed(2)+' s',{...flex24,...flexCamera,damping,altitude:.493,sun:-.22,yaw:-.21-1.21*Math.max(0,(t-4.54)/2.28)},t])),'702x426')
plan('slack',[5.19,5.67,6.17,6.49,6.86,7.22,7.75,8.54].flatMap(t=>escapes.map(([label,setting])=>[t.toFixed(2)+' s   /   '+label,{...flex24,...flexCamera,...setting,channel:18,altitude:.645,sun:.283,yaw:-.78-.88*Math.min(1,Math.max(0,(t-5.)/2.21)),elevation:.168},t])),'754x456')
plan('settling',[2.07,2.78,3.32,3.72,5.14,6.31,7.41,8.28].flatMap(t=>[0,.92,1.861].map(inertia=>[t.toFixed(2)+' s   /   Response '+inertia,{...flex24,...flexCamera,inertia,sun:.22,altitude:.61,yaw:.15-1.519*Math.min(1,Math.max(0,(t-4.66)/2.15)),height:31.8,elevation:.128,pan:-.035},t])),'862x504')
plan('closure',[4.74,5.13,5.49,5.95,6.43,6.81,7.13].flatMap(t=>[0,.96,1.785].map(inertia=>[t.toFixed(2)+' s   /   Response '+inertia,{...flex24,...flexCamera,action:3,inertia,yaw:-1.11-.752*Math.min(1,Math.max(0,(t-4.66)/2.15)),elevation:.171,altitude:.364,sun:-.489,height:38.8},t])),'846x506')
const recheck23=JSON.parse(readFileSync(resolve(root,'cutproof.json')))
saveSet(resolve(root,'wornproof.json'),JSON.stringify(recheck23,null,2))
const rays25=[
  ['Crest',{...head24,height:53,rise:.123},0],
  ['Gullet',{...flex24,yaw:-.51,elevation:.28,closeup:1,rise:0,pan:-.02,height:19,sand:0},3.66],
  ['Inner edge',{...flex24,yaw:-.06,elevation:-.076,closeup:1,rise:.124,pan:-.029,height:23},3.65],
  ['First contact',{...flex24,yaw:-1.54,elevation:.15,closeup:1,rise:.021,pan:0,height:33},7.24],
  ['Feeding',{...flex24,yaw:-.36,elevation:.06,closeup:1,rise:.135,pan:0,height:36},8.56],
  ['The crossing',{...flex24,action:3,yaw:.35,elevation:.23,closeup:0,rise:-.163,pan:-.46,height:54},7.34],
  ['Last ring',{...flex24,action:3,yaw:.11,elevation:.07,closeup:0,rise:-.366,pan:-.44,height:41},9.36]
]
plan('witness',rays25.flatMap(([name,p,t])=>[18,20,22,21].map(channel=>[name+'   /   '+({18:'Clay',20:'Ray',21:'Difference',22:'Sun'})[channel],{...p,channel:channel===18&&p.sand===0?1:channel},t])),'512x288')
const meshproof=[]
for(const i of [0,1,5]){
  const [name,p,t]=rays25[i]
  for(const dump of ['Shell','QuadBvh','ProbeHits']){
    meshproof.push({id:'mesh'+String(meshproof.length).padStart(2,'0'),size:'512x288',dump,t,label:name,live:{...p,channel:20}})
  }
}
meshproof.push({id:'mesh09',size:'512x288',dump:'ProbeHits',t:0,label:'Reseek',live:{...rays25[0][1],channel:20}})
saveSet(resolve(root,'meshproof.json'),JSON.stringify(meshproof,null,2))
const slope25=[
  ['Current',{}],['No abrasion',{weathering:0}],['No plates',{plating:0,lamellae:0}],
  ['Shallow',{relief:.176,lamellae:.18}],['Early relief',{relief:.082,lamellae:0,plating:0}],
  ['No steps',{relief:0,plating:0,lamellae:0}],['Smooth',{weathering:0,relief:0,plating:0,lamellae:0}],
  ['Full plate',{lamellae:1,annuli:1}]
]
plan('meridian',slope25.flatMap(([label,p])=>[0,3,5,20,22].map(channel=>[label+'    /   '+({0:'Print',3:'Normal',5:'Visible',20:'Ray',22:'Sun'})[channel],{...head24,...p,height:27.4,rise:.328,pan:.015,channel}])),'512x288')
const ember26={...head24,weathering:.092,transport:1,sun_disc:.112,rays:8,return_gain:.43,absorption:.876}
const flame26={...ember26,height:27.47,rise:.429,pan:-.142}
const still26=[
  ['Bend',ember26],['Tongue',flame26],
  ['Gullet',{...flame26,closeup:1,yaw:-.654,elevation:.34,rise:-.02,pan:.03,height:29.7}],
  ['Underneath',{...flame26,closeup:1,yaw:-.018,elevation:.026,rise:.06,pan:.012,height:16.4}],
  ['Turn',{...flex24,weathering:.085,transport:1,rays:8,sun_disc:.112,return_gain:.43,...flexCamera,sun:-.422,altitude:.74},5.621],
  ['Bite',{...rays25[3][1],weathering:.085,transport:1,rays:8,sun_disc:.112,return_gain:.43,sun:-.83,altitude:.29},7.421]
]
const orders26=[
 ['Control',{transport:0}],['Half',{transport:.55}],['Traced',{}],['Full return',{return_gain:1}]
]
plan('reflection',still26.flatMap(([label,p,t])=>orders26.map(([name,m])=>[label+'   /   '+name,{...p,...m},t])),'812x868')
plan('energy',still26.slice(0,4).flatMap(([label,p,t])=>[23,24,25,26,27,28,29,30].map(channel=>[label+'   /   '+['Sun','Sky','Dune','Surface','Second','Through','Escape','Path'][channel-23],{...p,channel},t])),'632x698')
plan('penumbra',[.005,.065,.15,.238,.38].flatMap(sun_disc=>[.24,.47,.83,1.36].map(return_gain=>['Sun '+(57.296*sun_disc).toFixed(1)+' deg   /   Return '+return_gain,{...ember26,sun_disc,return_gain,rays:12}])),'728x798')
plan('tint',[.33,.53,.87,1.36,2.16].flatMap(absorption=>[-.164,.21,.45,.782].map(sun=>['Absorb '+absorption+'   /   Sun '+Math.round(57.296*sun),{...flame26,absorption,sun,rays:12}])),'716x682')
const dayTests=[
  ['VertexLamps',{}],['MeshFirst',{}],['MeshSecond',{}],['Through',{}],
  ['Through',{absorption:.42}],['Through',{absorption:1.48}],
  ['SurfaceMap',{}],['SurfaceMap',{yaw:-1.46,pan:.3,rise:.35,height:48,exposure:1}],
  ['MeshFirst',{sand:0}],['MeshSecond',{bounces:1}],
  ['VertexLamps',{sun_disc:0}],['SurfaceMap',{}],
]
saveSet(resolve(root,'dayproof.json'),JSON.stringify(dayTests.map(([dump,p],i)=>({
 id:'day'+String(i).padStart(2,'0'),dump,t:0,label:dump,live:{...ember26,...p},size:'384x416'
})),null,2))
const soft27={...ember26,weathering:.458,neck_wear:.082,return_gain:.251,scatter_m:1.35,blush:1.35,amber:1.51,transport:.86,absorption:.85}
const core27={...soft27,height:29.8,rise:.489,pan:-.083,elevation:-.081,yaw:-.108}
const tissue27=[
 ['Crest',soft27,0],
 ['Rest',{...soft27,closeup:1,height:32,pan:0,rise:.079,yaw:-.31,elevation:.15,jaw:.36},0],
 ['Moving',{...flex24,...flexCamera,neck_wear:.082,return_gain:.251,transport:.86,blush:1.35},3.673],
 ['Contact',{...rays25[3][1],neck_wear:.082,return_gain:.251,transport:.86,blush:1.35,sun:-.66},7.55]]
const spreadTests=[]
for(const [label,live,t] of tissue27){
 for(const dump of ['SheetPoints','SheetRim','SheetBlur'])spreadTests.push({label,live,dump,t})
}
for(const [label,p] of [['Identity',{scatter_m:0}],['Reseek',{yaw:.913}],['Wide',{scatter_m:3.4}]]){
 spreadTests.push({label,live:{...soft27,...p},dump:'SheetBlur',t:0})
}
for(const neck_wear of [1,0,1])spreadTests.push({label:'Wear',live:{...tissue27[2][1],neck_wear,transport:0,blush:0},dump:'Flights',t:3.29})
saveSet(resolve(root,'sheetproof.json'),JSON.stringify(spreadTests.map((p,i)=>({
  id:'sheet'+String(i).padStart(2,'0'),size:'352x328',...p
})),null,2))
plan('blush',[0,.53,1.15,1.94,3.11].flatMap(scatter_m=>[0,.67,1.25,2.09,3.37].map(blush=>[scatter_m+' m   /   Blush '+blush,{...soft27,scatter_m,blush}])),'732x801')
plan('spill',[[0,.047],[.55,.18],[1.21,.228],[1.77,.354],[2.28,.512],[3.14,.686]].flatMap(([scatter_m,sun])=>[31,32,33,0].map(channel=>[scatter_m+' m   /   '+({0:'Print',31:'Source',32:'Spread',33:'Released'})[channel],{...core27,sun,channel,scatter_m,blush:1.92}])),'742x638')
plan('headlight',[-.11,.082,.277,.402,.568,.793].flatMap(sun=>[.374,.51,.653,.816,.974].map(altitude=>[Math.round(57.296*sun)+' deg  /  '+Math.round(57.296*altitude)+' deg',{...soft27,sun,altitude,blush:2,scatter_m:1.16}])),'748x814')
plan('shoulder',[0,.159,.364,.686,1].flatMap(neck_wear=>[0,.31,.618,.918].map(weathering=>['Axial '+neck_wear+'   /   Edge '+weathering,{...soft27,neck_wear,weathering,blush:1.88,height:49.71,rise:.158}])),'720x756')
plan('redturn',[2.29,2.961,3.42,4.28,5.36,6.315,7.485].flatMap(t=>[.11,1,2.02].map(blush=>[t.toFixed(2)+' s   /   Blush '+blush,{...tissue27[2][1],blush,scatter_m:1.12,sun:.032,altitude:.646,rise:.041,elevation:.126,pan:-.082,height:36.11,yaw:-.03-1.38*Math.min(1,Math.max(0,(t-4.56)/2.7))},t])),'786x450')
const seal28={...soft27,scatter_m:1.141,blush:1.72,teeth:.742,tooth_tip:.812,enamel:.47,row_depth:2.74,sun:.313,altitude:.601}
const rim28={...seal28,...details[1][1],sun:-1.454,height:17.43,pan:.13,rise:.076}
const facing28={...seal28,closeup:1,yaw:-.548,elevation:.518,rise:.042,pan:0,height:29.17}
const wear28=[['Original',{row_depth:-1}],['Flush',{row_depth:0}],['Sheltered',{row_depth:1.54}],['Set back',{row_depth:2.74}],['Root',{row_depth:4.16}]]
const teeth28=[
 ['Whole',seal28,0],['Front',facing28,0],['Lower',rim28,0],
 ['Turn',{...tissue27[2][1],row_depth:seal28.row_depth,tooth_tip:seal28.tooth_tip,teeth:seal28.teeth},4.792],
 ['Fold',{...tissue27[3][1],row_depth:seal28.row_depth,tooth_tip:seal28.tooth_tip,teeth:seal28.teeth,action:3},6.25],
 ['Feeding',{...tissue27[3][1],row_depth:seal28.row_depth,tooth_tip:seal28.tooth_tip,teeth:seal28.teeth},7.69]]
plan('replacements',teeth28.flatMap(([label,p,t])=>wear28.map(([name,m])=>[label+'   /   '+name,{...p,...m},t])),'778x711')
plan('rows',teeth28.flatMap(([label,p,t])=>wear28.map(([name,m])=>[label+'   /   '+name,{...p,...m,channel:34,transport:0},t])),'764x672')
plan('dentine',[.27,.51,.726,.866,.945].flatMap(tooth_tip=>[.42,.74,1.3,1.82].map(teeth=>['Width '+tooth_tip+'   /   Lift '+teeth,{...rim28,tooth_tip,teeth,row_depth:1.56,enamel:.73,altitude:1.03,sun:-2.42}])),'784x618')
plan('bedded',[0,.27,.58,.824,1].flatMap(enamel=>[seal28,core27,facing28,rim28].map((p,i)=>['Enamel '+enamel+'    /    '+['Bend','Detail','Open','Rake'][i],{...p,blush:1.74,tooth_tip:.79,teeth:.84,row_depth:1.87,enamel}])),'726x772')
const biteStudy=[]
for(const [label,p,t] of teeth28){
 for(const [name,m] of wear28){
   const view={...p,...m,channel:34,transport:0}
   biteStudy.push({label:label+' / '+name,live:view,t,ext:'.png',size:'916x850',...(name==='Set back'?{dump:'Shell'}:{})})
 }
}
for(const row_depth of [2.74,.74,2.74]){
 biteStudy.push({label:'Rebuild contact',live:{...teeth28[5][1],row_depth,transport:0},t:7.69,size:'352x318',dump:'ContactLog'})
}
saveSet(resolve(root,'toothproof.json'),JSON.stringify(biteStudy.map((v,i)=>({id:'tooth'+String(i).padStart(2,'0'),...v})),null,2))
// A deeper reach puts the first row into the undisturbed edge of the
// vent. At short reach the deeper seat stays clear of the bank.
const trial28=[]
for(const [row_depth,dump] of [[2.74,'ContactLog'],[.37,'FlightStamp'],[.37,'ContactLog'],[.37,'FlightStamp'],[2.74,'FlightStamp'],[2.74,'ContactLog']]){
 trial28.push({id:'deep'+trial28.length,size:'328x290',t:7.69,live:{...teeth28[5][1],row_depth,transport:0,reach:15.8,bias:.51},label:dump,dump})
}
saveSet(resolve(root,'socketproof.json'),JSON.stringify(trial28,null,2))
const pin29={...seal28,pan:0,rise:0,yaw:.051,elevation:.162,closeup:0,focal_mm:42,grain:.266,blowing_sand:0,transport:1}
const pockets29=[
 ['Crown',{mount:2,mark_x:4.26,mark_y:5.28,mark_z:34,sun:-.64,altitude:1.08}],
 ['Edge',{mount:1,mark_x:159.62,mark_y:407.25,sun:.18,altitude:.632}],
 ['Velvet',{mount:1,mark_x:156.45,mark_y:439.3,sun:.25,altitude:.571}],
 ['Saddle',{mount:1,mark_x:79.2,mark_y:411.43,sun:-.21,altitude:.727}],
 ['Hide',{mount:1,mark_x:7.2,mark_y:269.32,sun:-.67,altitude:.461}],
 ['Bank',{mount:3,mark_x:131.6,mark_y:169.2,sun:-.61,altitude:.392}]
]
function mounted29(name,entries,size){plan(name,entries.map(([label,p,t])=>[label,exterior29(p),t]),size)}
function exterior29(p){
 if(p.mount!==1||p.mark_y>=408)return p
 const angle=p.camera_roll||0
 return {...p,yaw:-p.yaw,elevation:-p.elevation,camera_roll:angle+Math.PI*(angle>0?-1:1)}
}
const optical29=[18,29,46.8,76,116]
plan('dolly',[-.22,-.063,.066,.238,.451].flatMap(yaw=>optical29.map(focal_mm=>[Math.round(yaw*57.3)+' deg   /   '+focal_mm+' mm',{...seal28,focal_mm,yaw,transport:.79,foredune:.847,height:59.8}])),'736x785')
mounted29('following',pockets29.flatMap(([label,p])=>[4.63,1.62,.48,.143,.036].map(height=>[label+'    /    '+Math.round(1000*height)+' mm',{...pin29,...p,height,focal_mm:32,dust:0}])),'752x504')
plan('mounted',[16,29,34,37,47,78].flatMap(mark_z=>[.64,1.37,2.75,5.43].map(height=>['Tooth '+(mark_z+1)+'   /   '+height+' m',{...pin29,...pockets29[0][1],mark_z,height,focal_mm:29,enamel:.61,exposure:.56,altitude:1.06,sun:-1.79,elevation:.246}])),'759x529')
mounted29('collar',[270.34,369.72,401.42,409.44,416.53,438.9].flatMap(mark_y=>[4.185,11.42,80.13,158.23].map(mark_x=>['Row '+mark_y.toFixed(1)+'   /   '+Math.round(1.5*mark_x)+' deg',{...pin29,mount:1,mark_x,mark_y,height:3.6,focal_mm:31,exposure:.28,sun:-.149,altitude:.853}])),'754x520')
mounted29('looking',[2.072,2.876,3.632,4.78,6.115,7.28,8.394].flatMap(t=>pockets29.slice(0,3).map(([label,p])=>[t.toFixed(2)+' s    /    '+label,{...pin29,...p,height:3.384,focal_mm:26,action:1,inertia:.942,sway:.91,bank:.118,exposure:.33,sun:-.363,altitude:.557},t])),'768x456')
const lensTest29=[
 ['Dry enamel',{...pockets29[0][1],height:.48,focal_mm:68,action:1,inertia:1,sway:.82},3.45],
 ['Left pupil',{...pockets29[0][1],height:.48,focal_mm:68,action:1,inertia:1,sway:.82,pupil_x:-.035},3.45],
 ['Right pupil',{...pockets29[0][1],height:.48,focal_mm:68,action:1,inertia:1,sway:.82,pupil_x:.035},3.45],
 ['Tip before crest',{...pockets29[1][1],height:.036,focal_mm:32,camera_roll:.65,action:1,inertia:1,sway:.82},2.61],
 ['Tip after crest',{...pockets29[1][1],height:.036,focal_mm:32,camera_roll:.65,action:1,inertia:1,sway:.82},4.36],
 ['Feeding',{...pockets29[0][1],height:.33,action:1,focal_mm:32,camera_roll:-1.211,inertia:1},7.58],
 ['Dune',{...pockets29[5][1],height:12.06,focal_mm:18,action:3,camera_roll:.39},7.24],
 ['World',{mount:4,mark_x:6,mark_y:18,mark_z:6,height:64,focal_mm:112}],
 ['Orbit',{mount:0,height:64,focal_mm:112}],
]
const lensproof=[]
for(const [label,p,t] of lensTest29){
 for(const dump of ['ViewFrame','Shell','ProbeHits']){
   lensproof.push({size:'511x287',t:t||0,label,dump,live:exterior29({...pin29,...p,channel:20,transport:0})})
 }
}
lensproof.push(lensproof[0])
saveSet(resolve(root,'lensproof.json'),JSON.stringify(lensproof.map((p,i)=>({id:'lens'+String(i).padStart(2,'0'),...p})),null,2))
// Solve for a physical eye height after the gate shift. Reusing a
// tilt at a lower shift put the whole camera below the front dune.
function level(p,metres){
 const {height,rise,focal_mm}=p,zoom=focal_mm/24
 const elevation=Math.asin((metres-18)/(height*Math.hypot(zoom,rise)))-Math.atan2(rise,zoom)
 if(!Number.isFinite(elevation)||p.closeup||p.mount||p.action===2||p.action===4)throw Error('Need a reachable orbit about the main vent')
 return {...p,elevation}
}
function level29(focal_mm,yaw,metres=14.5){
 return level({...seal28,transport:.79,foredune:.847,height:60.2,rise:.108,yaw,focal_mm,pan:-.046},metres)
}
plan('level',[-.22,-.063,.066,.238,.451].flatMap(yaw=>optical29.map(focal_mm=>[Math.round(yaw*57.3)+' deg    /    '+focal_mm+' mm',level29(focal_mm,yaw)])),'852x785')
plan('loweye',[8.95,11.61,14.5,19.02,24.76].flatMap(h=>[17,31,48,62].map(f=>[h+' m    /    '+f+' mm',level29(f,.046,h)])),'792x812')
mounted29('lipride',[2.072,2.59,2.876,3.23,3.632,4.78,5.33,5.833].flatMap(t=>[pockets29[1],pockets29[2],pockets29[3]].map(([label,p],i)=>[t.toFixed(2)+' s    /    '+label,{...pin29,...p,height:3.384,focal_mm:26,action:1,inertia:.942,sway:.91,bank:.118,exposure:.33,sun:-.363,altitude:.557,camera_roll:i===0?-1.3:.42},t])),'768x456')
const eyeLog=[]
for(const scene of ['level','loweye','lipride']){
 const entries=JSON.parse(readFileSync(resolve(root,scene+'.json')))
 for(const {id,live,t} of entries){
  const capture=dump=>eyeLog.push({id:'eye'+String(eyeLog.length).padStart(3,'0'),label:id,live:{...live,transport:0,channel:18},t,dump,size:'274x216'})
  if(scene==='lipride'&&id.endsWith('000')||scene==='level'&&id.endsWith('000')||scene==='lipride'&&eyeLog.at(-1)?.t!==t)capture('Shell')
  capture('ViewFrame')
 }
}
saveSet(resolve(root,'eyeproof.json'),JSON.stringify(eyeLog,null,2))

const lamps30={...pin29,transport:0,exchange:0,blush:0,dust:0,sand:0,grain:0,diffusion:0,exposure:0,strength:0,edition:0,cards:1,lamp_grid:3,yaw:.12,elevation:.149,focal_mm:38}
const marks30=[...pockets29.slice(0,5),['Corner',{mount:1,mark_x:11.42,mark_y:409.75}],['Seam',{mount:1,mark_x:239.9999,mark_y:317.88}]]
const names30=['Broad','Left rake','Right rake','Strip']
const near30=(p,h=1.18)=>({...lamps30,...p,height:h})
function four30(label,p,h){
 return names30.map((title,k)=>[label+'   /   '+title,{...near30(p,h),cards:1+k}])
}
plan('insidebox',marks30.flatMap(([label,p])=>four30(label,p,1.68)),'692x486')
plan('closebox',marks30.flatMap(([label,p])=>four30(label,p,.096)),'692x486')
plan('dampstrip',marks30.slice(0,6).flatMap(([label,p])=>[0,2,3,4,36,37].map((channel,k)=>[label+'   /   '+['Beauty','Pigment','Normal','Rough','Diffuse','Gloss'][k],{...near30(p,.348),channel,cards:4}])),'657x439')
plan('raking',[.444,1.47,2.21,3.84,5.12].flatMap(height=>[0,1,2,3,5].map(lamp_grid=>[height+' m    /    '+[0,1,2,3,4,6][lamp_grid]+' per side',{...near30(marks30[0][1],height),cards:2,lamp_grid,yaw:-.213}])),'588x422')
plan('boxturn',Array.from({length:9},(_,i)=>Math.PI*(i/4-1)).flatMap(lamp_turn=>[0,1,3].map(k=>[marks30[k][0]+'   /   '+Math.round(180*lamp_turn/Math.PI)+' deg',{...near30(marks30[k][1],.697),lamp_turn,cards:4}])),'598x375')
const light30=[]
for(const k of [0,2,4]) {
 const [label,p]=marks30[k]
 const rig=near30(p,k===0?2.576:.225)
 for(const cards of [2,3])for(const channel of [2,3,4,38])light30.push([label,{...rig,cards,channel}])
 for(const channel of [36,37,38])light30.push([label,{...rig,cards:4,channel}])
 for(const lamp_grid of [0,3,5])light30.push([label,{...rig,cards:2,lamp_grid,channel:38}])
}
saveSet(resolve(root,'boxproof.json'),JSON.stringify(light30.map(([label,live],i)=>({id:'l'+String(i).padStart(2,'0'),label,live,size:'512x328',ext:'.png'})),null,2))
reads('rollproof',Array.from({length:33},(_,i)=>['Step '+i,{...pin29,mount:1,mark_x:159.62,mark_y:407+i/16,height:1.3,channel:2,transport:0},0]),'ViewFrame','184x126')

const tension31=[marks30[0],marks30[1],marks30[2],marks30[3],['Near seam',{mount:1,mark_x:239.412,mark_y:397.22}],['Far seam',{mount:1,mark_x:.61,mark_y:397.22}]]
const moments31=[2.592,3.72,4.832,6.116,7.63]
const carried31=(p,height)=>({...near30(p,height),action:1,inertia:.942,sway:.91,bank:.118,lamp_grid:0,yaw:.11,elevation:.183})
plan('labels',tension31.flatMap(([n,p])=>moments31.map(t=>[n+'  /  '+t.toFixed(2)+' s',{...carried31(p,.452),channel:41,cards:0},t])),'592x414')
plan('phase',tension31.slice(0,4).flatMap(([n,p])=>moments31.map(t=>[n+'  /  '+t.toFixed(2)+' s',{...carried31(p,.079),channel:39,cards:0},t])),'542x372')
plan('abrasion',tension31.flatMap(([n,p])=>moments31.map(t=>[n+'  /  '+t.toFixed(2)+' s',{...carried31(p,.079),cards:2},t])),'612x402')
plan('friction',tension31.flatMap(([n,p])=>[.064,.232,.81,2.963].map(height=>[n+'  /  '+height+' m',{...near30(p,height),channel:43,cards:0}])),'656x462')
const path31=[]
for(const t of moments31){
 for(const [k,[label,p]] of tension31.entries()){
  const push=(channel,dump)=>path31.push({id:'rest'+String(path31.length).padStart(3,'0'),label,t,live:{...carried31(p,k===0?1.15:.0823),channel,cards:0},dump,size:'441x281',ext:'.png'})
  if(k===0)push(39,'Shell')
  push(39,'ViewFrame')
  push(40)
  push(42)
 }
}
saveSet(resolve(root,'restproof.json'),JSON.stringify(path31,null,2))

const enamel32=[['No mineral',{glaze:0,scour:0}],['Grown',{glaze:1,scour:0}],['Rubbed',{glaze:1,scour:.8}],['Worn',{glaze:1,scour:1.6}]]
const scales32=[96,480,1800]
plan('prisms',enamel32.flatMap(([label,p])=>scales32.map(width_mm=>[label+'    /    '+width_mm+' mm',{specimen:3,rig:1,flat:1,width_mm,enamel:.61,...p}])),'1200x720')
plan('burnish',enamel32.flatMap(([label,p])=>[0,1,2,3].map(channel=>[label+'   /   '+['Broad','Pigment','Normal','Spread'][channel],{specimen:3,rig:0,flat:0,width_mm:960,enamel:.61,channel,...p}])),'842x545')
const onPlate32=(p,width_mm)=>({...near30(marks30[0][1],.0006*width_mm),mark_y:5.98,cards:4,lamp_grid:3,enamel:.61,...p})
plan('strings',enamel32.flatMap(([label,p])=>scales32.map(width_mm=>[label+'    /    '+width_mm+' mm',onPlate32(p,width_mm)])),'1200x720')
plan('tarnish',[16,29,34,37,47,78].flatMap(mark_z=>enamel32.map(([label,p])=>['Plate '+(mark_z+1)+'    /    '+label,onPlate32({...p,mark_z,cards:2,yaw:.16,lamp_grid:5},1630)])),'715x429')
plan('split',[16,29,34,37,47,78].flatMap(mark_z=>[0,2,3,4,44].map((channel,k)=>['Plate '+(mark_z+1)+'    /    '+['Beauty','Tint','Normal','Spread','Wear'][k],onPlate32({glaze:1,scour:1.6,channel,mark_z,cards:1},1140)])),'638x412')
plan('polished',[seal28,facing28,rim28,{...seal28,closeup:1,yaw:-.623,elevation:.43,pan:.216,rise:.039,height:14.79},{...seal28,closeup:2,yaw:-.897,elevation:.13,height:22,action:1,pan:0,rise:.03}].flatMap((view,i)=>enamel32.map(([label,p])=>[['Bend','Front','Raking','Throat','Thirst'][i]+'   /   '+label,{...view,...p,enamel:.61},i===4?7.746:0])),'768x728')
const crownTest=[]
for(const [label,mark_y] of [['Root',2.65],['Edge',6.61]]){
 for(const p of [{glaze:1,scour:0},{glaze:1,scour:1.6}])for(const channel of [0,2,4,44])crownTest.push([label,onPlate32({...p,mark_y,channel},186)])
}
for(const p of [enamel32[0][1],enamel32[3][1]])for(const channel of [0,34])crownTest.push(['Portrait',{...seal28,...p,grain:0,diffusion:0,channel}])
saveSet(resolve(root,'ivoryproof.json'),JSON.stringify(crownTest.map(([label,live],i)=>({id:'coat'+String(i).padStart(2,'0'),live,label,t:0,size:'920x808',ext:'.png'})),null,2))

const velvet33={papillae:.91,veins:.786,creases:.863,saliva:.94}
const soft33={...velvet33,glaze:.652,scour:.97,enamel:.493}
const life33=[['Earlier surface',{}],['Relief',{papillae:.91,creases:.863}],['Veins',{...velvet33,saliva:0}],['Film',velvet33]]
const specimen33=(specimen,rig)=>life33.flatMap(([name,p])=>scales32.map(width_mm=>[name+'   /   '+width_mm+' mm',{...p,flat:1,width_mm,specimen,rig}]))
plan('alveoli',specimen33(1,1),'1200x720')
plan('crimp',specimen33(2,1),'1200x720')
plan('layers',[1,2,3].flatMap(specimen=>[0,.54,1,1.67].flatMap(f=>[0,1].map(rig=>[stock[specimen]+'   /   '+f+'   /   '+['Broad','Rake'][rig],{...soft33,width_mm:821,specimen,rig,scour:f,papillae:f,creases:f,glaze:Math.min(1,f),veins:f,saliva:f}]))),'672x378')
function plate33(id,cards){return life33.flatMap(([label,p])=>scales32.map(w=>[label+'   /   '+w+' mm',{...near30(marks30[id][1],.0006*w),cards,lamp_grid:2,...p}]))}
plan('swell',plate33(2,2),'1200x720')
plan('liquid',plate33(1,4),'1200x720')
plan('gum',[0,1,2,3,5].flatMap(k=>[0,2,3,4,45,46].map((channel,i)=>[marks30[k][0]+'   /   '+['Broad','Base','Normal','Spread','Glands','Film'][i],{...near30(marks30[k][1],k===0?.917:.158),...soft33,cards:1,channel}])),'696x440')
plan('vessels',[1,2,3,5].flatMap(k=>[0,.21,.63,1.03,1.73].map(veins=>[marks30[k][0]+'   /   '+veins,{...near30(marks30[k][1],.69),...soft33,cards:1,saliva:.44,veins}])),'683x446')
plan('moisture',[0,.39,.86,1.22,1.75].flatMap(saliva=>[1,2,3,5].map(k=>[marks30[k][0]+'   /   '+saliva,{...near30(marks30[k][1],.165),...soft33,cards:4,saliva}])),'717x409')
plan('curled',enamel32.flatMap(([label,p])=>scales32.map(width_mm=>[label+'    /    '+width_mm+' mm',onPlate32({...soft33,...p,enamel:.61},width_mm)])),'1200x720')
plan('rolled',[159.62,81.47,8.19,138.25,239.946].flatMap(mark_x=>[398.64,402.83,408,413.41,418.35].map(mark_y=>[Math.round(1.5*mark_x)+' deg   /   '+mark_y,{...near30({mount:1,mark_x,mark_y},.916),...soft33,cards:2,lamp_grid:4}])),'642x448')
plan('moistlight',[seal28,core27,rim28,facing28,{...pin29,...marks30[2][1],height:1.06,glaze:1,grain:0,diffusion:0},{...pin29,...marks30[3][1],height:.353,grain:0,diffusion:0}].flatMap((v,i)=>life33.map(([label,p])=>[['Portrait','Upper','Opening','Inside','Velvet','Saddle'][i]+'   /   '+label,{...v,...p,glaze:.652,scour:.97,enamel:.493}])),'762x715')
const relief33=[]
for(const k of [1,2,3]){
 const [label,p]=marks30[k]
 for(const saliva of [0,1.27])for(const channel of [0,2,4,37,45,46])relief33.push([label,{...near30(p,.124),...soft33,saliva,channel,cards:4}])
 for(const cards of [2,3])for(const channel of [0,2,3,4])relief33.push([label,{...near30(p,.124),...soft33,channel,cards}])
}
for(const height of [.0576,.288,1.08])for(const papillae of [0,1])relief33.push(['Lining',{...near30(marks30[2][1],height),...soft33,saliva:0,papillae,channel:3,cards:0}])
saveSet(resolve(root,'wetproof.json'),JSON.stringify(relief33.map(([label,live],i)=>({id:'wet'+String(i).padStart(2,'0'),live,label,t:0,size:i<60?'526x409':'1200x720',ext:'.png'})),null,2))

const mirror34={...soft33,transport:1,reflection:1,reflection_rays:9,exit_dye:.81}
const dawn34={...seal28,...mirror34}
function place34(index,height){
 const p=marks30[index][1]
 return {...pin29,...p,...mirror34,height,grain:0,diffusion:0,clarity_m:120,dust:0}
}
const sites34=[
 ['Tooth',place34(0,2.78)],
 ['Rim',place34(1,.49)],
 ['Pad',place34(2,.476)],
 ['Saddle',place34(3,.431)],
 ['Mouth',{...rim28,...mirror34}],
 ['Crown',{...core27,...mirror34}]]
plan('mirror',sites34.flatMap(([name,p])=>[47,48,49,50,51,0].map((channel,i)=>[name+'   /   '+['Sky','Skin','Sand','Sum','Hits','Image'][i],{...p,channel,reflection_rays:16}])),'587x426')
plan('exit',sites34.flatMap(([name,p])=>[0,.43,.86,1.35,1.96].map(exit_dye=>[name+'   /   '+exit_dye,{...p,exit_dye}])),'647x451')
plan('springs',sites34.flatMap(([name,p])=>[[0,0],[1,0],[0,1],[1,1]].map(([reflection,exit_dye])=>[name+'   /   '+[['No layer','Dye'],['Mirror','Both']][reflection][exit_dye],{...p,reflection,exit_dye}])),'719x490')
plan('brightwet',[.061,.257,.486,.749,1.14].flatMap(altitude=>[0,.47,.923,1.57].map(reflection=>['Sun '+Math.round(altitude*57.296)+' deg   /   '+reflection,{...dawn34,sun:.345,altitude,reflection}])),'747x784')
plan('lastlight',[0,1,2,3,5].flatMap((k,i)=>[.187,.344,.573,.887,1.284].map(altitude=>[marks30[k][0]+'   /   '+Math.round(altitude*57.296)+' deg',{...place34(k,[1.36,.49,.344,.671,.48][i]),altitude,reflection_rays:16}])),'642x446')
plan('waterline',[.116,.404,.831,1.151,1.421].flatMap(altitude=>[.112,.698,1.16,1.71].map(saliva=>['Sun '+Math.round(altitude*57.296)+' deg    /    '+saliva,{...place34(3,.762),saliva,altitude,reflection_rays:24}])),'660x435')
const reflected34=[]
for(const [label,p] of sites34.slice(0,4)){
 for(const channel of [47,48,49,50,51])reflected34.push([label,{...p,channel,reflection_rays:16}])
 for(const reflection_rays of [2,8,32])reflected34.push([label,{...p,reflection_rays,channel:50}])
 for(const reflection of [0,1])reflected34.push([label,{...p,reflection,channel:2}])
}
saveSet(resolve(root,'mirrorproof.json'),JSON.stringify(reflected34.map(([label,live],i)=>({id:'shell'+String(i).padStart(2,'0'),live,label,t:0,size:'368x234',ext:'.png'})),null,2))

const ivory35={...near30(marks30[0][1],.311),...soft33,cards:4,mark_y:6.08,yaw:-.641,elevation:.406,lamp_grid:2,focal_mm:48,linear_air:1}
const paper35={...near30(marks30[2][1],.159),...soft33,cards:4,yaw:.41,elevation:-.483,lamp_grid:0,focal_mm:48,linear_air:1}
const film35={...ivory35,height:1.682,action:1,sway:.94,inertia:.93,bank:.102}
const aperture35=42
const pupil35=.0005*aperture35*Math.SQRT1_2
const opening35=[
 ['Single',ivory35],
 ['Right',{...ivory35,pupil_x:pupil35}],
 ['Left',{...ivory35,pupil_x:-pupil35}],
 ['Both',{...ivory35,aperture_mm:aperture35,samples:2}],
 ['Stopped',{...ivory35,aperture_mm:0,samples:4}],
 ['Pupil',{...paper35,aperture_mm:aperture35,subpixel:1,samples:16}],
 ['Earlier',film35,2.58],
 ['Later',film35,2.72],
 ['Travel',{...film35,samples:2},2.65,.28],
 ['Restart',{...ivory35,aperture_mm:aperture35,samples:2}],
 ['Odd',{...ivory35,aperture_mm:aperture35,subpixel:1,samples:7}],
 ['Dune',{...seal28,linear_air:1,grain:0,diffusion:0}],
 ['Dune twice',{...seal28,linear_air:1,grain:0,diffusion:0,samples:2}]]
saveSet(resolve(root,'apertureproof.json'),JSON.stringify(opening35.map(([label,live,t=0,shutter_s],i)=>({id:'pupil'+String(i).padStart(2,'0'),live,label,t,shutter_s,dump:'ViewFrame',size:'512x324',ext:'.png'})),null,2))
const patches35=[
 ['Crown',ivory35],
 ['Crimp',{...ivory35,...marks30[1][1],height:.158,yaw:.717,elevation:.31}],
 ['Pad',paper35],
 ['Turn',{...paper35,...marks30[5][1],height:.136,yaw:-.127,elevation:.749,cards:2}]]
plan('apertures',patches35.flatMap(([label,p])=>[0,5.84,16.7,38.2].map(aperture_mm=>[label+'    /    '+aperture_mm+' mm',{...p,aperture_mm,samples:aperture_mm>0?12:1}])),'744x480')
plan('focuspull',patches35.flatMap(([label,p])=>[.839,.913,1,1.086,1.243].map(focus_scale=>[label+'    /    '+(p.height*2*focus_scale).toFixed(3)+' m',{...p,focus_scale,aperture_mm:22,samples:12,subpixel:.74}])),'700x475')
plan('linearair',[.99,1.75,2.81,3.47,6.15,7.51].flatMap(t=>[[0,-.346],[0,0],[1,-.346],[1,0]].map(([linear_air,exposure])=>[t+' s   /   '+['Print','Scene'][linear_air]+'   /   '+exposure,{...seal28,...wide(t),action:1,ejecta:1.4,linear_air,exposure,transport:.74},t])),'726x411')
const shutter35=[1.72,2.164,2.772,3.461,5.31,6.613,7.224].flatMap(t=>[0,.021,.067].map(shutter_s=>({label:t.toFixed(3)+' s   /   '+Math.round(1000*shutter_s)+' ms',shutter_s,t,live:{...seal28,...wide(t),action:1,linear_air:1,samples:shutter_s===0?1:6,subpixel:shutter_s>0?1:0,grain:.48,transport:.57,rays:4}})))
saveSet(resolve(root,'longshutter.json'),JSON.stringify(shutter35.map((p,i)=>({...p,id:'longshutter'+String(i).padStart(3,'0'),size:'755x416'})),null,2))

const pick35={...dawn34,altitude:.257,sun:.345,reflection:.923,rays:16,reflection_rays:16}
const read35=[
 ['Low sun    /    14.7 degrees',pick35,0,'2520x2640'],
 ['The light turns under the hood',{...pick35,height:20.6,rise:.721,pan:.025,yaw:-.109,elevation:-.081,altitude:.342,reflection_rays:12},0,'2664x1308'],
 ['A flush crown    /    136 cm',{...place34(0,1.36),altitude:.573,reflection_rays:24,rays:16},0,'1320x1308'],
 ['The wet pad    /    34 cm',{...place34(2,.344),altitude:.573,reflection_rays:24,rays:16},0,'1320x1308'],
 ...[1.663,2.696,4.223,6.167].map(t=>[t.toFixed(3)+' s',{...pick35,...wide(t),action:1,ejecta:1.21,rays:8,reflection_rays:8},t,'1290x588'])]
saveSet(resolve(root,'sunrise.json'),JSON.stringify(read35.map(([label,live,t,size],i)=>({id:'sunrise'+String(i).padStart(3,'0'),live,label,t,size,ext:'.png'})),null,2))

const flame36={...pick35,reflection_rays:7,rays:8}
const brow36={brow:.703,visor:1.35,brim_m:4.6,pleats:.814}
const trial36=[['Open',{}],['Low',{brow:-.46,visor:1,brim_m:2.6}],['Deep',{visor:1.35}],['Broad',brow36],['Veil',{brow:.91,visor:1.73,brim_m:6.02,pleats:1.32}]]
const window36={...flame36,height:30.2,rise:.465,pan:-.109,elevation:-.081,yaw:-.099}
const fronts36=[['At a distance',flame36],['From below',window36],['The opening',{...facing28,...mirror34,sun:.345,altitude:.257}],['Cross light',{...window36,sun:-1.26,altitude:.539,yaw:-.269}]]
const clay36={...flame36,reflection:0,exit_dye:0,transport:0,channel:1,dust:0,grain:0,sun:-.538,altitude:.514,pan:0,rise:.059,closeup:1,height:33.75}
reads('archproof',[[0,0],[1,2.71],[1,3.53],[1,7.84],[1,9.69],[3,5.167],[3,6.613]].flatMap(([action,t])=>trial36.map(([label,p])=>[label+' / '+action,{...clay36,...p,action,sway:.913,inertia:.934},t])),'Shell','388x333')
const tests36=[]
for(const [name,p] of fronts36.slice(0,3)){
 for(const k of [0,2,3,4])for(const channel of [54,53,55,0]){
   const [label,v]=trial36[k]
   tests36.push({label:name+' / '+label,live:{...p,...v,grain:0,diffusion:0,channel}})
 }
}
for(const [visor,yaw] of [[1.35,-.3],[1.35,.16],[1.34,.16],[1.35,.16],[1.35,-.3]])tests36.push({label:'Contact',live:{...clay36,...brow36,action:1,visor,yaw},t:7.79,dump:'FlightStamp'})
saveSet(resolve(root,'brimproof.json'),JSON.stringify(tests36.map((v,i)=>({id:'brim'+String(i).padStart(2,'0'),t:0,ext:'.png',size:'812x712',...v})),null,2))
plan('wings',[-.62,-.224,.16,.461,.73,1].flatMap(brow=>[[-.618,.69],[-.22,.24],[.24,-.07],[-1.74,.08]].map(([yaw,elevation])=>['Width '+brow+'    /    '+Math.round(yaw*57.296)+' deg',{...clay36,...brow36,brow,yaw,elevation}])),'742x652')
plan('visors',[0,.557,.961,1.352,1.782].flatMap(visor=>fronts36.map(([label,p])=>[label+'   /   '+visor+' m',{...p,...brow36,visor}])),'822x816')
plan('retreat',[2.12,3.05,3.87,4.61,5.36,6.42].flatMap(brim_m=>[0,.34,.675,.97].map(brow=>['Inset '+brim_m+' m   /   '+brow,{...flame36,...brow36,brow,brim_m}])),'790x848')
plan('crypt',trial36.flatMap(([name,p])=>[[1,'Clay'],[55,'Fold'],[53,'Escape'],[0,'Print']].map(([channel,stage])=>[name+'    /    '+stage,{...window36,...p,channel}])),'890x701')
plan('pleats',[0,.327,.69,1.074,1.477].flatMap(pleats=>[[.343,.212],[.39,.722],[-.82,.305],[-1.44,.427]].map(([sun,altitude])=>['Cut '+pleats+'    /    '+Math.round(sun*57.296)+' deg',{...window36,...brow36,pleats,sun,altitude,height:18.66,pan:.083,rise:.805}])),'765x508')
plan('lids',trial36.flatMap(([label,p])=>[[1,2.72],[1,3.48],[1,4.721],[1,7.653],[3,5.97]].map(([action,t])=>[label+'   /   '+t+' s',{...flame36,...p,...flexCamera,action,sway:.913,inertia:.934,yaw:t<4?-.253:-1.28,elevation:.251},t])),'685x562')
reads('scorelines',[0,1,3,4].flatMap(k=>[1,3].map(action=>[trial36[k][0]+'    /    '+(action===1?'Drink':'Dive'),{...clay36,...trial36[k][1],action,channel:56},3.57])),'RimTrace','1650x607')

const lid37={brow:.318,visor:.872,brim_m:3.251,pleats:.463}
const present37={...flame36,...lid37}
const arc37={...read35[1][1],...lid37,grain:.47,rays:8,reflection_rays:8}
const chip37={...place34(0,1.36),...lid37,altitude:.573}
const high37={...chip37,mark_z:30,sun:.345,altitude:.242}
const now37=[
 ['Distance',present37],
 ['Sun behind',arc37],
 ['Cross light',{...arc37,sun:-1.455,altitude:.431,yaw:-.217}],
 ['Inside',{...rim28,...mirror34,...lid37}],
 ['At the root',chip37],
 ['Thick side',high37]]
const densities37=[0,.23,.6,1,2.67]
plan('vaulted',[-1,0,1.34,2.74,4.15].flatMap(row_depth=>[arc37,{...arc37,sun:-1.455,altitude:.431,yaw:-.217},present37,{...rim28,...mirror34,...lid37}].map((p,i)=>[['Arc','Sun','Profile','Throat'][i]+'   /   '+(row_depth>=0?row_depth+' m':'Old cut'),{...p,row_depth}])),'861x573')
plan('milk',now37.flatMap(([label,p])=>densities37.map(mineral_depth=>[label+'  /  '+(mineral_depth===0?'Solid':mineral_depth),{...p,mineral_depth}])),'730x593')
plan('measures',now37.slice(1).flatMap(([label,p])=>[57,58,59,60,53,0].map((channel,i)=>[label+'   /   '+['Seat','Reflected','Crossing','On tissue','Red','Light'][i],{...p,channel,mineral_depth:1}])),'585x419')
plan('mineral',[[.145,.197],[.35,.48],[-.25,.652],[-.61,1.29],[-1.327,.434]].flatMap(([sun,altitude])=>[.21,.49,.736,.948].map(enamel=>['Sun '+Math.round(57.296*sun)+' deg   /   '+enamel,{...arc37,sun,altitude,enamel,mineral_depth:1.06}])),'833x493')
plan('crowns',[0,1,2].flatMap(row=>[31,32,33,34,35].map(n=>['Row '+(row+1)+'   /   '+(n+1),{...chip37,mark_z:n+48*row,mark_y:5.45,sun:-1.214,altitude:.514,height:1.693,mineral_depth:.61}])),'675x605')
plan('staining',[0,.218,.62,1.08,2.32].flatMap(mineral_depth=>[1,2,3,4].map(cards=>['Layer '+mineral_depth+'   /   '+names30[cards-1],{...ivory35,...lid37,mark_y:4.78,height:1.213,cards,mineral_depth}])),'749x566')
const deposition37=[]
for(const [name,p] of now37){
 for(const [mineral_depth,channel] of [[0,0],[0,34],[1,34],[1,0],[1,57],[1,58],[1,59],[1,60],[1,53]]){
   deposition37.push({label:name,live:{...p,grain:0,diffusion:0,channel,mineral_depth}})
 }
}
saveSet(resolve(root,'pearlproof.json'),JSON.stringify(deposition37.map((p,i)=>({id:'film'+String(i).padStart(2,'0'),...p,ext:'.png',size:'914x639',t:0})),null,2))

const cusps38=[
 ['Block',{tooth_tip:.812}],
 ['Chisel',{cusp:.03,tooth_tip:.674,tooth_sweep:0}],
 ['Round',{cusp:.362,tooth_tip:.54,tooth_sweep:.062}],
 ['Delta',{cusp:.894,tooth_tip:.249,tooth_sweep:0}],
 ['Hook',{cusp:.74,tooth_tip:.361,tooth_sweep:.274}],
 ['Sweep',{cusp:.618,tooth_tip:.185,tooth_sweep:-.407}]]
const spec38={...chip37,mineral_depth:.736,mark_z:34,mark_y:4.34,height:2.482,yaw:-.042,elevation:.052}
const daylight38={...spec38,sun:-1.37,altitude:.67}
const soft38={...spec38,cards:4,lamp_grid:3}
const view38={...arc37,sun:-1.364,altitude:.493,yaw:-.237,mineral_depth:.736}
const turn38={...rim28,...mirror34,...lid37,sun:-1.086,altitude:.829,mineral_depth:.736}
const line38={...cusps38[4][1],renewal:.729,tooth_cycle:.19,mineral_depth:.736,teeth:.741}
const test38={...clay36,...line38,channel:34}
const views38=[['Studio',soft38],['Daylight',daylight38],['Window',view38],['Inside',turn38]]
plan('cusps',cusps38.flatMap(([label,p])=>views38.map(([name,v])=>[label+'   /   '+name,{...v,...p}])),'787x626')
plan('hooks',[-.402,-.179,0,.194,.41].flatMap(tooth_sweep=>[.167,.283,.416,.577,.84].map(tooth_tip=>['Lean '+tooth_sweep+'   /   '+tooth_tip,{...daylight38,tooth_tip,tooth_sweep,cusp:.74}])),'628x554')
plan('generation',[0,.248,.519,.746,1].flatMap(renewal=>views38.map(([label,p])=>[label+'   /   '+renewal,{...p,...line38,renewal}])),'821x653')
plan('gaps',Array.from({length:12},(_,i)=>[i+'/12',{...soft38,...line38,renewal:1,tooth_cycle:i/12,height:2.98}]),'885x691')
plan('reachin',[[0,.38],[.274,1.23],[.38,2.25],[.69,2.63],[1,3.08]].flatMap(([renewal,row_depth])=>[[.345,.257],[-.24,.491],[-1.38,.356],[-1.024,1.063]].map(([sun,altitude])=>['Renewal '+renewal+'   /   '+row_depth+' m',{...arc37,...line38,renewal,row_depth,sun,altitude}])),'820x540')
plan('nest',[.17,.4,.62,.84,1].flatMap(cusp=>[.17,.38,.613,.823].map(tooth_tip=>['Point '+cusp+'   /   Tip '+tooth_tip,{...turn38,...line38,cusp,tooth_tip,channel:34}])),'766x657')
const proof38=Array.from({length:13},(_,i)=>['Cycle '+i+'/12',{...test38,renewal:1,tooth_cycle:i/12},0])
for(const tooth_sweep of [-.42,.42])for(const cusp of [0,.42,.74,1])for(const tooth_tip of [.12,.96]){
 proof38.push(['Limit',{...test38,cusp,tooth_sweep,tooth_tip,renewal:0},0])
}
for(const t of [3.45,6.564,8.113])proof38.push(['Moving',{...test38,action:1,inertia:.91,sway:.86,renewal:0},t])
reads('cuspproof',proof38,'Shell','386x271')
const chosen38={...line38,tooth_tip:.424,cusp:.678,tooth_sweep:.186,renewal:.637}
function clock38(p){
 return Array.from({length:48},(_,i)=>[i+'/48',{...p,...chosen38,renewal:1,tooth_cycle:i/48,height:2.802},0])
}
reads('renew',clock38(soft38),'Shell','1050x660')
plan('renewlight',clock38(daylight38),'1050x660')

const glow39={...present37,...chosen38,rays:8,reflection_rays:8}
const gains39={rim_gain:1,brow_gain:1.42,rim_mm:140}
const edge39={...window36,...lid37,...chosen38,height:28.2,rise:.528,yaw:-.03}
const mouth39={...edge39,height:17.32,pan:-.064,rise:.967,elevation:-.107}
const hook39={...edge39,height:15.07,pan:-.438,rise:.692,yaw:.046,elevation:-.107}
const places39=[['Profile',glow39],['Upper',edge39],['Inside',mouth39],['Lower',hook39],['Open',{...turn38,...chosen38,sun:.254,altitude:.482}]]
const edges39=[['Off',{}],['Lip',{rim_gain:1}],['Fold',{brow_gain:1.42}],['Both',gains39],['Twice',{rim_gain:2,brow_gain:2.84}]]
plan('blades',places39.flatMap(([name,p])=>edges39.map(([label,k])=>[name+'  /  '+label,{...p,...k}])),'756x671')
plan('grazing',places39.flatMap(([name,p])=>[61,62,63,0].map((channel,k)=>[name+'   /   '+['Received','Location','Returned','Print'][k],{...p,...gains39,channel}])),'839x702')
plan('widths',[43,83,127,181,261,459].flatMap(rim_mm=>[0,.457,1.14,2.06].map(gain=>[rim_mm+' mm   /   '+gain,{...glow39,rim_mm,rim_gain:gain,brow_gain:gain*1.47}])),'751x804')
plan('seasons',[.077,.235,.438,.616,.952].flatMap(altitude=>[-.106,.138,.341,.496,.713].map(sun=>[Math.round(57.296*sun)+' deg   /   '+Math.round(57.296*altitude)+' deg',{...glow39,...gains39,sun,altitude}])),'778x840')
plan('firelight',[0,.11,.228,.32,.415,.652].flatMap(sun=>[0,.76,1.52,2.91].map(brow_gain=>['Sun '+Math.round(sun*57.3)+' deg    /    '+brow_gain,{...mouth39,rim_gain:1,brow_gain,rim_mm:159,sun}])),'802x538')
const exposure39=[]
for(const [label,p,t] of [
 ['Static',glow39,0],
 ['Rising',{...glow39,...flexCamera,action:1,inertia:.93,sway:.91,bank:.181,sun:.122,altitude:.583},3.42],
 ['Turning',{...glow39,...flexCamera,action:3,inertia:.93,sway:.91,yaw:-1.124,sun:-.573,altitude:.227},5.45]]){
 for(const [channel,dump,k] of [[0,'VertexLamps',gains39],[0,'SurfaceMap',gains39],[0,'SurfaceMap',{...gains39,yaw:-.84,elevation:.263,pan:.178}],[0,null,{}],[61],[62],[63]]){
   exposure39.push({label,t,live:{...p,...(k||gains39),channel,grain:0,diffusion:0},dump})
 }
}
saveSet(resolve(root,'rimproof.json'),JSON.stringify(exposure39.map((p,i)=>({id:'edge'+String(i).padStart(2,'0'),...p,size:'812x852',ext:'.png'})),null,2))

const copper40={...glow39,brow_gain:1.14,rim_gain:.746,rim_mm:121,vermilion:1}
const low40={...copper40,mount:4,mark_x:3,mark_y:27.93,mark_z:27.85,height:12.2,pan:0,rise:0,yaw:.06,elevation:-.138,focal_mm:112}
const polish40=[['Sky',copper40],['Hook',low40],['Arch',{...edge39,...gains39}],['Cleft',{...turn38,...chosen38,...gains39,sun:.371,altitude:.126}]]
plan('polish',polish40.flatMap(([label,p])=>[0,.391,.814,1.23,2.319].map(vermilion=>[label+'   /   '+vermilion,{...p,vermilion}])),'838x664')
plan('openair',[.052,.192,.354,.577].flatMap(sun=>[64,29,65,63,0].map((channel,i)=>[Math.round(sun*57.296)+' deg    /    '+['Turn','Sky','Red','Both','Print'][i],{...low40,sun,channel}])),'824x460')
plan('lacquer',[64,87,121,165,232].flatMap(rim_mm=>[.375,.812,1.32,2.44].map(vermilion=>[rim_mm+' mm   /   '+vermilion,{...low40,rim_mm,vermilion}])),'839x498')
plan('ember',[.119,.25,.357,.451,.52].flatMap(sun=>[.12,.233,.345,.467].map(altitude=>[Math.round(sun*57.3)+' deg    /    '+Math.round(altitude*57.3)+' deg',{...copper40,rim_mm:128,vermilion:.784,sun,altitude}])),'813x869')
const tests40=[copper40,{...copper40,action:1,...flexCamera,inertia:.94,sway:.88},{...copper40,action:3,...flexCamera,inertia:.94,sway:.88,sun:-.484,yaw:-1.356}]
saveSet(resolve(root,'edgeproof.json'),JSON.stringify(tests40.flatMap((p,k)=>[0,0,64,65].map((channel,r)=>({
 id:'sky'+k+r,label:['Still','Rise','Turn'][k],live:{...p,vermilion:r===0?0:1,channel,grain:0,diffusion:0},t:[0,3.52,5.067][k],size:'812x852',ext:'.png'
}))),null,2))
const best40={...copper40,sun:.445,altitude:.254,rim_mm:124,vermilion:1.14}
const print40={...best40,focal_mm:46.8,rays:12,reflection_rays:12,samples:6,subpixel:1,grain:.86}
const final40=[['hook','A curl of sky',print40,'2580x2712'],
 ['valves','The dark flap',{...print40,...edge39,...chosen38,...gains39,sun:.445,altitude:.254,rim_mm:124,vermilion:1.14,brow_gain:1.14,rays:12,reflection_rays:12,height:27.12,rise:.552,grain:.73},'3018x2232']]
// Each accumulated negative needs its own viewport for the initial pass.
function prints(entries){
 for(const [id,label,live,size,t=0,shutter_s=0] of entries){
   saveSet(resolve(root,id+'-print.json'),JSON.stringify([{id,label,live,size,t,shutter_s,ext:'.png'}],null,2))
 }
}
prints(final40)

const sections41=[
 ['Round',{}],
 ['Fan',{flatten:-.46}],
 ['Blade',{flatten:.46}],
 ['Shovel',{chine:-.51}],
 ['Reed',{chine:.51}],
 ['Shell',{flatten:-.39,chine:.29,twist:.63}],
 ['Keel',{flatten:.174,chine:-.327,twist:-.413}],
 ['Wound',{flatten:.317,chine:.224,twist:1.79}],
 ['Plate',{flatten:-.18,chine:-.28,twist:-1.67}],
 ['Collar',{collar_m:1.6}]]
const plain41={...best40,transport:0,reflection:0,exit_dye:0,vermilion:0,brow_gain:0,rim_gain:0,mineral_depth:0,channel:1,grain:0,dust:0}
const upright41={...plain41,lean:0,crown:0,bank:0,bow:0,pitch:0,pulse:0,shoulder:.945,lamellae:0,height:70,sun:-.68,altitude:.58}
reads('sectionproof',sections41.map(([label,p])=>[label,{...upright41,...p}]),'Shell','327x355')
plan('shank',sections41.flatMap(([name,p])=>[-1.79,-.87,0,.94].map(yaw=>[name+'   /   '+Math.round(yaw*57.296)+' deg',{...upright41,...p,sun:yaw-.78,lamellae:.53,height:62,pan:-.097,elevation:.028}])),'612x772')
const families41=[
 ['Sickle',{}],
 ['Cairn',{lean:.73,crown:-.44,bank:.183,bow:.126,twist:-.19,chine:-.279,flatten:-.149,shoulder:1.06,collar_m:1.082,haunch:.552,spacing:1.631}],
 ['Stone',{lean:.575,crown:-.291,pitch:.33,bank:.13,flatten:-.473,shoulder:.926,collar_m:1.81,reach:8.7,bias:.541,brow:.76,roll:-2.254,notch:.775,spacing:1.905}],
 ['Horn',{lean:.643,crown:-.671,pitch:.381,bow:.126,bank:.153,chine:.421,twist:.46,shoulder:.98,collar_m:1.548,reach:12.661,notch:1.268,roll:-2.073,beak:1.12,turn_in:.811,bias:.296}],
 ['Sail',{lean:1.091,crown:-.317,pitch:.348,bow:-.074,bank:.061,chine:-.18,flatten:.35,twist:-1.452,shoulder:.839,collar_m:.873,roll:-1.986,reach:13.12,notch:.691,spacing:2.288}],
 ['Vessel',{lean:.31,crown:-.718,bow:.102,bank:-.077,chine:-.42,twist:-.617,shoulder:.784,collar_m:2.14,haunch:1.146,reach:8.46,notch:.53,turn_in:.756,jaw:.811,lip_roll:.662,roll:-2.18}],
 ['Spur',{lean:1.193,crown:-.94,bow:.044,bank:.108,chine:.147,flatten:-.279,twist:1.68,shoulder:.743,collar_m:-.53,beak:1.324,reach:10.76,turn_in:-.313,skew:.687,pitch:.303}],
 ['Prow',{lean:.92,crown:-.512,pitch:.22,bow:.012,bank:.117,chine:-.372,twist:.387,flatten:-.139,shoulder:1.156,haunch:.958,collar_m:.527,notch:.812,lip_roll:.422,reach:11.751,roll:-2.202,spacing:1.452}],
 ['Drift',{lean:-.284,crown:.261,bow:.272,bank:.19,pitch:.41,chine:.271,flatten:-.256,twist:-1.38,shoulder:.933,collar_m:1.62,spacing:2.3,lamellae:1.05,beak:.411,roll:-1.936,reach:9.83,notch:.772}],
 ['Well',{lean:.097,crown:-.094,pitch:.55,bank:.23,bow:-.174,twist:1.128,chine:.5,shoulder:.705,collar_m:-.974,haunch:-.638,jaw:1.161,roll:-1.953,notch:.451,reach:8.318}],
 ['Lance',{lean:.486,crown:-.451,pitch:.311,bow:.143,bank:.106,chine:-.24,twist:.54,flatten:.233,shoulder:.827,collar_m:.623,haunch:.893,roll:-2.147,notch:1.291,reach:13.546,saddle:.13,bias:.262,jaw:.671,spacing:1.137}],
 ['Bell',{lean:.89,crown:-.319,pitch:.551,bow:-.19,bank:.315,chine:.343,twist:-.635,flatten:.17,shoulder:1.147,collar_m:1.846,roll:-2.185,saddle:.391,lip_roll:.536,notch:.674,reach:8.53,bias:.313,jaw:1.12,lamellae:.61,spacing:1.888}]]
reads('familyproof',families41.map(([label,p])=>[label,{...plain41,...p,height:72}]),'Shell','363x391')
saveSet(resolve(root,'families.json'),JSON.stringify(families41.map(([label,p])=>({label,live:{...best40,...p}})),null,2))
const strong41=[1,3,7,10].map(i=>families41[i])
reads('carryproof',strong41.flatMap(([label,p])=>[[1,2.98],[1,3.756],[1,7.212],[1,9.43],[3,5.789],[3,6.758],[3,8.73],[3,10.61]].map(([action,t])=>[label+' / '+action,{...plain41,...p,action,sway:.857,inertia:.81,height:78,pan:-.17},t])),'Shell','437x272')

const body42={...best40,...families41[1][1],chine:-.164,flatten:-.056,twist:.197,collar_m:.712,shoulder:1.043,haunch:.523,bow:.114,bank:.159,
  lean:.828,crown:-.493,annuli:.968,neck_wear:.157,reach:10.746,beak:1.076,roll:-2.157,turn_in:.6,brow:.382,skew:.493,
  elevation:-.125,yaw:.045,focal_mm:52.35,height:52.65,pan:-.072,rise:.143,spacing:2.15,dust:.882,diffusion:.644,grain:.62,foredune:1.13}
const rib42={collar_rate:.64,cant_m:-.85,carapace:1,splits:1.12}
const print42={...body42,...rib42}
const material42=[
 ['Tissue',{}],
 ['Dry',{carapace:1}],
 ['Checked',{carapace:1,splits:1}],
 ['Scored',{carapace:1,splits:2}]]
const swatches42=(p,width_mm)=>({specimen:0,rig:1,flat:1,width_mm,...p})
plan('sheath',material42.flatMap(([label,p])=>[71,325,1140,3410,7700].map(w=>[label+'   /   '+w+' mm',swatches42(p,w)])),'802x452')
plan('striations',[120,565,1934,7325].flatMap(w=>[0,1,2,3].map((channel,i)=>[w+' mm    /    '+['Light','Pigment','Normal','Spread'][i],swatches42({...material42[3][1],channel},w)])),'852x503')
plan('patina',[0,.37,.65,1].flatMap(carapace=>[0,.5,1,1.5,2].map(splits=>['Shell '+carapace+'    /    '+splits,{...swatches42({carapace,splits},2670),flat:0,rig:0}])),'788x481')
const creases42=[[-.31,-2.73,2.17],[0,0,2.55],[.376,-1.97,2.042],[.655,-1.279,2.18],[.934,1.41,1.83]]
const clear42={...print42,transport:0,mineral_depth:0,rim_gain:0,brow_gain:0,vermilion:0,reflection:0,exit_dye:0,grain:0,diffusion:0,channel:1}
reads('ringproof',creases42.flatMap(([collar_rate,cant_m,spacing])=>[[0,0],[1,3.361],[1,7.762],[3,6.212],[3,8.973]].map(([action,t])=>[
 collar_rate+'    /    '+action,{...clear42,annuli:1,collar_rate,cant_m,spacing,inertia:.836,sway:.879,action},t])),'Shell','323x365')
plan('collars',[1.51,1.782,2.07,2.35,2.747].flatMap(spacing=>[-.215,0,.35,.651,.926].map(collar_rate=>[spacing+' m    /    '+collar_rate,{...print42,spacing,collar_rate}])),'760x814')
plan('slopes',[-2.873,-1.421,0,1.478,2.938].flatMap(cant_m=>[.1,.322,.464,.662].map(sun=>[cant_m+' m    /    '+Math.round(57.296*sun)+' deg',{...print42,sun,cant_m}])),'826x897')
const windows42=[['Wide',body42],['Side',{...body42,yaw:.388,pan:-.152}],['Light',{...body42,sun:.161,altitude:.442}],['Dark',{...body42,sun:.67,altitude:.31}]]
plan('scutes',windows42.flatMap(([name,v])=>material42.map(([label,p])=>[name+'   /   '+label,{...v,collar_rate:.64,cant_m:-.85,...p}])),'870x926')
const chart42=exterior29({...clear42,...lamps30,...rib42,mount:1,mark_x:26.245,mark_y:270.1,height:4.119,focal_mm:48,channel:0,yaw:.03,elevation:-.07,cards:4,lamp_grid:2})
const sites42=[[7,277],[29,265],[55,298],[79,241],[143,285],[173,314]]
plan('wearing',sites42.flatMap(([mark_x,mark_y])=>[0,2,3,4,66].map((channel,i)=>['Row '+mark_y+'   /   '+['Light','Pigment','Normal','Spread','Wear'][i],{...chart42,mark_x,mark_y,channel,height:3.517}])),'753x497')
const splits42=sites42.flatMap(([mark_x,mark_y],i)=>['ViewFrame','Shell'].map(dump=>({label:'Site '+i,dump,t:0,size:'771x509',live:{...chart42,mark_x,mark_y,channel:66}})))
const check42=windows42.flatMap(([label,v])=>[0,0,67,66].map((channel,i)=>({label,t:0,size:'826x897',live:{...v,...rib42,channel,carapace:i?1:0,diffusion:0,grain:0}})))
saveSet(resolve(root,'barkproof.json'),JSON.stringify([...check42,...splits42].map((p,i)=>({id:'horn'+String(i).padStart(2,'0'),...p,ext:'.png'})),null,2))
const witness42=[]
for(const [kind,source] of [['Set back',biteStudy[30]],['Shallow',biteStudy[31]],['Reach',trial28[0]],['Reach open',trial28[2]]]){
 const live={...source.live,channel:1,transport:0,dust:0,splay:0}
 for(const dump of ['SandPatch','ContactLog'])witness42.push({label:kind,live,dump,t:7.69})
 for(let j=0;j<16;j++)witness42.push({label:kind,live,dump:'Shell',t:7+.25*j})
}
saveSet(resolve(root,'burialproof.json'),JSON.stringify(witness42.map((r,i)=>({...r,id:'expose'+i,size:'296x224'})),null,2))

const selected43={...print42,carapace:.57,spacing:2.08,collar_rate:.56,cant_m:-1.18,sun:.386,altitude:.262,grain:.625}
const weather43={...selected43,dust_path_m:54,dust_height_m:2.4,phase_g:.48,gusts:.78}
const tests43=[
 ['Horizontal',0,0,{}],['Camera',0,0,{yaw:-1.08,rise:-.27}],['Halved',0,0,{dust_path_m:108}],
 ['Corner',Math.PI/4,Math.atan(1/Math.SQRT2),{}],['High',2.51,1.5,{}],['Low',-.8312,.0484,{}],
 ['Lift',.193,.228,{action:1,gusts:.913},3.82],['Feed',1.114,.051,{action:1,gusts:1.137},7.638],
 ['Dive',2.406,.161,{action:3,gusts:.771},6.58],['Below',-2.909,-.175,{dust_height_m:5.6}]]
const field43=tests43.flatMap(([label,sun,altitude,p,t=0])=>['LayerLight','Shell'].map(dump=>({label,t,dump,live:{...weather43,
  gusts:0,grain:0,diffusion:0,cloud_view:8,rays:2,reflection_rays:2,sun,altitude,...p}})))
saveSet(resolve(root,'airproof.json'),JSON.stringify(field43.map((r,i)=>({...r,id:'g'+i,ext:'.png',size:'368x232'})),null,2))
plan('lowair',[.87,1.837,3.16,4.801,7.01].flatMap(dust_height_m=>[18,36,54,105,249].map(dust_path_m=>[
 dust_height_m+' m    /    '+dust_path_m+' m',{...weather43,dust_height_m,dust_path_m}])),'824x877')
const valley43=level({...weather43,focal_mm:43.17,height:38.17,pan:-.213,rise:-.292,sun:.176,altitude:.117},10.6)
const dust43=[
 ['From the side',{}],['Forward',{sun:1.33}],['Across the bend',{sun:-.31}],['Oblique',level({...valley43,rise:-.191,pan:.09,yaw:-.14},7.5)],
 ['Turned away',{sun:-1.38}]]
plan('castair',dust43.flatMap(([label,p])=>[9,8,1,0].map((cloud_view,j)=>[label+'   /   '+['Total','Low','Scatter','Print'][j],{...valley43,...p,dust_path_m:26,dust_height_m:4.74,cloud_view}])),'962x514')
plan('sundust',[.075,.492,.838,1.208,1.572].flatMap(sun=>[-.48,0,.37,.62,.82].map(phase_g=>[Math.round(sun*57.296)+' deg    /    '+phase_g,{...valley43,dust_path_m:29,dust_height_m:4.21,phase_g,sun}])),'803x458')
const down43={...weather43,mount:4,mark_x:-9,mark_y:.4,mark_z:19,height:51.62,focal_mm:36,yaw:.24,elevation:1.265,pan:0,rise:0,sun:.735,altitude:.264,dust_path_m:16,dust_height_m:4.19}
plan('outrun',[[0,0],[-5.117,.37],[-2.6,2.47],[.48,-3.71],[4.117,3.16]].flatMap(([wind_x,wind_z],i)=>[
  [.54,8],[1.18,8],[1.8,8],[1.8,0]].map(([gusts,cloud_view])=>[['Still','West','North west','South','North east'][i]+'    /    '+(cloud_view?'Gust '+gusts:'Light'),{...down43,gusts,cloud_view,wind_x,wind_z}])),'908x547')
const moving43=level({...weather43,action:1,height:60.4,pan:-.28,rise:.049,sun:.55,altitude:.196,sway:.86,inertia:.87,blowing_sand:.59},10.3)
plan('tumble',[[1,1.782],[1,2.763],[1,3.993],[1,6.78],[1,7.716],[3,5.52],[3,6.79],[3,7.389],[3,10.043]].flatMap(([action,t])=>[
  ['Early mist',{dust_path_m:0,linear_air:1}],['Low sun',{}],['Backlight',{sun:1.213,dust_path_m:34,phase_g:.65}]].map(([label,p])=>[t+' s    /    '+label,{...moving43,...p,action},t])),'1017x494')

const facing44={...weather43,dust_path_m:61,dust_height_m:2.69,gusts:1.12,dune_shift:3.88,dune_ribs:.86,blowing_sand:.84,grain:.71}
const silhouettes44=[
  ['Basin',{}],
  ['Briar',{reach:12.681,bias:.218,notch:1.214,roll:-1.977,brow:-.15,turn_in:1.15,saddle:.28,shoulder:.86,haunch:.67,chine:-.35,flatten:.066,collar_m:1.02,bank:.258,lean:.70,crown:-.416,pitch:.387,scars:.887,beak:.654}],
  ['Cove',{roll:-2.454,lean:1.12,crown:-.81,bow:.149,bank:.213,reach:10.95,notch:.64,jaw:.793,haunch:.17,shoulder:.91,bias:.518,beak:1.306,turn_in:.332,lip_roll:.475,collar_m:.37,chine:.212,flatten:-.094,twist:.443}],
  ['Slate',{lean:.645,crown:-.402,bow:.03,bank:.089,roll:-2.031,pitch:.421,reach:10.458,notch:.756,bias:.418,brow:.686,beak:.892,lip_roll:.41,jaw:.942,shoulder:1.071,chine:-.361,flatten:-.292,twist:.816,collar_m:1.408,haunch:.754,cant_m:-1.785}],
  ['Anchor',{lean:.572,crown:-.819,bow:.225,bank:.034,pitch:.303,roll:-1.947,reach:8.217,notch:.52,bias:.332,brow:.413,curl:.16,lip_roll:.88,turn_in:.784,shoulder:1.282,collar_m:.376,haunch:.82,chine:.312,twist:1.44,flatten:.287,spacing:2.424}],
  ['Spear',{lean:.461,crown:-.369,travel:42.7,pitch:.394,bow:.101,bank:.149,roll:-2.051,reach:13.821,notch:1.475,bias:.218,brow:.475,saddle:.321,jaw:.702,beak:.967,turn_in:.243,shoulder:.812,chine:-.229,flatten:-.133,twist:-.527,collar_m:.451,haunch:.613,spacing:1.71}],
  ['Oak',{lean:.472,crown:-.228,bow:.118,bank:.02,roll:-2.346,reach:11.661,notch:.806,bias:.464,saddle:.306,lip_roll:.39,beak:1.302,curl:.47,shoulder:.882,collar_m:1.21,haunch:.41,flatten:.22,chine:-.166,twist:-.311,cant_m:-.79}],
  ['Pitcher',{lean:.943,crown:-.547,bank:.301,bow:.109,pitch:.313,roll:-2.358,reach:9.912,bias:.191,jaw:1.164,notch:.658,saddle:-.305,lip_roll:.717,beak:1.027,turn_in:.22,curl:.257,skew:.51,shoulder:.746,collar_m:-.48,haunch:-.45,chine:-.41,flatten:.183,twist:.691,spacing:1.97}],
  ['Oar',{lean:.638,crown:-.349,travel:41,bow:.098,bank:.24,roll:-2.18,reach:11.792,notch:.924,bias:.402,brow:.36,jaw:.837,saddle:.642,lip_roll:.448,beak:1.074,turn_in:.654,shoulder:.858,chine:-.22,twist:.303,flatten:-.023,collar_m:.928,haunch:.613,cant_m:-1.23,spacing:1.935}],
  ['Wing',{lean:1.18,crown:-.496,bow:-.174,bank:.011,pitch:.505,roll:-1.82,reach:11.252,notch:.79,jaw:.929,bias:.239,lip_roll:.372,beak:.865,turn_in:.782,shoulder:.745,collar_m:1.163,haunch:.632,chine:-.127,flatten:.315,twist:1.361,spacing:2.361}]]
const poses44=silhouettes44.map(([label,p])=>[label,{...facing44,...p}])
saveSet(resolve(root,'poses44.json'),JSON.stringify(poses44,null,2))
reads('gestureproof',poses44.map(([label,p])=>[label,{...p,dust_path_m:0,dust:0,vermilion:0,brow_gain:0,rim_gain:0,reflection:0,exit_dye:0,transport:0,mineral_depth:0,channel:1,grain:0,pan:0,height:76}]),'Shell','397x419')

const oar45=poses44[8][1],basin45=poses44[0][1],wing45=poses44[9][1]
const roots45=[
 ['Oar',{...oar45}],
 ['Broad',{...oar45,shoulder:.994,haunch:.743,collar_m:.814,lean:.786,crown:-.47,bank:.165,bow:.082,twist:.193,flatten:-.08,roll:-2.123,reach:11.42,spacing:2.018,brow:.523,carapace:.517}],
 ['Lift',{...basin45,travel:42.08,roll:-2.12,bank:.224,bow:.082,lean:.78,crown:-.398,beak:1.161,reach:11.88,skew:.674,notch:.847,brow:.532,turn_in:.782,lamellae:.658}],
 ['Wing',{...wing45}],
 ['Hook',{...wing45,lean:1.017,crown:-.606,bow:-.076,bank:.107,shoulder:.84,collar_m:1.038,haunch:.456,twist:1.132,flatten:.212,reach:11.316,roll:-1.966,brow:.39,turn_in:.546,spacing:2.178,carapace:.423}],
 ['Rock',{...wing45,lean:.932,crown:-.55,bank:.139,bow:-.054,travel:40.678,reach:11.67,roll:-2.071,beak:.933,notch:.947,bias:.381,collar_m:.671,haunch:.553,twist:.599,chine:-.227,flatten:.073,shoulder:.898,spacing:2.091,lamellae:.643,carapace:.39,cant_m:-1.541}]]
saveSet(resolve(root,'roots45.json'),JSON.stringify(roots45,null,2))
reads('rootproof',roots45.map(([label,p])=>[label,{...p,dust_path_m:0,dust:0,vermilion:0,brow_gain:0,rim_gain:0,reflection:0,exit_dye:0,transport:0,mineral_depth:0,channel:1,grain:0,pan:0,height:76}]),'Shell','401x452')

const rock45=level({...roots45[5][1],focal_mm:48.84,height:58.391,rise:.15,pan:-.114,yaw:.043,sun:.391,altitude:.226,
  foredune:1.18,dune_ribs:.812,dune_shift:3.87,wind_x:-2.042,wind_z:1.1,dust_path_m:71,dust_height_m:2.51,amber:1.39,
  vermilion:1.41,blowing_sand:.89,rim_mm:128},10.83)
const mirror45={...final40[1][2],samples:1,subpixel:0,linear_air:1,grain:.64,height:26.62,rise:.569,focal_mm:47,rays:8,reflection_rays:8}
const leap45=level({...moving43,yaw:-.179,pan:-.098,rise:.096,height:58.63,foredune:.93,dune_shift:-8,sun:.687,altitude:.219},10.75)
const proofs45=[['printsun','Portrait',rock45],['printrise','Breach',leap45,3.217],['printlip','Fold',mirror45]]
const cubes45=[]
for(const [dir,label,base,t=0] of proofs45){
 plan(dir,galleryStocks.flatMap((name,stock)=>[-.65,0,.65].map(exposure=>[name+'   /   '+exposure+' EV',{...base,stock,exposure,strength:1},t])),'818x877')
 for(let stock=6;stock<galleryStocks.length;stock++){
   const live={...base,diffusion:0,grain:0,stock,strength:stock===6?0:1}
   cubes45.push({id:'dye'+String(cubes45.length).padStart(2,'0'),label,live,t,size:'476x519',ext:'.png'})
 }
}
saveSet(resolve(root,'reproof.json'),JSON.stringify(cubes45,null,2))

const brick46={...rock45,stock:7,sun:.356,altitude:.273,exposure:.071,grain:.824,vermilion:1.28,diffusion:.574,amber:1.325}
const lift46=level({...roots45[2][1],stock:7,focal_mm:57.32,height:61.7,pan:-.115,rise:.185,yaw:.107,
  sun:.376,altitude:.226,dune_shift:4.81,grain:.817,exposure:.116,amber:1.364},14.36)
const arc46={...brick46,closeup:1,focal_mm:49.3,pan:.019,rise:.056,yaw:-.536,elevation:.458,grain:.61}
const angles46=[
 ['Threshing floor',{yaw:-.516,elevation:.314,height:28.91,pan:.029,rise:.062}],
 ['Cup',{yaw:-.738,elevation:.378,height:22.73,pan:.047,rise:.054}],
 ['Along the ridge',{yaw:-.322,elevation:.254,height:15.52,pan:.108,rise:-.013}],
 ['Shadows',{yaw:-.241,elevation:.617,height:16.8,pan:.14,rise:.059}],
 ['Down the throat',{yaw:-.691,elevation:.739,height:26.61,pan:.047,rise:.053}],
 ['One wall',{yaw:-1.298,elevation:.875,height:12.457,pan:.219,rise:.068}]]
const late46=[
 ['Red earth',{stock:7,sun:.389,altitude:.264}],
 ['Grazing',{stock:7,sun:-.293,altitude:.563}],
 ['Across',{stock:7,sun:-1.196,altitude:.776}],
 ['White rock',{stock:8,sun:-1.289,altitude:.628}],
 ['Backlight',{stock:8,sun:-.907,altitude:.291}]]
const arrival46=angles46.flatMap(([label,p])=>late46.map(([light,q])=>[label+'    /    '+light,{...arc46,...p,...q}]))
plan('arrivals',arrival46,'876x673')
const pulp46=angles46.map(([label,p],i)=>({label,t:0,live:{...arc46,...p,...late46[2][1],channel:34,grain:0,diffusion:0,dust_path_m:0,
  transport:0,reflection:0,mineral_depth:0,exit_dye:0,vermilion:0,rim_gain:0,brow_gain:0},id:'part'+i,size:'876x673',ext:'.png'}))
saveSet(resolve(root,'openproof.json'),JSON.stringify(pulp46,null,2))
const negative46={rays:14,reflection_rays:14,samples:8,subpixel:1}
const front46=[
 ['oxide','The first lift',{...brick46,...negative46},'2616x2736'],
 ['claybank','Above the bank',{...lift46,...negative46},'2616x2736'],
 ['indigo','Last light',{...brick46,stock:11,sun:.636,altitude:.176,exposure:-.16,grain:.753,...negative46},'2616x2736']]
prints(front46)

const inserts46=[
 ['The three rows',{...arc46,...angles46[3][1],...late46[2][1],height:14.95,pan:.072,rise:.041,exposure:.142}],
 ['The rolled lip',{...lift46,height:18.12,rise:.917,pan:.19,yaw:.025,elevation:-.042,focal_mm:63.2,sun:.282,altitude:.362}],
 ['The far tongue',{...brick46,stock:11,closeup:1,height:16.96,yaw:-.39,elevation:.21,pan:-.229,rise:.288,
   sun:.712,altitude:.263,focal_mm:64.11,exposure:-.082}]]
saveSet(resolve(root,'insets.json'),JSON.stringify(inserts46.map(([label,p],i)=>({
  id:'inset'+i,label,live:{...p,...negative46,samples:6,grain:.76},size:'2616x1272',ext:'.png',t:0
})),null,2))

const burst47=level({...brick46,action:1,height:69.21,focal_mm:45.14,pan:-.135,rise:.129,yaw:-.071,sway:.83,inertia:.81,sun:.556,altitude:.272,
  curtain:1,throw_m:23.5,tear:.78,fines:.126,dust_height_m:2.38,dust_path_m:72,wind_x:-2.051,wind_z:.613,opacity:1.72,grain:.521,
  foredune:.571,dune_shift:-11.35,shutter:.012,exposure:.068},11.86)
const witness47={...burst47,rays:2,reflection_rays:2,diffusion:0,grain:0}
const silhouette47={dust_path_m:0,dust:0,transport:0,reflection:0,exit_dye:0,brow_gain:0,rim_gain:0,vermilion:0,mineral_depth:0,channel:68,
  samples:1,subframe:1,grain:0,diffusion:0,rays:1,reflection_rays:1}
function gates(name,frames,size){
 saveSet(resolve(root,name+'.json'),JSON.stringify(frames.map(([label,live,t],i)=>({
   label,live:{...live,...silhouette47},t,size,id:name+String(i).padStart(3,'0'),ext:'.png'
 })),null,2))
}
gates('panproof',Array.from({length:44},(_,i)=>['Breach',burst47,(32+i*2)/24]),'665x351')
const log47=[]
function record47(caseName,p,t,dumps){
 for(const dump of dumps.split(' '))log47.push({label:caseName,id:'fan'+String(log47.length).padStart(2,'0'),live:{...witness47,...p},t,size:'409x257',dump,ext:'.png'})
}
record47('Independent',{curtain:0},2.744,'Flights')
record47('High',{},2.744,'Flights LandingGrid SandPatch AirGrains DustDensity Pebbles HazeField')
record47('Turn',{yaw:.764},2.163,'Flights AirGrains')
record47('Ground',{},1.783,'AirGrains')
record47('Return',{},4.118,'AirGrains')
record47('Fine',{fines:1},2.744,'Flights DustDensity Pebbles HazeField')
record47('Dry',{fines:0},2.744,'Flights DustDensity Pebbles HazeField')
record47('Loose',{tear:0},2.744,'Flights')
record47('Lift',{throw_m:17.35},2.744,'Flights')
record47('Again',{},2.744,'Flights LandingGrid AirGrains')
saveSet(resolve(root,'fanproof.json'),JSON.stringify(log47,null,2))
const times47=[1.426,1.882,2.463,3.118,3.794,4.22]
const splays47=[['Independent',{curtain:0}],['Lifting',{tear:0}],['Breaking',{}],['Torn',{tear:1.464,fines:.059}]]
plan('curtains',times47.flatMap(t=>splays47.map(([name,p])=>[t+' s    /    '+name,{...burst47,...p},t])),'972x513')
plan('ribbons',[.0,.39,.751,1.11,1.5].flatMap(tear=>[12.83,18.4,24.1,29.7].map(throw_m=>[tear+'    /    '+throw_m+' m',{...burst47,tear,throw_m},2.94])),'1008x531')
plan('cataract',[0,.083,.238,.64,1].flatMap(fines=>[1.728,2.153,2.834,3.673].map(t=>[fines+' fine    /    '+t+' s',{...burst47,fines,throw_m:27.2,tear:1.013,sun:1.083},t])),'944x531')
const foot47=level({...burst47,pan:-.648,rise:-.129,height:29.3,yaw:.284,focal_mm:42.71,foredune:0,stock:8,tear:1.023,fines:.094},7.21)
plan('rind',[1.772,2.261,2.618,3.055,3.72,4.028].flatMap(t=>[0,.443,.78,1.478].map(sun=>[t+' s    /    '+Math.round(sun*57.296)+' deg',{...foot47,sun},t])),'906x601')
plan('fragile',[1.689,2.174,2.669,3.063].flatMap(t=>[0,.01,.021,.034,.0416].map(shutter=>[t+' s    /    '+Math.round(1000*shutter)+' ms',{...foot47,shutter,cloud_view:4},t])),'781x469')

function logTables(name,base,cases,size){
 // A readback can otherwise replace the shell of a still in another study.
 const jobs=cases.flatMap(([label,p,t,fields])=>fields.split(' ').map(dump=>({
    label,live:{...base,...p},t,size,dump,storage:'zstd',ext:'.png'
 })))
 saveSet(resolve(root,name+'.json'),JSON.stringify(jobs.map((j,i)=>({...j,id:name+String(i).padStart(3,'0')})),null,2))
}
const winnow48={...burst47,winnow:.375,settle_mps:6.7,wind_x:-3.61,wind_z:1.317}
const edges48={...foot47,tear:.906,throw_m:24.17,winnow:.4375,settle_mps:6.71,wind_x:-3.61,wind_z:1.317}
const stress48={throw_m:30,impulse:1.32,winnow:1,wind_x:-6.92,wind_z:-5.75}
logTables('liftproof',{...witness47,winnow:.375,settle_mps:6.7,wind_x:-3.61,wind_z:1.317},[
 ['Unbroken',{winnow:0},3.044,'Flights'],
 ['Mixed',{},3.044,'Flights LandingGrid AirGrains DustDensity Pebbles'],
 ['Roll',{yaw:1.1},2.101,'Flights AirGrains'],
 ['Start',{},1.383,'AirGrains'],
 ['Drop',{},4.131,'AirGrains'],
 ['Powder',{fines:1},3.044,'Flights Pebbles DustDensity'],
 ['Drift',{wind_x:5.08},3.044,'Flights AirGrains LandingGrid'],
 ['Slow',{settle_mps:4},3.044,'Flights AirGrains LandingGrid'],
 ['Fast',{settle_mps:12},3.044,'Flights AirGrains LandingGrid'],
 ['Low',{...stress48,settle_mps:4},6.998,'Flights AirGrains LandingGrid'],
 ['High',{...stress48,settle_mps:12},6.998,'Flights AirGrains LandingGrid'],
 ['Half',{winnow:.5},3.044,'Flights'],
 ['Quarter',{winnow:.25},3.044,'Flights'],
 ['Return',{},3.044,'Flights LandingGrid AirGrains']
],'387x229')
const instants48=[1.735,2.258,2.731,3.123,3.755,4.305]
plan('winnow',instants48.flatMap(t=>[0,.225,.375,.625,1].map(winnow=>[t+' s    /    '+100*winnow+' %',{...winnow48,winnow},t])),'854x457')
plan('embers',[2.054,2.573,3.178,3.81,4.55].flatMap(t=>[4,6.7,9.4,12].map(settle_mps=>[t+' s    /    '+settle_mps+' m/s',{...edges48,settle_mps},t])),'983x656')
plan('eddy',[-6.5,-3.2,0,3.2,6.5].flatMap(wind_x=>[2.089,2.683,3.427,4.15].map(t=>[wind_x+' m/s    /    '+t+' s',{...winnow48,winnow:.584,wind_x,wind_z:.025,stock:11,exposure:.18},t])),'922x499')
plan('separate',[1.517,2.038,2.629,3.248,4.059,4.682].flatMap(t=>[[0,'Print'],[3,'Powder'],[4,'Clods'],[9,'Extinction']].map(([cloud_view,name])=>[t+' s    /    '+name,{...edges48,sun:1.142,cloud_view},t])),'913x607')

const cross49={...winnow48,...stress48,wind_x:-1.336,wind_z:-2.37,settle_mps:12,closeup:2,pan:-.031,rise:.123,elevation:.156,yaw:-1.378,
  focal_mm:40.78,height:22.7,reach:14.47,bias:.493,sun:1.94,altitude:.352,intake_dust:.81,grain:.332,foredune:0}
const flow49=['Low','High','Until','After','At','Wide','Dark','Left','North','Overlap','Dive','Only','Noon']
const through49=[
 [{...stress48,settle_mps:4},6.998],[stress48,6.998],[{},6.999],[{},7.001],[{},7.19],[{intake_cell:.85},7.19],[{intake_dust:0},7.19],
 [{wind_x:-4.116,wind_z:-.287},7.14],[{wind_x:-6.75,wind_z:4.91},7.14],[{wind_x:-1.,wind_z:-1.81},7.286],[{action:3,saltation:0},7.19],
 [{},8.51],[{altitude:1.119,sun:.187},7.19]]
logTables('veilproof',{...cross49,cloud_view:10,grain:0,diffusion:0,rays:2,reflection_rays:2},
 through49.map(([p,t],i)=>[flow49[i],p,t,'HazeField DustDensity AirGrains']),'383x241')
const angles49=[['West',-1.336,-2.37],['East',-4.116,-.287],['South',-6.75,4.91],['North',-1.,-1.81]]
plan('twilight',[6.783,6.999,7.104,7.221,7.353,7.567].flatMap(t=>angles49.map(([name,wind_x,wind_z])=>[
 t+' s    /    '+name,{...cross49,wind_x,wind_z,cloud_view:11},t])),'939x581')
plan('handful',[6.16,6.712,7.145,7.51,8.235,9.178].flatMap(t=>[[-1.378,.156],[-2.572,.244],[-.727,.178],[.318,.567]].map(([yaw,elevation])=>[
 t+' s    /    '+Math.round(yaw*57.296)+' deg',{...cross49,yaw,elevation},t])),'984x608')
function edge49(t){
 const u=Math.max(0,Math.min(1,(t-5.86)/1.36)),lock=u*u*(3-2*u)
 const height=64.75-17.25*lock
 return level({...cross49,closeup:0,pan:-18/height,rise:(4.94-11*lock)/height,yaw:-.136,height,focal_mm:52.62},15.27)
}
gates('fallproof',[5.757,6.068,6.312,6.462,6.699,6.954,7.161,7.281,7.528,7.732,8.377].flatMap(t=>[1,3].map(action=>[
  action===1?'Feed':'Dive',{...edge49(t),action},t])),'624x344')
plan('twoholes',[5.757,6.462,6.954,7.281,7.732,8.377].flatMap(t=>[[1,'Feeding',0],[1,'Suspended',3],[3,'Diving',0],[3,'Suspended',3]].map(([action,name,cloud_view])=>[
 t+' s    /    '+name,{...edge49(t),action,cloud_view},t])),'954x526')

const cling50={...winnow48,winnow:.447,runoff:1,glide:.81,cling:.7,carry:.32,wind_x:-2.95,wind_z:.67,tear:.607,fines:.079,sun:.773,shutter:1/48}
const base50={...cling50,rays:2,reflection_rays:2,grain:0,diffusion:0}
logTables('pinproof',base50,[
 ['Loose',{runoff:0},2.5,'Flights AirGrains'],
 ['Early',{},2.,'Shell AirGrains'],
 ['Before',{},2.5-1/48,'AirGrains'],
 ['Main',{},2.5,'Flights LandingGrid Shell AirGrains Pebbles DustDensity'],
 ['After',{},2.5+1/48,'AirGrains'],
 ['Up',{},2.875,'Shell AirGrains'],
 ['Down',{},3.25,'Shell AirGrains'],
 ['Again',{yaw:.933},2.5,'AirGrains Flights'],
 ['Slide',{glide:0},2.5,'Flights AirGrains'],
 ['Gone',{cling:0},2.5,'Flights LandingGrid'],
 ['Heavy',{cling:1.25,glide:1,carry:.62},2.5,'Flights LandingGrid'],
 ['Half',{runoff:.5},2.5,'Flights AirGrains'],
 ['Return',{},2.5,'Flights AirGrains LandingGrid']
],'381x219')
const strip50=[1.932,2.296,2.627,3.061,3.537,4.123]
plan('robes',strip50.flatMap(t=>[[0,0],[1,0],[1,.515],[1,1]].map(([runoff,glide])=>[
 t+' s    /    '+(runoff?'Glide '+glide:'Release'),{...cling50,runoff,glide},t])),'988x537')
const neck50={...cling50,eye_m:11.83,height:27.6,closeup:1,yaw:-.426,elevation:0,rise:-.088,pan:0,focal_mm:43.8,sun:1.096}
const across50={...neck50,rise:-.193,height:33}
const loose50={...neck50,height:26.41,yaw:1.113,eye_m:13.74,rise:-.223,cling:.558,glide:.73,winnow:.42,sun:1.067,stock:7}
const tug50=[2.257,2.923,3.716,4.423]
logTables('railproof',{...silhouette47},[
 ...strip50.flatMap((t,i)=>[
  ['Face'+i,neck50,t,'ViewFrame Shell'],['Left'+i,{...across50,yaw:-.384},t,'ViewFrame'],
  ['Right'+i,{...across50,yaw:1.11},t,'ViewFrame']]),
 ...tug50.map((t,i)=>['Coat'+i,loose50,t,'ViewFrame Shell']),
 ['Free',{...neck50,eye_m:-1},strip50[2],'ViewFrame'],
 ['Out of reach',{...neck50,eye_m:139,height:3},strip50[2],'ViewFrame']
].map(([s,p,t,f])=>[s,{...p,...silhouette47},t,f]),'351x231')
plan('raised',strip50.flatMap(t=>[.26,.55,.87,1.23].map(cling=>[
 t+' s    /    '+cling+' hold',{...neck50,cling},t])),'938x657')
plan('traces',strip50.flatMap(t=>[[-.384,0],[-.384,12],[1.11,0],[1.11,12]].map(([yaw,cloud_view])=>[
 t+' s    /    '+(cloud_view?'Tracks':'Print'),{...neck50,yaw,cloud_view,rise:-.193,height:33},t])),'904x596')
plan('loosecoat',tug50.flatMap(t=>[0,.19,.37,.58,.835].map(carry=>[
 t+' s    /    '+carry+' speed',{...loose50,carry},t])),'761x525')

const gust51={...cling50,drainage:1,glide:.916,cling:.638,carry:.281,tear:.83,winnow:.484}
const inner51={...neck50,...gust51,height:32.61,closeup:1,yaw:.872,eye_m:14.1,elevation:0,rise:-.208,pan:0,sun:1.182,stock:8}
const stern51={...inner51,yaw:-.371,sun:.485,rise:-.259,eye_m:14.36,stock:7}
logTables('runnelproof',{...gust51,...silhouette47},[
 ['Main',{},2.5,'RunoffSurface Runnels Flights LandingGrid Shell AirGrains'],
 ['Shift',{yaw:1.277,eye_m:13.8},2.5,'Flights AirGrains'],
 ['Up',{},3.25,'AirGrains'],
 ['Old',{drainage:0},3.25,'Flights'],
 ['Gripped',{glide:0},2.5,'Runnels Flights'],
 ['Wider',{shoulder:1.247},2.5,'Flights'],
 ['Later',{cling:1.05},2.5,'Runnels Flights'],
 ['Again',{},2.5,'Flights LandingGrid AirGrains']
],'351x227')
const moments51=[2.055,2.521,2.912,3.351,3.804,4.422]
plan('scree',[1.971,2.466,2.935,3.458,4.135].flatMap(t=>[[0,0],[0,12],[1,12],[1,0]].map(([drainage,cloud_view])=>[
 t+' s    /    '+(drainage?'Tangent':'Station')+(cloud_view?'    /    Tracks':''),{...stern51,drainage,cloud_view},t])),'994x705')
plan('rivulets',moments51.flatMap(t=>[0,.24,.53,.79,1].map(drainage=>[
 t+' s    /    '+drainage+' slope',{...inner51,drainage},t])),'827x565')
plan('pumice',moments51.flatMap(t=>[.37,.572,.784,1].map(repose=>[
 t+' s    /    '+repose+' friction',{...stern51,cloud_view:12,repose},t])),'834x554')
plan('ochre',moments51.flatMap(t=>[[7,.103],[7,1.136],[8,.642],[11,.986]].map(([stock,sun])=>[
 t+' s    /    '+papers[stock-7].name+' '+Math.round(sun*57.296)+' deg',{...gust51,stock,sun},t])),'1072x574')

const contact52={...gust51,reach:14.73,bias:.494,row_depth:2.74,jaw_load:.84,splay:.8,closeup:2,height:20.86,pan:-.037,rise:.139,
 eye_m:6.487,elevation:0,focal_mm:45.76,yaw:-1.335,sun:1.64,altitude:.362,stock:7,intake_dust:.436,foredune:0,grain:.386,saltation:1.33}
logTables('scoopproof',{...contact52,rays:2,reflection_rays:2,grain:0,diffusion:0},[
 ['Unloaded',{jaw_load:0},7.625,'SandPatch LandingGrid Sources Pressure AirGrains'],
 ['Main',{},7.625,'SandPatch Pressure JawPrint ForcedGrid LandingGrid Sources AirGrains'],
 ['Lighter',{jaw_load:.42},7.625,'Pressure JawPrint SandPatch'],
 ['Strain',{splay:.17},8.24,'Pressure JawPrint SandPatch'],
 ['Turn',{yaw:-2.54,sun:-1.951},7.625,'Pressure AirGrains'],
 ['Short',{reach:5.35},7.625,'Pressure JawPrint'],
 ['Long',{reach:15.98,jaw_load:1.4},7.625,'Pressure SandPatch'],
 ['Again',{},7.625,'SandPatch Pressure JawPrint AirGrains']
],'376x238')
const at52=[6.984,7.154,7.361,7.672,8.174,8.735,9.438,10.128]
plan('scoop',at52.flatMap(t=>[[0,0],[.84,0],[.84,13],[.84,14]].map(([jaw_load,cloud_view])=>[
 t+' s    /    '+(!jaw_load?'Control':cloud_view===13?'Pressure':cloud_view===14?'Surface':'Loaded'),{...contact52,jaw_load,cloud_view},t])),'912x617')
plan('debit',[7.163,7.349,7.722,8.32,9.056,9.582].flatMap(t=>[10.83,12.935,14.73,15.98].map(reach=>[
 t+' s    /    '+reach+' m',{...contact52,reach,cloud_view:13,grain:0,diffusion:0},t])),'860x614')
plan('dredge',[7.146,7.363,7.758,8.288,8.717,9.468].flatMap(t=>[0,.37,.84,1.42].map(jaw_load=>[
 t+' s    /    '+jaw_load+' load',{...contact52,yaw:-2.485,eye_m:7.316,stock:8,height:17.51,rise:.081,sun:.36,altitude:.41,jaw_load},t])),'952x613')
plan('basin',[6.981,7.343,7.653,8.113,8.556,9.133].flatMap(t=>[-2.92,-2.249,-1.586,-.894,-.208].map(yaw=>[
 t+' s    /    '+Math.round(yaw*57.296)+' deg',{...contact52,yaw,eye_m:3.884,height:14.63,focal_mm:35.46,rise:.15,sun:1.177,stock:8},t])),'803x547')

const planted53={...contact52,stance:1,bite_m:1.12,bank_turn:1.06}
const floor53={...planted53,eye_m:3.9,height:14.6,rise:.185,yaw:-1.43,stock:8,grain:.23,sun:1.38}
const bend53={...planted53,closeup:0,height:44.3,eye_m:7.1,elevation:.126,rise:-.112,pan:-.283,yaw:.239,focal_mm:42.71}
logTables('bearingproof',{...planted53,rays:2,reflection_rays:2,grain:0,diffusion:0},[
 ['Bare',{stance:0},8.25,'BurrowSpine JawPrint LandingGrid'],
 ['Main',{},8.25,'BurrowPlan BurrowSpine Pressure JawPrint SandPatch LandingGrid Shell'],
 ['Turn',{yaw:-2.44},8.25,'BurrowSpine Pressure JawPrint'],
 ['Short',{reach:5.35},7.5,'BurrowSpine JawPrint'],
 ['Long',{reach:15.98},9.125,'BurrowSpine JawPrint'],
 ['Low',{bite_m:.15},8.25,'Pressure JawPrint'],
 ['High',{bite_m:2.16},8.25,'Pressure JawPrint'],
 ['Unturned',{bank_turn:0},8.25,'BurrowSpine JawPrint'],
 ['Down',{action:3},9.25,'BurrowSpine'],
 ['Dive',{action:3,stance:0},9.25,'BurrowSpine'],
 ['Again',{},8.25,'BurrowPlan BurrowSpine Pressure JawPrint Shell']
],'368x234')
const beats53=[6.33,6.91,7.25,7.75,8.59,9.365,10.033,10.756]
plan('footing',beats53.flatMap(t=>[0,1].flatMap(stance=>[bend53,planted53].map((p,i)=>[
 t+' s    /    '+(stance?'Fitted':'Free')+(i?' jaw':' arch'),{...p,stance},t]))),'894x547')
plan('stops',[7.29,7.75,8.292,8.83,9.33,9.75].flatMap(t=>[.03,.62,1.12,1.67,2.21].map(bite_m=>[
 t+' s    /    '+bite_m+' m',{...planted53,bite_m,cloud_view:13,grain:0,diffusion:0},t])),'768x567')
plan('tines',[7.11,7.313,7.693,8.22,8.746,9.49].flatMap(t=>[0,.51,1.06,1.516].map(bank_turn=>[
 t+' s    /    '+Math.round(bank_turn*57.296)+' deg',{...floor53,bank_turn},t])),'923x616')
plan('heel',[7.012,7.493,8.3,9.18,9.78,10.488].flatMap(t=>[-2.517,-1.934,-1.188,-.552,.042].map(yaw=>[
 t+' s    /    '+Math.round(yaw*57.296)+' deg',{...planted53,yaw,eye_m:5.485,sun:1.207,height:17.2,rise:.147,focal_mm:41.3},t])),'826x525')

const brace54={...planted53,cushion_s:.32}
const under54={...floor53,cushion_s:.44,bite_m:.735,bank_turn:.509,eye_m:4.4,yaw:-1.617,height:18.71,rise:.132}
logTables('cushionproof',{...brace54,rays:2,reflection_rays:2,grain:0,diffusion:0},[
 ['Raw',{cushion_s:0},9.625,'Footing BurrowPlan JawPrint'],
 ['Free',{stance:0},9.625,'BurrowPlan'],
 ['Main',{},9.625,'Footing BurrowPlan BurrowSpine JawPrint'],
 ['Mild',{cushion_s:.16},9.625,'BurrowPlan JawPrint'],
 ['Long',{cushion_s:.53},9.625,'BurrowPlan JawPrint'],
 ['Half',{},9.604166667,'BurrowPlan BurrowSpine'],
 ['Turn',{bank_turn:.509,bite_m:.735,cushion_s:.44},8.5,'Footing BurrowPlan BurrowSpine JawPrint'],
 ['Fast',{bank_turn:.509,bite_m:.735},8.5,'BurrowPlan JawPrint'],
 ['Again',{},9.625,'Footing BurrowPlan BurrowSpine JawPrint']
],'358x220')
plan('brake',[8.826,9.118,9.312,9.5,9.625,9.75,9.96,10.159].flatMap(t=>[0,.16,.32,.53].map(cushion_s=>[
 t+' s    /    '+cushion_s+' s',{...bend53,cushion_s,height:37.6,rise:-.208,eye_m:4.1,pan:-.451,yaw:.085},t])),'874x492')
plan('hoist',[6.921,7.266,7.95,8.915,9.325,9.625,9.875,10.424].flatMap(t=>[0,.44].flatMap(cushion_s=>[0,13].map(cloud_view=>[
 t+' s    /    '+(cushion_s?'Lead':'Direct')+(cloud_view?' pressure':' jaw'),{...under54,cushion_s,cloud_view},t]))),'885x552')
plan('lowcave',[7.104,7.793,8.512,9.116,9.61,10.663].flatMap(t=>[-2.21,-1.899,-1.617,-1.312,-1.08].map(yaw=>[
 t+' s    /    '+Math.round(yaw*57.296)+' deg',{...under54,yaw,focal_mm:22.4,eye_m:2.164,stock:7,rise:.181,sun:.669,altitude:.298,opacity:1.367},t])),'838x545')

const throat55={...under54,siphon:1,throat_mps:19.2,ribbons:.72,grit:.56,eye_m:2.164,focal_mm:22.4,stock:7,rise:.181,sun:.669,altitude:.298,opacity:1.367}
const cut55={...throat55,eye_m:7.4,yaw:-1.899,focal_mm:39.5,height:29.2,rise:.266,grain:0,diffusion:0}
const inside55={...throat55,eye_m:3.57,yaw:-1.73,focal_mm:36.3,height:14.66,rise:.16,altitude:.347,grain:.19}
logTables('courseproof',{...throat55,rays:2,reflection_rays:2,grain:0,diffusion:0,shutter:1/48},[
 ['Main',{},8.875,'Sources Channels Passage AirGrains DustDensity Pebbles HazeField Shell SandPatch'],
 ['Previous',{},8.875-1/48,'Passage AirGrains'],
 ['Light',{grit:0},8.875,'Passage AirGrains DustDensity Pebbles HazeField'],
 ['NoMist',{grit:1},8.875,'Passage DustDensity Pebbles HazeField'],
 ['Silent',{saltation:0,grit:1},8.875,'Passage DustDensity Pebbles HazeField'],
 ['Lens',{yaw:-.71,sun:2.16},8.875,'AirGrains Passage'],
 ['Raw',{siphon:0},8.875,'Sources Passage SandPatch'],
 ['Half',{siphon:.5},8.875,'AirGrains Passage'],
 ['Late',{},9.625,'Shell Passage AirGrains'],
 ['Last',{},10.875,'Passage AirGrains'],
 ['End',{},11.8,'Passage AirGrains'],
 ['Dive',{action:3},8.875,'Passage'],
 ['Again',{},8.875,'Channels AirGrains Passage']
],'342x221')
const times55=[7.374,7.91,8.379,8.848,9.332,9.823,10.422,10.965]
plan('siphon',times55.flatMap(t=>[[0,0],[1,0],[1,17],[1,15]].map(([siphon,cloud_view])=>[
 t+' s    /    '+(!siphon?'Direct':cloud_view===15?'Cutaway':cloud_view===17?'At the lip':'Sections'),{...cut55,siphon,cloud_view},t])),'912x578')
plan('passage',[7.845,8.424,9.085,9.563,10.22,10.542].flatMap(t=>[11.4,15.2,19.2,24.7,32.5].map(throat_mps=>[
 t+' s    /    '+throat_mps+' mps',{...cut55,yaw:-.789,eye_m:4.35,cloud_view:16,throat_mps,pan:.012,height:32.82},t])),'756x517')
plan('streambed',[7.426,7.943,8.32,8.765,9.353,9.874].flatMap(t=>[0,.293,.56,.786,1].map(grit=>[
 t+' s    /    '+Math.round(grit*100)+' percent grit',{...throat55,grit},t])),'824x550')
plan('swathe',[7.643,7.985,8.362,8.771,9.225,9.628].flatMap(t=>[0,.35,.72,1].map(ribbons=>[
 t+' s    /    '+ribbons+' spread',{...inside55,ribbons},t])),'934x601')

const outward56={...throat55,mount:5,mark_x:0,mark_y:-6.9,mark_z:0,eye_m:-1,closeup:0,pan:0,rise:0,glint:.924,
 focal_mm:13.6,height:12.45,yaw:0,elevation:0,camera_roll:.18,grain:.41,grit:.817,exposure:.59,diffusion:.35,opacity:1.19,intake_dust:.327}
const awake56={...outward56,stock:7,focal_mm:15.46,exposure:.215,rim_gain:.71,rim_mm:169,grain:.39}
const optical56={...outward56,grain:0,diffusion:0,rays:2,reflection_rays:2}
logTables('axialproof',optical56,[
 ['Wide',{focal_mm:12},8.5,'ViewFrame BurrowSpine'],
 ['Long',{focal_mm:96},8.5,'ViewFrame'],
 ['Out',{mark_x:1.175,mark_z:-.734,mark_y:-12.063,yaw:.441,elevation:-.268},8.5,'ViewFrame'],
 ['Side',{mark_x:1.175,mark_z:-.734,mark_y:-12.063,yaw:-.741,elevation:.372},8.5,'ViewFrame'],
 ['Close',{mark_y:-.064},8.5,'ViewFrame'],
 ['Outside',{mark_y:8.11,yaw:3.14159},8.5,'ViewFrame'],
 ['Rewind',{focal_mm:12},3.124,'ViewFrame BurrowSpine'],
 ['Again',{focal_mm:12},8.5,'ViewFrame BurrowSpine']
],'393x257')
plan('iris',[2.083,2.741,3.322,3.89,4.462,5.518,6.418].flatMap(t=>[-13.36,-9.476,-5.831,-2.185].map(mark_y=>[
 t+' s    /    '+(-mark_y)+' m in',{...awake56,mark_y},t])),'856x671')
plan('noon',[3.1,3.656,4.863,5.541,6.367,7.171].flatMap(t=>[[-2.71,.97],[-1.73,.784],[-.33,.467],[.981,.41],[2.754,.718]].map(([sun,altitude])=>[
 t+' s    /    '+Math.round(sun*57.296)+' deg',{...awake56,mark_y:-7.92,focal_mm:13.54,sun,altitude},t])),'736x641')
plan('gullet',[7.294,7.79,8.113,8.461,8.986,9.438,9.927,10.671].flatMap(t=>[-12.316,-8.763,-4.451,-1.16].map(mark_y=>[
 t+' s    /    '+(-mark_y)+' m in',{...outward56,mark_y},t])),'873x643')
plan('gateway',[3.261,4.493,6.14,7.531,8.643,10.274].flatMap(t=>[0,1.571,3.142,4.712].map(a=>[
 t+' s    /    '+Math.round(a*57.296)+' deg',{...outward56,mark_x:2.4*Math.cos(a),mark_z:2.4*Math.sin(a),
  yaw:-.813*Math.cos(a),elevation:-.813*Math.sin(a),mark_y:-3.248,camera_roll:a>3.2?a-6.283:a,stock:8,sun:.997,exposure:.624},t])),'918x596')
plan('gatehouse',[7.343,7.802,8.469,8.938,9.632,10.457].flatMap(t=>[[0,0],[1,0],[1,17],[1,16]].map(([siphon,cloud_view])=>[
 t+' s    /    '+(!siphon?'Direct':cloud_view===17?'Lanes':cloud_view===16?'Depth':'Intake'),{...outward56,mark_y:-8.71,siphon,cloud_view,focal_mm:15.74},t])),'808x693')

const load57={...throat55,fill:1,gut_mps:11.4,muscle:.44,grit:.811,pulse:.61,stock:7,focal_mm:44.37,
  eye_m:3.5,height:52.22,closeup:0,pan:-.34,rise:-.041,yaw:.472,altitude:.33,sun:1.29,clarity_m:101}
const arch57={...load57,height:33.25,pan:-.58,rise:-.163,eye_m:6.1,yaw:.359,focal_mm:29.7}
const tone57={...load57,eye_m:13.42,height:38.22,focal_mm:61.78,rise:-.182,yaw:.088,pan:-.49,sun:-.46,stock:8}
const meal57=[['First',{},9.5],['Crest',{},10.875],['Late',{},12.25],['Fast',{gut_mps:21.84,throat_mps:34,muscle:.81},13],
 ['Narrow',{gut_mps:6.35,shoulder:.714,muscle:.86,flatten:.172,chine:.213},11.64],['Split',{siphon:.414,fill:.72},11.72]]
logTables('volumeproof',{...load57,rays:2,reflection_rays:2,grain:0,diffusion:0},[
 ['Bank',{},8.6875,'Sources Meal Passage'],
 ...meal57.flatMap(([name,p,t])=>[
    [name+' empty',{...p,fill:0},t,name==='Crest'?'Shell AirGrains Passage SandPatch':'Shell'],
    [name,p,t,name==='Crest'?'Shell Meal Girth Swept Correction Passage SandPatch AirGrains':'Shell Meal Girth Swept Correction']
 ]),
 ['Dive',{action:3},9.25,'Shell Meal Correction'],
 ['Dive empty',{action:3,fill:0},9.25,'Shell'],
 ['Again',{},10.875,'Shell Meal Girth Swept Correction']
],'342x208')
const clock57=[9.16,9.672,10.166,10.639,11.079,11.61,12.15,12.843]
plan('belly',clock57.flatMap(t=>[[0,0],[1,0],[1,69]].map(([fill,channel])=>[
 t+' s    /    '+(!fill?'Empty':channel?'Change':'Loaded'),{...load57,fill,channel,grain:.21},t])),'1027x561')
plan('pushon',[9.667,10.133,10.462,10.86,11.312,11.742,12.249,12.913].flatMap(t=>[6.12,8.36,11.4,15.72,21.19].map(gut_mps=>[
 t+' s    /    '+gut_mps+' mps',{...arch57,channel:69,gut_mps},t])),'748x459')
plan('girdle',[9.814,10.167,10.655,11.056,11.752,12.42].flatMap(t=>[0,.27,.65,1].map(muscle=>[
 t+' s    /    '+muscle+' contraction',{...tone57,gut_mps:8.72,muscle},t])),'896x571')
plan('chamber',[9.916,10.32,10.876,11.513,12.278,12.987].flatMap(t=>[.48,.762,1].flatMap(fill=>[0,69].map(channel=>[
 t+' s    /    '+Math.round(fill*100)+' pct'+(channel?' change':' print'),{...tone57,channel,fill,stock:7,yaw:-.156,rise:-.114,pan:-.522,eye_m:3.279,
  height:43.8,gut_mps:8.6,sun:1.194,grain:.29},t]))),'744x483')

const tags58=[102830,134164,113574]
const shutters58=[0,.01,1/48,.039]
const single58={...throat55,grit:.817,grain_mm:16,crumble:0,grain:0,diffusion:0,mount:6,mark_y:0,mark_z:0,eye_m:-1,
 closeup:0,height:2.84,focal_mm:113.6,yaw:0,elevation:0,pan:0,rise:0,camera_roll:0,cloud_view:18,rays:2,reflection_rays:2}
const indiv58=tags58.flatMap((mark_x,m)=>[0,1].flatMap(crumble=>shutters58.map((shutter,s)=>[
 'Arc'+m+'-'+crumble+'-'+s,{...single58,mark_x,shutter,crumble},8.875])))
const trials58=[...indiv58.map(row=>[...row,'ViewFrame']),...indiv58.slice(0,4).map(row=>[...row,'AirGrains']),
 ['Repeat',indiv58[0][1],8.875,'ViewFrame'],['Absent',indiv58[0][1],0,'ViewFrame']]
saveSet(resolve(root,'clumpproof.json'),JSON.stringify(trials58.map(([label,live,t,dump],i)=>({
 id:'clumpproof'+String(i).padStart(3,'0'),live,t,size:'742x516',ext:'.png',dump,label})),null,2))
plan('quintet',indiv58.map(([name,p,t])=>[
 (tags58.indexOf(p.mark_x)+1)+'   /   '+(p.crumble?'Five':'One')+'   /   '+Math.round(1000*p.shutter)+' ms',
 {...p,cloud_view:19,height:2.38},t]),'784x519')
const modes58=[[0,0],[9,0],[16,.84],[30,.84],[56,1]]
function size58(series,base){
 return series.flatMap(t=>modes58.map(([grain_mm,crumble])=>[t+' s   /   '+(!grain_mm?'Soft':grain_mm+' mm   /   '+(crumble?'Broken':'Whole')),
 {...base,grain_mm,crumble,shutter:1/48},t]))
}
plan('silt',size58([7.649,8.251,8.875,9.32,10.021],{...throat55,grit:.817}),'887x558')
plan('bread',size58([8.37,8.875,9.35,9.881,10.319],{...outward56,mark_y:-8.71,focal_mm:15.25}),'863x631')
plan('straw',size58([1.72,2.14,2.74,3.45,4.2],{...gust51,sun:1.136}),'930x512')

const seat59={...throat55,grit:.815,grain_mm:9,crumble:.29,shutter:.0138,sag_m:1.64,fill:1,gut_mps:11.4,muscle:.44,grain:.265}
const proof59={...seat59,rays:2,reflection_rays:2,grain:0,diffusion:0}
logTables('stringproof',proof59,[
 ['Bare',{sag_m:0},8.25,'Levers JawPrint Tension Shell'],
 ['Fine',{sag_m:.24},8.25,'Bearings Tension JawPrint'],
 ['Half',{sag_m:.57},8.25,'Bearings Tension JawPrint'],
 ['Mid',{sag_m:1.16},8.25,'Bearings Tension JawPrint'],
 ['Main',{},8.25,'Levers Bearings Tension JawPrint Pressure ForcedGrid Shell'],
 ['First',{},7.58333333333,'Shell'],['Last',{},9.125,'Shell'],
 ['Loose',{sag_m:4.21},8.25,'Bearings Tension JawPrint'],
 ['Dive',{action:3},8.25,'Shell Bearings'],
 ['Old',{sag_m:0,action:3},8.25,'Shell'],
 ['Again',{focal_mm:90,yaw:-.8},7.95,'Bearings Tension JawPrint Pressure'],
 ['Empty',{jaw_load:0},8.25,'Tension Pressure']
],'371x217')
const fits59=[0,.24,.57,1.16,1.64,4.21]
const bed59=[7.188,7.594,8.241,8.742,9.209,9.83]
plan('tether',bed59.flatMap(t=>fits59.map(sag_m=>[t+' s   /   '+(sag_m?sag_m+' m':'Free'),{...seat59,sag_m},t])),'789x537')
plan('spokes',bed59.flatMap(t=>fits59.map(sag_m=>[t+' s   /   '+(sag_m?sag_m+' m':'Free'),
 {...seat59,sag_m,cloud_view:13,grain:0,diffusion:0,yaw:-1.76,height:27.35,focal_mm:25.68,eye_m:18.15,rise:.078},t])),'715x545')
plan('bankeye',[7.173,7.531,8.103,8.711,9.334,10.266].flatMap(t=>[-2.24,-1.795,-1.414,-.95].map(yaw=>[
 t+' s   /   '+Math.round(57.296*yaw)+' deg',{...seat59,eye_m:1.638,yaw,rise:.231,focal_mm:24.52,height:15.85,stock:8,exposure:.12,sun:1.139},t])),'987x590')

const stain60={...seat59,sag_m:1.16,yaw:-1.819,eye_m:1.677,pan:-.048,rise:.179,height:20.75,focal_mm:26.2,stock:7,
 sun:.761,grain_mm:9,crumble:.22,shutter:.013,grit:.79,gut_mps:8.6,muscle:.61,dry_s:.6,crust:1.264}
const detail60={...stain60,closeup:0,mount:1,mark_x:153.2,mark_y:407.44,eye_m:-1,pan:0,rise:0,
 yaw:.11,elevation:-.09,focal_mm:62,height:.84,cards:2,lamp_grid:2,lamp_turn:-.35,lamp_power:1.2,
 exchange:0,reflection:0,blush:0,transport:0,dust_path_m:0,exit_dye:0,mineral_depth:0,rim_gain:0,brow_gain:0,
 vermilion:0,grain:0,diffusion:0,strength:0,exposure:0}
logTables('siltproof',{...detail60,cards:0,channel:70,rays:2,reflection_rays:2},[
 ['Early',{},6.74,'FilmState'],['Partial',{},8.873,'Touch FilmState'],['Raised',{},11.25,'FilmState'],
 ['Last',{},12.45,'FilmState'],['Swift',{dry_s:.036},11.25,'FilmState'],['Slow',{dry_s:5.6},11.25,'FilmState'],
 ['Trace',{dry_s:0},8.873,'ContactLog FilmState'],['Throw',{action:3},8.873,'Touch FilmState'],
 ['Return',{mark_x:30,focal_mm:141},8.873,'Touch FilmState'],['Clean',{crust:0},11.25,'FilmState']
],'233x181')
const addr60=[153.2,151.71,1.2,30.89,53.2,64.25,74.1,81.73]
plan('smear',addr60.flatMap(mark_x=>[399.54,404.61,409.5,414.4,423.83].map(mark_y=>[
 'Column '+mark_x+'   /   '+mark_y,{...detail60,mark_x,mark_y,height:1.57,channel:70},11.125])),'558x418')
plan('stubble',addr60.flatMap(mark_x=>[399.54,404.61,409.5,414.4,423.83].map(mark_y=>[
 'Column '+mark_x+'   /   '+mark_y,{...detail60,mark_x,mark_y,height:1.57},11.125])),'715x485')
plan('scrubbing',[7.444,8.103,8.731,9.264,9.823,10.375,10.895,11.64].flatMap(t=>[[7,0],[8,0],[7,70]].map(([stock,channel])=>[
 t+' s   /   '+(channel?'Deposits':papers[stock-7].name),{...stain60,stock,channel},t])),'1210x698')
const grains60={...detail60,mark_x:152.359,mark_y:407.372,height:.075,cards:1,lamp_grid:3,lamp_turn:.2,crust:1.151,lamp_power:1.1}
const decays60=[['Bare',{crust:0}],['Trace',{dry_s:0}],['Wet',{dry_s:3.16}],['Half',{dry_s:.817}],['Dry',{dry_s:.34}]]
const spans60=[2.62,.856,.264,.086,.0262]
plan('salts',spans60.flatMap(height=>decays60.map(([label,p])=>[
 (height*1000).toFixed(1)+' mm   /   '+label,{...grains60,...p,height},11.31])),'865x571')
plan('whetstone',[[152.36,407.37],[69.16,403.539],[29.36,409.64],[55.38,352.772],[148.33,413.87]].flatMap(([mark_x,mark_y])=>[10.97,11.25,11.64,12.21,12.843].map(t=>[
 mark_x+'   /   '+t+' s',{...grains60,mark_x,mark_y,height:.388,cards:2,lamp_turn:-.713},t])),'765x518')
plan('mica',spans60.flatMap(height=>[0,2,3,4,71,72].map((channel,j)=>[
 (height*1000).toFixed(1)+' mm   /   '+['Rake','Colour','Normal','Rough','Binder','Relief'][j],
 {...grains60,height,cards:3,channel,mark_x:69.162,mark_y:403.539,dry_s:.427},11.31])),'691x504')

const bands61=[6,7].flatMap(channel=>[19,147,28597].map(seed=>[channel,seed]))
saveSet(resolve(root,'fieldproof.json'),JSON.stringify([...bands61,bands61[0]].map(([channel,seed],i)=>({
 label:'Period '+channel+'   /   '+seed,id:'pitch'+i,live:{flat:1,seed,channel,width_mm:channel===6?384:48},
 t:0,size:'960x960',ext:'.png'})),null,2))
plan('abrasive',[1496,480,155,48,24,12].flatMap(width_mm=>[-1,1,.53,.18,0].map(wet_sand=>[
 width_mm+' mm   /   '+(wet_sand<0?'Control':Math.round(100*wet_sand)+' wet'),
 {...velvet33,specimen:2,flat:1,width_mm,crust:1,wet_sand,rig:1}])),'767x543')
plan('emery',[77,24,12].flatMap(width_mm=>[1,0].flatMap(wet_sand=>[0,1,2,3,4].map(channel=>[
 width_mm+' mm   /   '+(wet_sand?'Wet':'Dry')+'   /   '+['Rake','Colour','Normal','Rough','Film'][channel],
 {specimen:2,flat:1,width_mm,crust:1.24,wet_sand,rig:1,channel,...velvet33}]))),'761x516')
plan('crumb',spans60.flatMap(height=>decays60.map(([label,p])=>[
 (height*1000).toFixed(1)+' mm   /   '+label,{...grains60,...p,height},11.31])),'865x571')
plan('glazegrit',[[152.36,407.37],[69.16,403.539],[29.36,409.64],[55.38,352.772],[148.33,413.87]].flatMap(([mark_x,mark_y])=>[1,2,3,4].map(cards=>[
 mark_x+'   /   '+names30[cards-1],{...grains60,mark_x,mark_y,height:.064,cards,lamp_turn:-.713,dry_s:.515},11.237])),'922x618')
saveSet(resolve(root,'blendproof.json'),JSON.stringify([19,147,28597].flatMap(seed=>[8,2].map(channel=>({
 label:'Combined '+channel+'   /   '+seed,id:'overlay'+seed+'-'+channel,
 live:{flat:1,seed,channel,width_mm:12,wet_sand:0,crust:2,specimen:2,...velvet33},
 t:0,size:'960x960',ext:'.png'}))),null,2))
const scatter62={...stain60,cake_mm:20,dry_s:.33,shutter:.0162,grain_mm:11,glint:1.28}
const face62={...scatter62,eye_m:3.25,height:25.7,rise:.264,yaw:-1.948,pan:.029,sun:.918,focal_mm:29.76}
logTables('cakeproof',{...scatter62,rays:2,reflection_rays:2,diffusion:0,grain:0},[
 ['None',{cake_mm:0},11.235,'SandPatch Touch Flakes CrumbGrid CrumbMotes'],
 ['Main',{},11.235,'Harvest Flakes CrumbGrid SandPatch CrumbMotes Touch DustDensity Pebbles'],
 ['Rise',{},10.915,'CrumbMotes'],['Dusk',{},12.495,'CrumbMotes'],['Lens',{yaw:-.39,stock:8,aperture_mm:12},11.235,'Flakes CrumbMotes'],
 ['Close',{shutter:0,grain_mm:0},11.235,'Flakes DustDensity Pebbles'],
 ['Slow',{dry_s:1.42},11.235,'Flakes'],['Disabled',{dry_s:0},11.235,'Flakes'],
 ['Dive',{action:3},11.235,'Flakes'],
 ['Again',{},11.235,'CrumbGrid Flakes SandPatch CrumbMotes']
],'354x228')
const lift62=[9.77,10.182,10.493,10.72,10.946,11.203,11.501,12.418]
plan('shed',lift62.flatMap(t=>[0,6,20,40].map(cake_mm=>[
 t+' s   /   '+(cake_mm?cake_mm+' mm':'No lift'),{...face62,cake_mm},t])),'967x561')
plan('skyfall',lift62.flatMap(t=>[.116,.278,.64,1.25].map(dry_s=>[
 t+' s   /   '+dry_s+' s',{...face62,cloud_view:20,grain:0,diffusion:0,dry_s},t])),'846x519')
plan('trawl',[10.363,10.635,10.942,11.261,11.644,12.103].flatMap(t=>[-2.38,-2.038,-1.712,-1.34,-.857].map(yaw=>[
 t+' s   /   '+Math.round(57.296*yaw)+' deg',{...face62,stock:8,eye_m:3.49,yaw,sun:1.275,height:32.31,focal_mm:38.86,rise:.312},t])),'860x534')

logTables('rainproof',{...face62,rays:2,reflection_rays:2,grain:0,diffusion:0},[
 ['Main',{},13,'Flakes SandPatch Rain LateGrid LateBed CrumbMotes Shell FilmState'],
 ['Later',{},15.17,'CrumbMotes'],['Falling',{},18.881,'CrumbMotes'],['Long',{},23.77,'CrumbMotes'],
 ['End',{},53,'CrumbMotes Shell FilmState'],
 ['Slow',{dry_s:6},53,'Rain Flakes'],
 ['Dive',{action:3},53,'Rain LateGrid LateBed'],
 ['Again',{},17.4,'LateGrid LateBed Rain']
],'361x217')
const drops63=[13,13.74,14.54,15.59,16.89,18.73,21.138,26.14]
const sand63={...face62,stock:7,closeup:2,pan:-.083,rise:.296,sun:1.374,height:31.83,focal_mm:32.51,eye_m:1.72,shutter:.033,grain:.376}
plan('return',drops63.flatMap(t=>[-2.24,-1.783,-1.212,-.723].map(yaw=>[
 t+' s   /   '+Math.round(57.296*yaw)+' deg',{...sand63,yaw},t])),'956x553')
plan('drifting',drops63.flatMap(t=>[[-3.9,-1.37],[-.4,.31],[2.99,1.194],[6.37,2.24]].map(([wind_x,wind_z])=>[
 t+' s   /   '+wind_x+' m/s',{...sand63,yaw:-.785,wind_x,wind_z,cloud_view:20,diffusion:0,grain:0},t])),'792x513')
plan('remains',[[13,.33],[13.34,.33],[13.96,.33],[14.587,.33],[16.78,.33],[18.35,.33],[23.77,.33],[25.56,2.58]].flatMap(([t,dry_s])=>
 [0,11,22,40].map(cake_mm=>[t+' s   /   '+(cake_mm?cake_mm+' mm':'Bare'),{...sand63,yaw:-1.28,eye_m:1.68,height:18.4,
 focal_mm:38,rise:.14,cake_mm,stock:8,dry_s,sun:.82,grain_mm:14,shutter:.026,glint:1.49},t])),'871x506')

const ridges64=[-2.24,-1.783,-1.212,-.723]
const pocket64={...sand63,tripod_m:1.72,eye_m:-1}
const course64={...pocket64,mount:4,mark_x:-30,mark_z:21,mark_y:14,yaw:-1.893,rise:0,pan:0,height:36.8,focal_mm:27,grain_mm:9,opacity:1.69}
const passage64={...gust51,action:3,tripod_m:2.27,eye_m:-1,grain_mm:9,crumble:.22,shutter:.0146,
 camera_roll:0,sun:.415,altitude:.304,closeup:2,height:29.73,focal_mm:42.75,pan:.164,rise:.223,foredune:0}
const track64=[44206,50090,66378]
const pin64={...sand63,mount:6,tripod_m:-1,eye_m:-1,mark_y:0,mark_z:0,height:1.41,focal_mm:42,yaw:0,elevation:0,pan:0,rise:0,shutter:.019}
const meter64={rays:2,reflection_rays:2,diffusion:0,grain:0}
const tripod64=[1.72,.42,4.83,17.44]
const marks64=[3.42,6.65,7.45,8.64,10.49,11.13]
logTables('tripodproof',{...pocket64,...meter64},[
 ['Source',{tripod_m:-1,eye_m:1.72},13,'Shell'],
 ...ridges64.flatMap((yaw,j)=>[
    ['Datum'+j,{yaw,tripod_m:-1,eye_m:1.72},13,'ViewFrame'],
    ...tripod64.map((tripod_m,k)=>['Leg'+j+'-'+k,{yaw,tripod_m,camera_roll:.17*k},13,'ViewFrame']),
    ['Rail'+j,{yaw,eye_m:18.74},13,'ViewFrame']]),
 ...marks64.map((t,j)=>['Pass'+j,{...passage64,...meter64,yaw:-.861},t,'Shell ViewFrame']),
 ['Poles',{height:1,tripod_m:84},13,'ViewFrame'],
 ['Outside',{height:131,focal_mm:210,yaw:.54},13,'ViewFrame'],
 ['Packet',{...pin64,...meter64,mark_x:221184+track64[0],cloud_view:19},13,'ViewFrame CrumbMotes'],
 ['Grounded',{...pin64,...meter64,mark_x:221184+track64[0],cloud_view:19},18.3,'ViewFrame'],
 ['Repeat',{yaw:ridges64[0]},13,'ViewFrame']
],'382x236')
plan('tripod',ridges64.flatMap(yaw=>[.26,.85,1.72,4.68,11.3].map(tripod_m=>[
 Math.round(57.296*yaw)+' deg   /   '+tripod_m+' m',{...pocket64,tripod_m,yaw},13])),'842x513')
const turns64=[-2.866,-2.078,-1.364,-.64,.121]
plan('deluge',drops63.slice(0,6).flatMap(t=>turns64.map(yaw=>[
 t+' s   /   '+Math.round(57.296*yaw)+' deg',{...course64,yaw},t])),'979x586')
const descent64=[11.974,12.977,13.91,14.994,15.95]
plan('drizzle',descent64.flatMap(t=>track64.flatMap(i=>[0,19].map(cloud_view=>[
 i+'   /   '+t+' s',{...pin64,mark_x:221184+i,yaw:-1.218,elevation:.237,height:5.12,grain_mm:16,shutter:.023,
 opacity:2.62,cloud_view,stock:7,sun:.341},t]))),'640x480')
const under64=[6.47,6.78,7.06,7.497,7.894,8.416,9.184,10.254,11.103]
plan('vanish',under64.flatMap(t=>[-1.124,-.581,.041,.62].map(yaw=>[
 t+' s   /   '+Math.round(57.296*yaw)+' deg',{...passage64,yaw},t])),'952x554')

const back64={...course64,mark_y:17.89,mark_z:15.68,mark_x:-24.6,pan:-.063,height:42.43,yaw:-1.965,tripod_m:3.91,shutter:.023,glint:1.36,
 focal_mm:36.24,dust_path_m:115.66,dust:.699,stock:7,sun:1.155,altitude:.257}
plan('shower',[-2.331,-2.046,-1.733,-1.545,-1.388,-1.224].flatMap(yaw=>[.34,1.183,1.76,2.39,-2.962].map(sun=>[
 Math.round(yaw*57.296)+' deg   /   '+Math.round(sun*57.296)+' deg',{...back64,sun,yaw},13.164])),'878x613')
plan('pursuit',[11.914,12.3,12.95,13.662,14.449,15.61].flatMap(t=>track64.flatMap(i=>[0,19].map(cloud_view=>[
 i+'   /   '+t+' s',{...pin64,mark_x:221184+i,yaw:-1.218,elevation:.237,height:cloud_view===19?.735:4.14,grain_mm:12.7,shutter:.0314,
 opacity:2.9,cloud_view,stock:7,sun:.341},t]))),'621x481')

const entry65={...passage64,arch:.183,impact_m:13.34,kick:1.055,yaw:.157,wind_x:-2.11,wind_z:.78,
 fines:.154,tripod_m:1.88,sun:.69,altitude:.291}
const wide65={...entry65,closeup:0,height:41.76,pan:-.539,rise:-.171,yaw:.133,tripod_m:4.47,focal_mm:39.21}
const foot65={...entry65,height:16.68,pan:.077,rise:.112,yaw:.426,focal_mm:43.62,tripod_m:1.94}
const down65=[6.47,6.707,6.971,7.226,7.52,7.936,8.52,9.14]
const pair65=[160,171,187]
logTables('surgeproof',{...entry65,...meter64},[
 ['Old',{impact_m:0},7.86,'Flights Scour Pierce'],
 ['New',{},7.86,'Pierce Scour Flights LandingGrid SandPatch Pebbles DustDensity AirGrains'],
 ...pair65.flatMap(tick=>[tick,tick+1].map(k=>['Tick'+k,{},k/24,'Shell'])),
 ['Lens',{stock:8,sun:1.485,yaw:-.764,fines:.791},6.681,'Flights Pierce Scour'],
 ['Flat',{arch:-.26,reach:12.36},7.86,'Pierce Flights Scour'],
 ['Steep',{arch:.315,reach:8.75,impact_m:24,kick:1.45},7.86,'Pierce Flights Scour'],
 ['Feed',{action:1},7.86,'Pierce Scour'],
 ['Again',{},10.445,'Pierce Flights SandPatch LandingGrid']
],'351x217')
plan('sluice',down65.flatMap(t=>[0,4.16,13.34,23.5].map(impact_m=>[
 t+' s   /   '+(impact_m?impact_m+' m':'Timed'),{...entry65,impact_m},t])),'914x574')
plan('coil',down65.flatMap(t=>[0,13.34].flatMap(impact_m=>[0,21].map(cloud_view=>[
 t+' s   /   '+(impact_m?'Contact':'Timed')+(cloud_view?'   /   Age':''),{...wide65,impact_m,cloud_view},t]))),'956x564')
plan('punctures',down65.flatMap(t=>[-1.497,-.934,-.402,.139,.654].map(yaw=>[
 t+' s   /   '+Math.round(yaw*57.296)+' deg',{...foot65,yaw},t])),'831x493')
plan('sheetlight',[6.92,7.273,7.817,8.241,8.757,9.428].flatMap(t=>[-.484,.191,.549,.931,1.419].map(sun=>[
 t+' s   /   '+Math.round(sun*57.296)+' deg',{...entry65,yaw:-.274,sun,tripod_m:3.68,stock:8,fines:.096},t])),'895x526')

const sink66={...entry65,bed_passes:8}
const apron66={...sink66,tripod_m:5.618,mount:4,mark_x:-34.2,mark_y:3.971,mark_z:4.611,pan:0,rise:0,
 yaw:-.476,height:21.71,focal_mm:37.6,stock:7,grain_mm:13.26,crumble:.244}
const gate66={...apron66,mark_x:-19.3,mark_y:9.87,mark_z:1.1,height:36.87,tripod_m:7.83,yaw:.219,focal_mm:38.7}
logTables('bankproof',{...sink66,...meter64},[
 ['First',{bed_passes:1},7.86,'FirstFall Scour Flights BankError LandingGrid SandPatch'],
 ['Second',{bed_passes:2},7.86,'Scour BankError LandingGrid'],
 ['Fourth',{bed_passes:4},7.86,'Scour BankError LandingGrid'],
 ['Eighth',{},7.86,'FirstFall Scour Pierce Flights BankError LandingGrid SandPatch'],
 ['Lens',{yaw:1.473,tripod_m:13.6,sun:1.26,fines:.48},6.17,'BankError'],
 ['Flat',{arch:-.26,reach:12.36},8.3,'BankError'],
 ['Steep',{arch:.315,reach:8.75,impact_m:24,kick:1.45},7.86,'BankError'],
 ['Disabled',{action:1},7.86,'BankError'],
 ['Repeat',{},11.2,'BankError LandingGrid SandPatch']
],'344x216')
const pressure66=[6.775,6.987,7.223,7.467,7.674,7.896,8.241,8.652]
plan('excavate',pressure66.flatMap(t=>[1,2,4,8].map(bed_passes=>[
 t+' s   /   '+bed_passes+(bed_passes===1?' pass':' passes'),{...apron66,bed_passes},t])),'902x546')
plan('resettle',pressure66.flatMap(t=>[1,8].flatMap(bed_passes=>[0,21].map(cloud_view=>[
 t+' s   /   '+(bed_passes===1?'First':'Eighth')+(cloud_view?'   /   Age':''),{...gate66,cloud_view,bed_passes},t]))),'896x548')
plan('secondhole',[6.78,6.99,7.23,7.47,7.67,8.13].flatMap(t=>[-1.21,-.744,-.26,.17,.572,.884].map(yaw=>[
 t+' s   /   '+Math.round(yaw*57.296)+' deg',{...apron66,tripod_m:8.31,height:12.68,focal_mm:37.71,mark_x:-31.67,mark_y:2.047,
 mark_z:1.419,yaw,sun:.778,grain_mm:13.73,crumble:.39},t])),'724x508')

const moments67=[166,170,174,178,182,186,190,194,198,204,212,224]
function cutProof(name,base,extra=''){
 logTables(name,{...base,...meter64},[
  ['Ledger',{},7.5,'Flights'+extra],
  ...moments67.map(tick=>['Slice'+tick,{},tick/24,'Shell'])
 ],'344x220')
}
cutProof('throughproof',sink66)

const obstacle68={...sink66,ricochet_s:.62}
const side68={...gate66,ricochet_s:.62,tripod_m:8.311,yaw:.184,focal_mm:37.318,altitude:.294,grain:.47,shutter:.0164,tear:.72}
const floor68={...apron66,mark_x:-31.9,mark_z:2.9,mark_y:6.21,ricochet_s:.62,tripod_m:6.316,yaw:.551,height:28.19,focal_mm:37.152}
cutProof('deflectproof',obstacle68,' Detour BankError LandingGrid Scour Impulse')
logTables('midpointproof',{...obstacle68,...meter64},moments67.map(tick=>['Mid'+tick,{},(tick+.5)/24,'Shell']),'337x219')
logTables('reboundproof',{...obstacle68,...meter64},[
 ['Track',{},7.8579,'AirGrains ViewFrame Impulse'],
 ['Next',{},8.2471,'AirGrains'],
 ['Fast',{ricochet_s:.081},7.8579,'Flights Impulse'],
 ['Slow',{ricochet_s:1.84},7.8579,'Flights Impulse'],
 ['Dry',{action:1},7.8579,'Impulse'],
 ['Again',{fines:.638,sun:.561,stock:8},7.8579,'AirGrains Impulse']
],'332x214')
const splash68=[6.96,7.173,7.394,7.69,7.965,8.378,8.873,9.456]
plan('sidelong',splash68.flatMap(t=>[0,.127,.62,1.42].map(ricochet_s=>[
 t+' s   /   '+(ricochet_s?ricochet_s+' s':'Free'),{...side68,ricochet_s},t])),'929x584')
plan('weir',splash68.flatMap(t=>[0,.62].flatMap(ricochet_s=>[0,21].map(cloud_view=>[
 t+' s   /   '+(ricochet_s?'Deflected':'Free')+(cloud_view?'   /   Age':''),{...floor68,ricochet_s,cloud_view},t]))),'859x523')
plan('hem',[7.213,7.421,7.663,7.886,8.257,8.852].flatMap(t=>[-1.382,-.837,-.371,.172,.586].map(yaw=>[
 t+' s   /   '+Math.round(yaw*57.296)+' deg',{...floor68,tripod_m:4.428,sun:1.158,height:24.52,stock:7,tear:.322,
 ricochet_s:.384,shutter:.019,grain_mm:12.61,yaw},t])),'849x542')
plan('shunted',splash68.flatMap(t=>[.14,.62].flatMap(ricochet_s=>[21,22].map(cloud_view=>[
 t+' s    /    '+ricochet_s+' s    /    '+(cloud_view===21?'Age':'Contact'),{...floor68,ricochet_s,cloud_view},t]))),'903x548')

const release69={...obstacle68,plough_m:10.75}
cutProof('partingproof',release69,' Detour Impulse LandingGrid Scour')
logTables('intervalproof',{...release69,...meter64},moments67.map(tick=>['Inter'+tick,{},(tick+.5)/24,'Shell']),'341x221')
const opposite69={...floor68,yaw:-1.381,tripod_m:4.431,focal_mm:47,mark_x:-33.678,mark_z:1.15,height:26.498,sun:1.14,stock:7,grain_mm:13.18,crumble:.37}
const peak69=[7.09,7.342,7.573,7.875,8.144,8.395,8.684,9.128]
plan('parting',peak69.flatMap(t=>[0,1.2,5.47,10.75].map(plough_m=>[
 t+' s   /   '+(plough_m?plough_m+' m':'Closest'),{...opposite69,plough_m},t])),'865x555')
plan('sheets',peak69.flatMap(t=>[0,10.75].flatMap(plough_m=>[0,22].map(cloud_view=>[
 t+' s   /   '+(plough_m?'Curved':'Flat')+(cloud_view?'   /   Force':''),{...floor68,plough_m,cloud_view,yaw:-.045,height:27.68,tripod_m:7.32},t]))),'946x581')
plan('facing',[7.371,7.62,7.78,8.042,8.38,8.598].flatMap(t=>[-1.912,-1.486,-.92,.432,.913,2.426].map(yaw=>[
 t+' s    /    '+Math.round(yaw*57.296)+' deg',{...opposite69,yaw,height:23.166,tripod_m:6.97,plough_m:10.75,wind_x:2.65,wind_z:1.83,sun:.84,altitude:.498,stock:8},t])),'742x519')
logTables('polarprobe',{...release69,...meter64},[['Sweep',{},7.67,'Flank']],'338x220')

const span70={...gate66,ricochet_s:.62,plough_m:10.75,arch:.144,height:41.24,tripod_m:3.51,yaw:.074,mark_x:-15.79,
 mark_y:11.744,mark_z:1.1,focal_mm:41.51,sun:.916,exposure:.139,dune_shift:4.11}
const leaning70=[
 ['Still',{}],['Forward',{arch_bias:1}],['Back',{arch_bias:-1}],['Near',{arch_roll:.38}],['Far',{arch_roll:-.41}],
 ['Arrive',{arch_wave:1,arch_roll:-.227}],['Depart',{arch_wave:-1,arch_roll:.358}],
 ['Flat',{arch:-.28,arch_bias:.918,arch_roll:.44}],['Steep',{arch:.329,arch_bias:-.937,arch_roll:-.421}]
]
logTables('balanceproof',{...span70,...meter64},[
 ...leaning70.map(([name,p])=>[name,p,7.9127,'BurrowSpine Flights Impulse']),
 ['Rewind',{...leaning70[5][1],sun:1.31,stock:8},7.9127,'BurrowSpine Flights'],
 ['Feed',{action:1},7.9127,'BurrowSpine'],
 ['FeedAgain',{action:1,arch_wave:.8,arch_roll:-.16},7.9127,'BurrowSpine']
],'328x206')
plan('loadshift',leaning70.flatMap(([name,p])=>[6.294,6.754,7.524,8.309,9.376,10.234].map(t=>[
 name+'    /    '+t+' s',{...span70,...p,yaw:.153,height:46.41,eye_m:12.36,tripod_m:8.656,mark_y:14.23,focal_mm:32.58},t])),'799x481')
plan('loophole',leaning70.flatMap(([name,p])=>[-1.178,-.553,.171,.615,1.16].map(yaw=>[
 name+'    /    '+Math.round(yaw*57.296)+' deg',{...span70,...p,yaw,height:42.29,channel:1,tripod_m:8.47,sun:-1.115,altitude:.93,rays:4},7.538])),'764x526')
const swept70={...span70,arch:.219,arch_wave:.91,arch_bias:.061,arch_roll:-.343,mark_y:11.139,tripod_m:4.04,wind_x:1.383,wind_z:-.773,ricochet_s:.489}
plan('meanders',[6.062,6.457,6.795,7.454,7.869,8.5,9.622,10.871].flatMap(t=>[-.881,-.444,-.064,.487,.857].map(yaw=>[
 t+' s   /   '+Math.round(yaw*57.296)+' deg',{...swept70,yaw,height:38.87,sun:1.145,altitude:.223,stock:7},t])),'866x545')
plan('underpass',[-2.38,-1.859,-1.427,.779,1.441,2.179].flatMap(yaw=>[6.811,7.239,7.632,8.096,8.632,9.977].map(t=>[
 Math.round(yaw*57.296)+' deg   /   '+t+' s',{...swept70,yaw,mark_y:6.26,height:31.88,sun:.781,stock:8,tripod_m:6.428,arch_roll:.408},t])),'762x537')
const throat70={...swept70,yaw:-.444,sun:1.145,altitude:.223,stock:7,mark_x:-16.39,mark_y:14.704,eye_m:6.5,
 height:46.363,focal_mm:40.309,tripod_m:5.62,exposure:.17,grain:.524,diffusion:.673}
plan('needle',[5.981,6.214,6.464,6.689,7.148,7.613,8.295,9.348].flatMap(t=>[.183,.614,1.145,1.659].map(sun=>[
 t+' s    /    '+Math.round(sun*57.296)+' deg',{...throat70,sun},t])),'1031x649')

const ripples71={...throat70,shorten:.22,wave_m:24.5,wave_mps:10.3,wave_phase:1.04}
const test71=[
 ['Tall',{...gust51},3.612],
 ['Reverse',{...gust51,wave_mps:-12,wave_m:30},4.39],
 ['Short',{wave_m:12,shorten:.25},6.56],
 ['Passing',{},7.95],
 ['Peak',{arch_bias:1,arch_wave:0,wave_m:30,shorten:.25},8.738],
 ['Falling',{wave_m:16,wave_mps:-8.7},9.42],
 ['Meal',{...seat59,jaw_load:0},10.4]
]
logTables('pulseproof',ripples71,[
 ...test71.flatMap(([name,p,t])=>[
   [name+' free',{...p,...meter64,fill:0,shorten:0},t,'Shell Girth'],
   [name,{...p,...meter64,fill:0},t,'Shell BurrowSpine Girth']
 ]),
 ['Heavy',{...seat59,jaw_load:0,...meter64},10.4,'Shell Girth Correction Meal'],
 ['Return',{...meter64,stock:9,yaw:.66,fill:0},7.95,'Shell Girth']
],'347x219')
const pulses71=[6.297,6.847,7.282,7.75,8.176,8.514,8.926,9.262]
const motor71={...ripples71,eye_m:12.2,mark_y:12.69,height:48.45,mark_z:.21,yaw:.246,sun:.39}
plan('peristalsis',pulses71.flatMap(t=>[0,.22].flatMap(shorten=>[1,73].map(channel=>[
 t+' s   /   '+(shorten?'Shorten':'Hold')+(channel===73?'   /   Strain':''),{...motor71,shorten,channel},t]))),'918x572')
plan('rhythm',[[-11.47,24.5],[0,24.5],[10.3,24.5],[15,24.5],[10.3,12],[10.3,30]].flatMap(([wave_mps,wave_m])=>[6.666,7.05,7.442,7.849,8.196,8.677].map(t=>[
 wave_mps+' m/s   /   '+wave_m+' m   /   '+t+' s',{...motor71,channel:73,shorten:.245,wave_m,wave_mps},t])),'746x458')
plan('fathoms',[3.071,3.413,3.773,4.116,4.505,4.967].flatMap(t=>[0,.087,.169,.25].map(shorten=>[
 t+' s   /   '+Math.round(100*shorten)+'%',{...gust51,shorten,wave_m:26.8,wave_mps:10.31,wave_phase:-.73,stock:7,sun:1.038,
    eye_m:10.09,tripod_m:4.07,pan:-.096,rise:.151,height:66.923,yaw:-.146,closeup:0},t])),'747x713')
plan('propulsion',[6.54,6.742,7.054,7.766,8.039,8.485,8.862].flatMap(t=>[0,.122,.245].map(shorten=>[
 t+' s   /   '+Math.round(shorten*100)+'%',{...ripples71,shorten,eye_m:9.184,yaw:-.559,mark_y:12.93,height:41.831,stock:7,
   sun:.431,altitude:.197,arch_roll:.112,arch_wave:-.67},t])),'1080x644')

const curl72={...gust51,shorten:.144,wave_m:26.8,wave_mps:10.31,wave_phase:-.73,stock:7,eye_m:9.416,tripod_m:4.07,pan:-.144,
 rise:.163,height:61.96,yaw:-.114,closeup:0,foredune:.884,dune_shift:1.38,exposure:.026,focal_mm:47.42,
 grain:.681,grain_mm:9.8,shutter:.0172,crumble:.314,carry:.211,tear:.758,vermilion:1.38,altitude:.234}
const rests72=[
 ['First',3.214,{height:65.22,pan:-.077,yaw:-.191}],
 ['Bow',3.588,{height:63.18,pan:-.09,yaw:-.138}],
 ['Crest',3.803,{}],
 ['Weight',4.137,{pan:-.147,yaw:-.067}],
 ['Check',4.467,{pan:-.186,yaw:-.019}],
 ['Settle',4.896,{pan:-.162,yaw:-.124}]
]
const lamps72=[.126,.334,.513,.674,.818,1.031]
const blade72=rests72.flatMap(([name,t,p])=>lamps72.map(sun=>[name+'   /   '+Math.round(sun*57.296)+' deg',{...curl72,...p,sun},t]))
plan('rightlight',blade72,'773x773')
gates('rightmask',rests72.map(([name,t,p])=>[name,{...curl72,...p},t]),'773x773')
const walk72=[-.321,-.185,-.037,.146,.256,.37]
const angled72=walk72.flatMap(yaw=>lamps72.map(sun=>[Math.round(yaw*57.296)+' deg   /   '+Math.round(sun*57.296)+' deg',{...curl72,
 yaw,pan:-.137-.159*yaw,sun,shutter:.012,grain:.702,foredune:1.17,dune_shift:-4.24,altitude:.269,shorten:.129,carry:.17},3.917]))
plan('glabella',angled72,'741x806')
gates('glabellamask',angled72.filter((_,i)=>i%6===0),'741x806')
plan('backbone',[-.803,-.47,-.062,.451,.91,1.182].flatMap(yaw=>[.097,.461,.892,1.332].map(sun=>[
 Math.round(yaw*57.296)+' deg   /   '+Math.round(sun*57.296)+' deg',{...curl72,yaw,pan:-.11-.127*yaw,height:67,sun,
 altitude:.147,stock:5,grain:.447,foredune:1.01},3.787])),'741x808')

const pause73={...angled72[14][1],yaw:-.068,pan:-.114,height:60.873,rise:.157,eye_m:9.594,
 grain:.584,shutter:.016,grain_mm:10.1,foredune:1.16,dune_shift:-1.45,stock:7,sun:.523}
const rests73=[3.288,3.598,3.917,4.192,4.387,4.584]
const atten73=[0,.12,.326,.583,1]
const held73=rests73.flatMap(t=>atten73.map(ejecta=>[
 t+' s   /   '+Math.round(100*ejecta)+'%',{...pause73,ejecta},t]))
plan('sift',held73,'805x826')
gates('siftmask',held73.filter((_,i)=>i%5===0),'805x826')
saveSet(resolve(root,'siftproof.json'),JSON.stringify(rests73.flatMap((t,j)=>[
 {label:'Mask',live:{...pause73,...silhouette47},t},...atten73.map(ejecta=>({label:'Strength '+ejecta,
 live:{...pause73,ejecta,grain:0,diffusion:0},t}))
]).map((a,i)=>({...a,id:'speck'+i,size:'556x571',ext:'.png'})),null,2))
const veil73=[.079,.236,.523,.832]
plan('chaff',[7.21,11.38,16.75,22.91,28.86].flatMap(throw_m=>veil73.map(fines=>[
 throw_m+' m   /   '+Math.round(fines*100)+'% fine',{...pause73,throw_m,fines,ejecta:.492},3.917])),'812x835')
const stone73={...pause73,altitude:.238,exposure:-.025,grain:.706,amber:1.218,blush:1.563,dust_path_m:83,carry:.136,fines:.227,
 winnow:.49,opacity:1.321,glide:.87,ejecta:.12,throw_m:12.383,settle_mps:6.87,shutter:.0111}
const set73=[-.243,-.147,-.063,.017,.135,.218]
const shade73=set73.flatMap(yaw=>[.288,.412,.537,.661,.834].map(sun=>[
 Math.round(57.296*yaw)+' deg   /   '+Math.round(57.296*sun)+' deg',{...stone73,yaw,sun,pan:-.119-.095*yaw},3.971]))
plan('stillair',shade73,'887x916')
gates('stillmask',shade73.filter((_,i)=>i%5===0),'887x916')
const quick73={...pause73,altitude:.211,exposure:.087,grain:.608,throw_m:27.516,grain_mm:14.281,crumble:.384,fines:.39,
 winnow:.56,settle_mps:7.667,carry:.17,opacity:1.36,ejecta:.826,tear:.922,shutter:.018,backlight:1.36}
plan('flurries',[2.727,2.984,3.286,3.485,3.753,4.071].flatMap(t=>[-.329,-.166,.006,.222,.456].map(yaw=>[
 t+' s   /   '+Math.round(57.296*yaw)+' deg',{...quick73,yaw,sun:.48+.653*yaw,pan:-.111-.141*yaw,height:65.28,rise:.143},t])),'842x808')

const press73={samples:9,subpixel:1,rays:12,reflection_rays:12,grain:.678,shutter:.002}
const still73={...stone73,yaw:.014,pan:-.123,sun:.631,exposure:.051,eye_m:10.19,altitude:.249}
const rising73={...quick73,yaw:-.166,sun:.48-.653*.166,pan:-.111+.141*.166,height:65.28,rise:.143}
prints([
 ['sundial','The last light in the crease',{...still73,...press73},'2673x2757',3.971,.0077],
 ['spindrift','Spray breaks through the saddle',{...rising73,...press73},'2736x2628',3.485,.0145],
 ['overhang','A single tip above the bank',{...throat70,sun:1.145,...press73},'3072x1932',5.981,.0052]
])

const round74={flatten:0,chine:0,collar_m:0}
const plain74={relief:0,plating:0,lamellae:0,weathering:0,neck_wear:0}
const tests74=[
 ['Portrait',{}],['Rest',{shorten:0}],['Round',round74],['Still',{sway:0}],['Plain',plain74],
 ['Two axes',{chine:0}],['Three axes',{flatten:0}],['Flat collar',{collar_m:0}],['Straight seam',{twist:0}],['Light hip',{haunch:0}],
 ['Soft section',{flatten:.024,chine:-.085}],['Other side',{twist:-.599}],['Forward roll',{twist:1.32}],['Other keel',{chine:.227}],['Wide bend',{shoulder:1.125}],
 ['Soft impulse',{shorten:.061}],['Late impulse',{wave_phase:1}],['Early impulse',{wave_phase:-2.4}],['Slow beat',{wave_mps:6.42}],['Hard impulse',{shorten:.246}],
 ['Resting round',{...round74,shorten:0}],['Resting plain',{...plain74,shorten:0}],['Slack round',{...round74,sway:0}],['Resting still',{sway:0,shorten:0}],
 ['Unloaded',{...round74,...plain74,shorten:0,sway:0,haunch:0}]
]
const roots74=tests74.map(([name,p])=>[name,{...still73,...p},3.971])
gates('bendlinemask',roots74,'840x865')
logTables('bendlineproof',silhouette47,roots74.filter((_,i)=>[0,1,2,3,4,24].includes(i)).map(([label,p,t])=>[label,{...p,...silhouette47},t,'Shell ViewFrame BurrowSpine']),'840x865')
plan('rootstock',roots74.map(([name,p,t])=>[name,{...p,channel:1},t]),'840x865')

const length75=[29,35.5,44,56,74]
const activity75=[0,.036,.072,.129,.228]
const nape75=length75.flatMap(nape_m=>activity75.map(shorten=>[nape_m+' m    /    '+Math.round(shorten*100)+'%',{...still73,nape_m,shorten},3.971]))
gates('napemask',nape75,'826x852')
plan('napes',nape75,'826x852')
logTables('napeproof',silhouette47,nape75.filter((_,i)=>[3,12,16,22].includes(i)).map(([label,p,t])=>[
  label,{...p,...silhouette47},t,'Shell ViewFrame BurrowSpine FlightStamp']),'826x852')
const long75={...still73,nape_m:57.5,shorten:.063,shoulder:.837,chine:-.127,flatten:.059,collar_m:.319,haunch:.346,wave_phase:-2.562,neck_wear:.27}
const voices75=[
 ['Round',{...round74,haunch:.07}],
 ['Column',{shoulder:1.075,collar_m:-.231,flatten:.162}],
 ['Oval',{flatten:.243,chine:-.053,twist:.173}],
 ['Bow',{twist:.031,chine:.183,flatten:-.177}],
 ['Keel',{chine:-.251,flatten:.084,twist:1.042,haunch:.461}],
 ['Tendon',{}]
]
const bearing75=voices75.flatMap(([name,p])=>[29,39,48,57.5,68,81].map(nape_m=>[
  name+'   /   '+nape_m+' m',{...long75,...p,nape_m,pan:-.1},3.971]))
gates('reachmask',bearing75,'785x812')
plan('longmuscle',bearing75.map(([label,l,t])=>[label,{...l,channel:1},t]),'785x812')
const living75=[-.193,-.037,.05,.163,.31,.463].flatMap(bow=>[.08,.216,.392,.505,.606].map(pitch=>[
 Math.round(bow*57.3)+' deg   /   '+Math.round(pitch*57.3)+' deg',{...long75,bow,pitch,
 pan:-.084+.264*(bow+.054),height:68.394,rise:.121+.01*(.49-pitch),ejecta:.16},3.965]))
gates('leversmask',living75,'789x806')
plan('levers',living75,'789x806')

const sail75={...long75,pitch:.429,bow:.177,crown:-.622,bank:.231,travel:45.281,pan:-.044,
  lean:.891,eye_m:8.31,height:66.244,rise:.159,foredune:.928,shorten:.047,dune_shift:-8.2,sun:.526}
const helms75=[.726,.873,1.022,1.16,1.27].flatMap(lean=>[-.067,.057,.164,.26,.371].map(bow=>[
 Math.round(lean*57.3)+' deg   /   '+Math.round(bow*57.3)+' deg',{...sail75,lean,bow,pan:-.03+.29*(bow-.164)+.30*(lean-.873),
 height:67.53-11.257*(lean-.97)-11*(bow-.164),rise:.171-.058*(lean-.97)-.127*(bow-.164)},3.978]))
plan('helms',helms75,'836x862')
gates('helmsmask',helms75,'836x862')
const uprights75=[41,44,46,48].flatMap(travel=>[.698,.809,.925,1.041,1.179,1.288].map(lean=>[
 travel+' m   /   '+Math.round(lean*57.3)+' deg',{...sail75,travel,lean,pan:-.047+.27*(lean-.926)+.005*(travel-45),
 height:66.773-12.36*(lean-.955)+(travel-45),rise:.163-.09*(lean-.968)+.0068*(travel-45),
 shoulder:.741,chine:-.197,flatten:.113,twist:.312,collar_m:.073,haunch:.161,nape_m:48.254,bow:.208,crown:-.546,
  wave_phase:.617,stock:7,sun:.467,grain:.613,focal_mm:48.83,dune_shift:-5.51,foredune:.793},3.907]))
plan('uprights',uprights75,'832x863')
gates('uprightsmask',uprights75,'832x863')

const entry76={...helms75[23][1],tunnel_m:36}
const limit76={...entry76,lean:1.34,pitch:.55,travel:48,shoulder:1.14,haunch:.6,nape_m:61,shorten:.108}
const lead76={...helms75[9][1],tunnel_m:36}
const feed76={...scatter62,nape_m:53,tunnel_m:36,shorten:.066,wave_m:25,wave_mps:10.4,wave_phase:-.34}
const sink76={...swept70,nape_m:52,tunnel_m:36}
const drills76=[
 ['Short',{...entry76,tunnel_m:7},3.978],
 ['Long',entry76,3.978],
 ['Below',limit76,.125],
 ['Break',limit76,2.589],
 ['Top',limit76,3.495],
 ['Check',limit76,4.706],
 ['Load',feed76,9.176],
 ['Plunge',sink76,6.963],
 ['Arch',sink76,8.08],
 ['Gone',sink76,12.951],
 ['Other',{...limit76,lean:-1.22,crown:.46,bow:-.143},3.4],
 ['Again',{...entry76,stock:8,yaw:.252},3.978]
]
logTables('tunnelproof',{},drills76.map(([label,p,t])=>[label,{...p,...silhouette47},t,'Shell BurrowSpine Girth']),'313x195')
const drill76=[7,14.5,21,28,36]
const ends76=[.893,1.028,1.104,1.255,1.335].flatMap(lean=>drill76.map(tunnel_m=>[
 Math.round(lean*57.296)+' deg   /   '+tunnel_m+' m',{...entry76,tunnel_m,lean,height:65.31,pan:.065,rise:.112,
   travel:47.459,dune_shift:-6.217,foredune:.781},3.878]))
plan('tails',ends76,'951x727')
plan('approaches',[.793,1.07,1.298].flatMap(lean=>[7,20,30,36].map(tunnel_m=>[
 Math.round(lean*57.296)+' deg   /   '+tunnel_m+' m',{...entry76,lean,tunnel_m,channel:74,yaw:.14,
     height:107.31,pan:-.036,rise:-.087,eye_m:-1,tripod_m:-1,elevation:.1,travel:47.4},3.962])),'1052x834')
plan('divebase',[5.125,5.62,6.02,6.475,6.91,7.13,7.496,7.962].flatMap(t=>[7,23,36].map(tunnel_m=>[
 t+' s   /   '+tunnel_m+' m',{...sink76,tunnel_m,channel:74,mark_x:-11.917,mark_y:3.731,height:93.568},t])),'938x608')
plan('longreach',[.804,.884,.967,1.042,1.109,1.221].flatMap(lean=>[.173,.243,.319,.387].map(bow=>[
 Math.round(lean*57.296)+' deg   /   '+Math.round(bow*57.296)+' deg',{...lead76,lean,bow,travel:45.6,
 pan:-.086+.254*(bow-.182)+.25*(lean-.85),height:66.273-11*(lean-.97)-10*(bow-.16),rise:.141-.057*(lean-.97)-.123*(bow-.164),
 foredune:1.02,dune_shift:-3.3,stock:7,grain:.605},3.972])),'851x892')
const level76={...sink76,channel:74,mark_x:-3.1,mark_y:4.1,mark_z:.76,yaw:-.189,
 height:120.27,eye_m:13,tripod_m:5.51,focal_mm:55}
const crossings76=[0,1.24,1.56,1.877,2.69,3.2,3.96,4.49,5.28,5.87,6.56,7.16,7.82,8.36,9.26,10.33,11.52,12.96]
plan('tunnelling',crossings76.map(t=>[t+' s',level76,t]),'853x935')
plan('swimming',crossings76.map(t=>[t+' s',{...level76,...feed76,channel:74,mount:4,mark_x:-2.761,mark_y:6.25,mark_z:0,eye_m:10.28,
 yaw:-.302,pan:0,rise:0,tripod_m:3.286,height:118.56,focal_mm:57.295},t]),'853x935')
const test76={...feed76,reach:16,bias:.65,beak:1.28,saddle:1,notch:.76}
logTables('coverproof',{},[
 ['Old',{...feed76,tunnel_m:7},0],['Long',feed76,0],['Delayed',feed76,1],['Emerged',feed76,1.86],
 ['Dive',sink76,0],['Submerged',sink76,12.96],['Large',test76,0],['Large delay',test76,1],
 ['Portrait',lead76,1],['Portrait above',lead76,1.89]
].map(([label,p,t])=>[label,{...p,...silhouette47},t,'Shell']),'348x246')

const jab77={...feed76,mount:0,eye_m:-1,tripod_m:-1,closeup:1,height:41.58,rise:.124,pan:.013,
 yaw:-.453,elevation:.013,focal_mm:56.417,pack:1}
const fold77=[0,.344,.674,1]
const folds77=fold77.map((pack,j)=>[pack,['Relaxed','Drawn','Half latch','Closed'][j]])
const packed77=[1.26,1.586,1.911,2.235,2.516,2.892,3.281].flatMap(t=>folds77.map(([pack,name])=>[
 name+'   /   '+t+' s',{...jab77,pack,channel:1},t]))
plan('packed',packed77,'824x768')
const escape77={...feed76,closeup:0,pan:0,rise:0,mount:4,mark_x:4.181,mark_y:8.236,mark_z:3.04,
 eye_m:6.173,tripod_m:3.61,height:39.517,yaw:-.214,stock:7,sun:.142,altitude:.261,focal_mm:40.26,ejecta:.58,
 grain:.579,saliva:.83,shutter:.016,pack:1}
const early77=[1.29,1.458,1.632,1.823,2.024,2.287,2.449,2.702]
const cameras77=t=>({mark_x:3.57+7.63*(t-1.16),mark_y:5.67+23.52*Math.max(0,t-1.481),height:34.21+10.437*(t-1.377)})
plan('unfurl',early77.flatMap(t=>folds77.map(([pack,name])=>[
 name+'   /   '+t+' s',{...escape77,...cameras77(t),mark_y:cameras77(t).mark_y+7.1*Math.max(0,t-2.05),pack},t])),'833x569')
const cone77=[.92,.63,.29].flatMap(bias=>[.1,.36,.653,.916,1.183].flatMap(notch=>[0,1].map(pack=>[
 Math.round(100*bias*.62)+'% bias   /   '+notch+'   /   '+(pack?'Closed':'Free'),
 {...jab77,notch:.25+.95*notch,bias:bias*.62,pack,channel:1,yaw:-.948,elevation:.69,height:47.2,rise:.125},1.446])))
plan('cone',cone77,'669x595')
const opening77={...lead76,pack:.932,mount:4,closeup:0,mark_x:5.61,mark_y:14.58,mark_z:1.39,eye_m:8.72,pan:0,rise:0,
 yaw:-.169,height:51,focal_mm:45.57,throw_m:22.556,tear:.881,fines:.267,ejecta:.564,carry:.212,wind_x:-3.191,wind_z:.671,
 winnow:.451,grain_mm:12.6,crumble:.38,shutter:.0187,sun:.445,altitude:.232}
plan('canopy',[1.525,1.761,1.962,2.17,2.391,2.71].flatMap(t=>[-.792,-.452,-.121,.174,.561].map(yaw=>[
 t+' s   /   '+Math.round(57.296*yaw)+' deg',{...opening77,...cameras77(t),yaw,sun:.461+.8*yaw,
  height:40.77+17.51*(t-1.46)},t])),'942x652')
const trials77=[['Long',feed76,1.246],['Leading',lead76,1.26],['Full',test76,1.29],['Part',feed76,2.013],
 ['Jaw',feed76,2.51],['Rise',feed76,3.45],['Hold',feed76,4.38],['Feed',feed76,8.27],['Plunge',sink76,6.128]]
logTables('packproof',{},trials77.flatMap(([label,p,t])=>[1,0].map(pack=>[
 label+(pack?'':' free'),{...p,...silhouette47,pack},t,'Shell'+(pack?' BurrowSpine':'')])),'320x208')
logTables('packbankproof',{},[0,1].flatMap(pack=>[
 ['Free '+pack,{...feed76,...silhouette47,pack,sag_m:0,splay:0},8.27,'Shell'],
 ['Taut '+pack,{...feed76,...silhouette47,pack,splay:0},8.27,'Shell Tension']
]),'320x208')

const body78={...lead76,pack:.932,lean:.925,bow:.287,height:64.816,pan:-.0291,rise:.138,
 yaw:-.068,sun:.513,eye_m:8.98,bank:.213,crown:-.574,foredune:.92,dune_shift:-3.68,grain:.589}
const leaves78=[-1,-.632,-.31,0,.427,.744,1]
const stem78={...body78,closeup:1,mount:0,tripod_m:-1,eye_m:-1,height:37.671,pan:.03,rise:-.037,
  elevation:.125,grain:.673,diffusion:.458,focal_mm:41.74}
const turns78=[-.917,-.437,-.04,.33,.704,1.067]
const candle78=turns78.flatMap(yaw=>leaves78.map(paddle=>[Math.round(yaw*57.296)+' deg   /   '+paddle,
 {...stem78,yaw,paddle,sun:yaw+.38,channel:1,pan:.029},3.822]))
plan('spades',candle78,'722x693')
const pivots78=[-2.471,-2.256,-2.073,-1.926,-1.734]
const petals78=pivots78.flatMap(roll=>leaves78.map(paddle=>[Math.round(roll*57.296)+' deg   /   '+paddle,
 {...body78,roll,paddle},3.924]))
plan('petals',petals78,'759x782')
gates('petalmask',petals78,'759x782')
const curls78=[
 ['Catch',{paddle:.915,beak:1.264,brow:.597,turn_in:.563,bias:.343,notch:1.152,reach:12.164,jaw:.893,roll:-2.291}],
 ['Feather',{paddle:-.798,turn_in:.821,beak:.932,notch:.881,jaw:1.044,reach:12.979,bias:.279,brow:.272,roll:-2.122}],
 ['Basin',{paddle:.675,brow:.156,turn_in:1.129,beak:1.186,notch:.712,reach:10.544,jaw:1.059,lip_roll:.562,roll:-2.194}],
 ['Spindle',{paddle:-.992,curl:1.145,turn_in:-.227,beak:.11,notch:.521,brow:.832,reach:14.769,bias:.313,roll:-1.959}],
 ['Awl',{paddle:-.269,saddle:-.624,bias:.237,turn_in:.631,beak:1.221,notch:1.136,jaw:.853,reach:12.142,roll:-1.834}],
 ['Knuckle',{paddle:.844,bias:.139,saddle:-.52,lip_roll:.713,beak:.443,turn_in:.839,brow:.311,notch:1.626,reach:10.81,roll:-2.001}],
 ['Trowel',{paddle:.494,skew:.401,roll:-2.064,notch:1.175,beak:1.227,turn_in:1.016,bias:.381,brow:.314,reach:11.694}],
 ['Pear',{paddle:.521,curl:.967,turn_in:1.12,beak:.457,bias:.201,saddle:-.31,brow:.65,reach:12.047,roll:-2.274,notch:1.247}]
]
const hands78=curls78.flatMap(([name,p])=>[-.579,-.295,-.031,.279,.573].map(yaw=>[
 name+'   /   '+Math.round(yaw*57.296)+' deg',{...stem78,...p,yaw,sun:.474+.89*yaw,grain:.628,pan:-.024,
   stock:7,altitude:.199,dust_path_m:31.6,dust_height_m:2.21,elevation:.168,focal_mm:53.716,height:43.11,rise:.041},3.751]))
plan('hands',hands78,'856x732')
const lance78=curls78.flatMap(([name,p])=>[1.846,2.384,2.733,3.279,3.973,4.54].map(t=>[
 name+'    /   '+t+' s',{...body78,...p,pan:-.051,rise:.158,eye_m:10.492,yaw:-.012,height:70.659,throw_m:17.18,
  ejecta:.416,tear:.913,fines:.274,shutter:.0178},t]))
plan('lances',lance78,'693x744')
logTables('paddleproof',{},[
 ...leaves78.map((paddle,i)=>['Paddle '+i,{...body78,paddle},3.77]),
 ...curls78.map(([name,p])=>[name,{...body78,...p},3.751]),
 ['Loading',{...feed76,paddle:.833,pack:.931},8.28],
 ['Closed',{...feed76,paddle:-.819,pack:.939},1.42]
].map(([label,p,t])=>[label,{...p,...silhouette47},t,'Shell']),'325x205')

const amber79={...petals78[18][1],brow_gain:1.596,vermilion:1.628,rim_gain:1.081,rim_mm:162,amber:1.347,blush:1.826,
 pad_stops:4,pad_width_m:3.02,pad_depth_m:6.16}
const trowel79={...hands78[31][1],pad_stops:4,pad_width_m:3.02,pad_depth_m:6.16,brow_gain:1.73,rim_gain:1.2,vermilion:1.792,rim_mm:166}
const offsets79=[-4,-2.48,-1.24,0,1.24,2.48,4]
const tap79=[1.21,2.36,3.42,4.43,5.818]
const pads79=tap79.flatMap(pad_width_m=>offsets79.map(pad_shift_m=>[
 pad_width_m+' m   /   '+pad_shift_m+' m',{...amber79,pad_width_m,pad_shift_m},3.924]))
plan('pools',pads79,'811x836')
gates('poolmask',[pads79[0]],'811x836')
plan('pivot',[2.07,3.76,5.621,7.157,9.241].flatMap(pad_depth_m=>offsets79.map(pad_shift_m=>[
 pad_depth_m+' m   /   '+pad_shift_m+' m',{...trowel79,pad_depth_m,pad_shift_m},3.751])),'756x716')
const close79={...trowel79,height:23.31,rise:.233,pan:-.039,grain:.414,dust_path_m:6.51,scatter_m:1.297}
plan('sidelight',[0,1.26,2.553,3.866,5.27].flatMap(pad_stops=>[0,.731,1.53,2.73,3.87].map(brow_gain=>[
 pad_stops+' stops   /   '+brow_gain+' brow',{...close79,brow_gain,pad_stops,pad_shift_m:1.33,pad_width_m:3.11},3.751])),'883x763')
const positive79=[
 ['Base',{channel:53,pad_stops:0}],
 ['Coordinate',{channel:76}],
 ...[-4,-2,0,2,4].flatMap((pad_shift_m,j)=>[75,53].map(channel=>[(channel===75?'Tissue':'Field')+' '+j,{pad_shift_m,channel}]))
]
saveSet(resolve(root,'poolproof.json'),JSON.stringify(positive79.map(([label,p],i)=>({
 label,live:{...close79,grain:0,diffusion:0,...p},t:3.751,size:'796x681',id:'pad'+i,ext:'.png'
})),null,2))

const pleat80={pleat_m:.617,pleat_slope:.21,pleat_mm:34,branches:.76}
const wells80={...pads79[15][1],...pleat80,blush:2.83}
const light80={...close79,...pleat80,pad_shift_m:-1.86,pad_width_m:3.482,pad_depth_m:6.431,blush:3.019}
const card80={...wells80,mount:1,mark_x:151.8,mark_y:452.7,mark_z:0,tripod_m:-1,eye_m:-1,yaw:.051,elevation:.063,
 pan:0,rise:0,closeup:0,focal_mm:31,grain:0,diffusion:0,strength:0,cards:1,lamp_grid:2,lamp_power:1.23,exposure:0,
 transport:0,sand:0,exchange:0,dust:0,reflection:0,exit_dye:0,blush:0,mineral_depth:0,rim_gain:0,brow_gain:0,
 vermilion:0,pad_stops:0,dust_path_m:0,grain_mm:0}
const fold80=[.371,.488,.617,.751,.943]
const spine80=[-.497,-.26,-.124,.052,.218,.34,.558]
plan('incised',fold80.flatMap(pleat_m=>spine80.map(pleat_slope=>[pleat_m+' m   /   '+pleat_slope,
 {...light80,pleat_m,pleat_slope},3.751])),'894x769')
plan('porphyry',[0,17,28,36,49,61].flatMap(pleat_mm=>[0,.35,.71,1.08,1.46].map(branches=>[
 pleat_mm+' mm   /   '+branches,{...wells80,pleat_mm,branches},3.924])),'931x948')
const lamps80=[['Broad',1,-.33],['Left',2,-.41],['Right',3,-.41],['Upright',4,.716],['Across',4,-1.18]]
plan('finelines',[8.87,4.33,2.46,1.13,.357,.045].flatMap(height=>lamps80.map(([label,cards,lamp_turn])=>[
 label+'   /   '+height+' m',{...card80,height,cards,lamp_turn},3.924])),'808x562')
plan('pollen',[2.64,2.98,3.431,3.847,4.83,5.72].flatMap(t=>[0,2,3,4,77].map(channel=>[
 t+' s   /   '+(['Exposure','','Pigment','Normal','Roughness'][channel]||'Relief'),{...card80,channel,height:4.307,lamp_turn:-.36},t])),'682x491')
const cells80=[['Lift',{},2.953],['Apex',{},3.924],['Fall',{},5.36],['Joint',{mark_x:.36,mark_y:434.51},3.924]]
saveSet(resolve(root,'pleatproof.json'),JSON.stringify(cells80.flatMap(([label,p,t],i)=>[78,79].map((channel,k)=>({
 label,live:{...card80,...p,channel,height:5.317,seed:9873},t,size:'417x337',id:'cell'+i+'_'+k,ext:'.png'
}))),null,2))

const ink81={pleat_m:.475,pleat_slope:.114,pleat_mm:46,branches:.966,slack_m:2.13,forks:1}
const brush81={...wells80,...ink81,pad_shift_m:-2.61,pad_width_m:3.647,pad_depth_m:6.69,blush:2.784}
const streak81={...light80,...ink81,pad_shift_m:-2.737,pad_width_m:3.51}
const arc81=[-2.7,-.79,.0,1.135,2.431,3.452,4.621]
const slant81=[-.37,-.118,.06,.216,.451]
plan('forks',slant81.flatMap(pleat_slope=>arc81.map(slack_m=>[slack_m+' m   /   '+pleat_slope,
 {...streak81,pleat_slope,slack_m},3.751])),'799x687')
plan('mottling',[0,.26,.41,.618,.822,1].flatMap(forks=>[0,.29,.71,1.135,1.557].map(branches=>[
 forks+'   /   '+branches,{...streak81,forks,branches,height:14.351,rise:.575,pan:-.258},3.751])),'856x721')
plan('velour',fold80.flatMap(pleat_m=>arc81.map(slack_m=>[pleat_m+' m   /   '+slack_m+' m',
 {...brush81,pleat_m,slack_m},3.924])),'967x995')
const graft81=[['Flat',{pleat_mm:0}],['Regular',{forks:0}],['Traces',{forks:.374}],
 ['Junctions',{forks:.725}],['Divide',{forks:1}]]
plan('branching',[6.282,2.634,1.979].flatMap(height=>[0,1].flatMap(col=>graft81.map(([label,p])=>[
 label+'   /   '+height+' m',{...card80,...ink81,...p,mark_x:156.26,mark_y:445.15,channel:col===0?0:77,height,cards:col===0?4:0,lamp_turn:.73},3.924]))),'765x557')
saveSet(resolve(root,'forkproof.json'),JSON.stringify(cells80.flatMap(([label,p,t],i)=>[78,79].map((channel,k)=>({
 label,live:{...card80,...p,...ink81,pleat_mm:34,channel,height:5.317,seed:9873},t,size:'417x337',id:'cell'+i+'_'+k,ext:'.png'
}))),null,2))

const etching82={...brush81,pleat_m:.488,slack_m:1.135}
const range82=[2.155,2.684,3.169,3.647,4.184]
const inside82=[1.936,2.307,2.784,3.339,3.978]
const embers82=range82.flatMap(pad_width_m=>inside82.map(blush=>[
 pad_width_m+' m   /   '+blush,{...etching82,pad_width_m,blush},3.924]))
plan('pottery',embers82,'967x995')
const paper82=entries=>entries.map(([label,live,t],i)=>({id:'slip'+String(i).padStart(2,'0'),label,
 live:{...live,strength:0,diffusion:0,grain:0},t,size:'967x995',ext:'.png'}))
const clay82=paper82([...embers82,
 ['Deeper',{...etching82,exposure:-.097,pad_width_m:2.864,pad_shift_m:-2.91,blush:3.5},3.924],
 ['Paler',{...etching82,exposure:.176,pad_width_m:2.595,pad_shift_m:-2.524,blush:2.82},3.924]])
saveSet(resolve(root,'clayproof.json'),JSON.stringify(clay82,null,2))
const cinders82=[clay82[8],...clay82.slice(-2)]
saveSet(resolve(root,'umberproof.json'),JSON.stringify(cinders82.flatMap((job,j)=>[6,7,12,13].map(stock=>({
 ...job,id:'u'+j+'s'+stock,live:{...job.live,stock,strength:stock===6?0:1}
}))),null,2))
const print82={...embers82[8][1],stock:12}
const crest82={...opening77,...cameras77(2.391),yaw:-.452,sun:.0994,height:57.075,stock:12}
const face82={...streak81,height:17.17,rise:.48,pan:-.19,pleat_m:.488,slack_m:1.135}
const lamp82=[['presshead',print82,3.924],['pressrise',crest82,2.391],['presslip',face82,3.751],
 ['presswet',{...stain60,yaw:-1.646,pan:-.071,height:24.86},8.731]]
for(const [dir,p,t] of lamp82)plan(dir,plates82.flatMap((name,stock)=>[-.65,0,.65].map(exposure=>[
 name+'  /  '+exposure+' EV',{...p,stock,exposure,strength:1},t])),'818x877')
plan('terra',embers82.map(([label,p,t])=>[label,{...p,stock:12},t]),'967x995')

const ascent83={...crest82,...ink81,pleat_m:.488,slack_m:1.135,branches:.9,sheet_lead:1,paddle:.427,pad_stops:4,
 pad_width_m:2.684,pad_shift_m:-2.61,pad_depth_m:6.69,blush:3.339}
const tempo83=[1.257,1.399,1.538,1.729,1.981,2.267,2.622,3.051]
const swings83=[0,.27,.51,.79,1]
const aerial83={...ascent83,mount:4,mark_x:1.23,mark_z:1.1,mark_y:3.8,eye_m:-1,tripod_m:-1,pan:0,rise:0,
 yaw:.114,elevation:1.481,height:49.553,focal_mm:58.2,dust_path_m:4.81,stock:8,sun:.749,altitude:.42,ejecta:.856}
const hollow83={...ascent83,yaw:-1.052,mark_x:.718,mark_y:9.718,mark_z:.41,eye_m:3.86,tripod_m:2.147,
 height:25.372,focal_mm:36,foredune:.286,altitude:.254,sun:.889,stock:12}
plan('azimuth',tempo83.slice(0,6).flatMap(t=>swings83.map(sheet_lead=>[
 t+' s   /   '+sheet_lead,{...aerial83,sheet_lead},t])),'704x695')
plan('retime',tempo83.flatMap(t=>[0,.55,1].map(sheet_lead=>[
 t+' s   /   '+sheet_lead,{...hollow83,sheet_lead},t])),'1062x604')
plan('leeway',[-2.751,-2.141,-1.529,-.814,-.147,.941].flatMap(yaw=>[0,1].flatMap(sheet_lead=>
 [1.549,1.83,2.215].map(t=>[Math.round(57.296*yaw)+' deg   /   '+t+' s   /   '+sheet_lead,
 {...hollow83,yaw,sun:yaw+.654,sheet_lead,height:28.08,mark_y:10.184,eye_m:7.33},t]))),'845x545')
logTables('leadproof',{...ascent83,...silhouette47},[
 ['First',{sheet_lead:0},1.712,'Flights FirstRise'],
 ['Main',{},1.712,'RunoffSurface SandHistory Outcrop FirstRise Flights LandingGrid'],
 ['Eye',{yaw:-1.711,stock:3},2.973,'FirstRise Flights'],
 ['Dry',{drainage:0},2.036,'Outcrop FirstRise'],
 ['Twist',{pack:.227,roll:-1.09},1.871,'FirstRise Flights'],
 ['Again',{},1.815,'FirstRise Flights LandingGrid'],
 ['Partial',{curtain:.61,sheet_lead:.77},2.976,'FirstRise Flights LandingGrid']
],'264x164')

const energies84=[['Timing',0,0],['Lift',1,0],['Turn',0,1],['Together',1,1],['Half',.5,.5]]
const springs84=[1.416,1.635,1.884,2.154,2.652,3.058]
const thrown84={...ascent83,mark_x:3.85,mark_y:9.852,yaw:-.68,sun:.65,height:32.28,eye_m:5.32,tripod_m:3.62,
 altitude:.282,grain:.501,dust_path_m:41,focal_mm:41.72,foredune:.75,dune_shift:-5.41}
const moved84={...thrown84,sheet_lift:.91,sheet_turn:.71}
const arc84=t=>({height:37.1+16.53*(t-1.38),mark_x:5+4.75*(t-1.45),mark_y:12.57+14.7*Math.max(0,t-1.75)})
plan('twinned',springs84.flatMap(t=>energies84.map(([label,sheet_lift,sheet_turn])=>[
 t+' s   /   '+label,{...aerial83,height:39.124+17*(t-1.416),sheet_lift,sheet_turn},t])),'672x658')
plan('frontage',springs84.flatMap(t=>energies84.map(([label,sheet_lift,sheet_turn])=>[
 t+' s   /   '+label,{...thrown84,...arc84(t),sheet_lift,sheet_turn},t])),'857x537')
plan('skate',swings83.flatMap(sheet_lift=>swings83.map(sheet_turn=>[
 sheet_lift+' lift   /   '+sheet_turn+' turn',{...thrown84,...arc84(2.036),yaw:2.079,sun:1.58,altitude:.198,
 sheet_lift,sheet_turn,stock:8},2.036])),'887x646')
plan('yawing',[-2.41,-1.681,-.912,-.198,.57,1.355,2.021,2.785].flatMap(yaw=>[1.624,1.806,2.087,2.284,2.635].map(t=>[
 t+' s   /   '+Math.round(57.296*yaw)+' deg',{...moved84,...arc84(t),yaw,sun:Math.atan2(Math.sin(yaw+.624),Math.cos(yaw+.624)),
 altitude:.24,eye_m:6.36,tripod_m:4.37},t])),'827x493')
logTables('impulseproof',{...ascent83,...silhouette47},[
 ['Base',{},1.843,'FirstRise SandHistory Flights'],
 ['Rise',{sheet_lift:1},1.794,'Flights'],
 ['Slide',{sheet_turn:1},1.851,'Flights'],
 ['Both',{sheet_lift:1,sheet_turn:1},2.336,'FirstRise Flights AirGrains LandingGrid'],
 ['Plain',{sheet_lead:0,sheet_lift:1,sheet_turn:1},1.724,'FirstRise Flights'],
 ['Partial',{sheet_turn:.91,sheet_lift:.73,curtain:.636},2.144,'Flights LandingGrid'],
 ['Mixed',{curtain:.636},1.884,'Flights'],
 ['Return',{sheet_lift:1,sheet_turn:1,yaw:2.442},1.541,'Flights LandingGrid']
],'276x158')

const instants85=[36,39,42,45,48,51,54,57,60,66,72,78,84,92,104,118]
function screen85(name,changes,time=instants85){
 logTables(name,{...moved84,...silhouette47,...changes},[
   ['Ledger',{},2.317,'Flights LandingGrid'],
   ...time.map(tick=>['Slice '+tick,{},tick/24,'Shell AirGrains'])
 ],'275x172')
}
screen85('caughtproof',{})

const drive86={sheet_push_s:.54}
const carried86={...moved84,...drive86}
screen85('clearproof',drive86)
screen85('betweenproof',drive86,instants85.map(x=>x+.5))
const shadow86={...carried86,...silhouette47}
logTables('wallproof',shadow86,[
 ['Free',{sheet_push_s:0},1.99,'Flights'],
 ['Ledger',{},2.091,'Flights Enclosure SandHistory Backwash Blow LandingGrid AirGrains'],
 ['Sun',{sun:-2.131},2.091,'Flights AirGrains'],
 ['Loose',{curtain:.41,drainage:0,sheet_lead:0,sheet_lift:0,sheet_turn:0},2.66,'Flights Blow LandingGrid'],
 ['Late',{},4.146,'Flights AirGrains LandingGrid']
],'274x178')
const slip86=[0,.094,.294,.54,.891,1.372]
const air86=[1.746,1.911,2.058,2.228,2.457,2.712,3.15,3.742]
plan('glance',air86.flatMap(t=>slip86.map(sheet_push_s=>[t+' s   /   '+sheet_push_s+' s',
 {...moved84,...arc84(t),sheet_push_s},t])),'810x502')
plan('lateral',air86.flatMap(t=>[0,.54,1.372].map(sheet_push_s=>[t+' s   /   '+sheet_push_s+' s',
 {...moved84,...arc84(t),sheet_push_s,yaw:1.995,sun:2.58,altitude:.215,stock:8,eye_m:6.36,tripod_m:4.37},t])),'948x587')
plan('glare',[-2.613,-1.852,-1.167,-.291,.324,1.369,1.764,2.682].flatMap(yaw=>[1.867,2.114,2.347,2.634,3.074].map(t=>[
 t+' s   /   '+Math.round(yaw*57.296)+' deg',{...carried86,...arc84(t),yaw,altitude:.204,eye_m:8.36,tripod_m:4.37,
 sun:Math.atan2(Math.sin(yaw+.469),Math.cos(yaw+.469))},t])),'882x522')

const kick87={...drive86,sheet_bounce:.816}
const crest87={...carried86,...kick87}
logTables('strikeproof',{...shadow86,...kick87},[
 ['Free',{sheet_push_s:0,sheet_bounce:0},1.99,'Flights'],
 ['Ledger',{},2.091,'Flights Enclosure SandHistory Backwash Blow Knock LandingGrid AirGrains'],
 ['Sun',{sun:-2.131},2.091,'Flights AirGrains'],
 ['Loose',{curtain:.41,drainage:0,sheet_lead:0,sheet_lift:0,sheet_turn:0},2.66,'Flights Blow LandingGrid'],
 ['Late',{},4.146,'Flights AirGrains LandingGrid'],
 ['Damped',{sheet_bounce:0},2.08,'Flights Knock'],
 ['Repeat',{},2.538,'Flights LandingGrid Knock']
],'274x178')
screen85('freeproof',kick87,[40.5,42,45.5,48,50.5,52,54.5,56,59.5,63,68.5,73,79.5,85,97.5,111.5])
const flare87=[0,.15,.4,.63,.816,1]
const incidence87=(t,yaw)=>({...crest87,...arc84(t),yaw,altitude:.204,eye_m:8.36,tripod_m:4.37,
 sun:Math.atan2(Math.sin(yaw+.469),Math.cos(yaw+.469))})
plan('springback',air86.flatMap(t=>flare87.map(sheet_bounce=>[
 t+' s   /   '+sheet_bounce,{...incidence87(t,-1.167),sheet_bounce},t])),'847x502')
plan('sail',air86.flatMap(t=>[0,.4,.816].map(sheet_bounce=>[
 t+' s   /   '+sheet_bounce,{...incidence87(t,.324),sheet_bounce},t])),'1094x664')
const impact87={dust_path_m:94,dust_height_m:1.93,ejecta:1.26,grain_depth:1.431,grain_mm:9.81,
 shutter:.0154,opacity:1.741,carry:.252,stock:8}
const beat87=[1.843,1.976,2.173,2.375,2.628,2.926]
plan('unfurling',beat87.flatMap(t=>[.11,.337,.565,.816,1.026,1.39].map(sheet_push_s=>[
 t+' s   /   '+sheet_push_s+' s',{...incidence87(t,1.986),...impact87,sheet_push_s},t])),'796x532')
plan('landfall',[-2.473,-1.84,-1.25,-.643,.022,.473,1.625,2.143].flatMap(yaw=>beat87.map(t=>[
 t+' s   /   '+Math.round(57.296*yaw)+' deg',{...incidence87(t,yaw),...impact87,
 stock:12,sheet_push_s:.945,exposure:.036,grain:.481,ejecta:1.27},t])),'825x516')

const instant88=1.7731299678090646
const fixed88={...shadow86,...kick87}
logTables('hingeproof',fixed88,[
 ['Free',{sheet_push_s:0,sheet_bounce:0},1.99,'Flights'],
 ['Ledger',{},2.091,'Flights Enclosure SandHistory Backwash Blow Knock LandingGrid AirGrains'],
 ['Sun',{sun:-2.131},2.091,'Flights AirGrains'],
 ['Loose',{curtain:.41,drainage:0,sheet_lead:0,sheet_lift:0,sheet_turn:0},2.66,'Flights Blow LandingGrid'],
 ['Late',{},4.146,'Flights AirGrains LandingGrid'],
 ['Before',{},instant88-.009,'AirGrains'],['Touch',{},instant88,'AirGrains'],['After',{},instant88+.009,'AirGrains'],
 ['Repeat',{},2.538,'Flights LandingGrid Knock']
],'274x178')
screen85('arcproof',kick87,[40.713,42.555119,45.654,47.499,50.319,52.736,54.657,56.372,59.49,63.239,68.631,73.428])

const turns89=[[34963,1.940127],[14221,1.729165],[405,1.81469532],[794,1.7933278]]
const marked89={...crest87,rays:1,reflection_rays:1,diffusion:0,grain:0,transport:0,reflection:0,
 mount:6,mark_y:0,mark_z:0,eye_m:-1,tripod_m:-1,closeup:0,height:3.63,focal_mm:93.6,yaw:0,elevation:0,
 pan:0,rise:0,camera_roll:0,cloud_view:18,grain_mm:14,suspension:0,ejecta:.521,dust:.73,opacity:.857}
const gates89=[.0,.015,.027,.0404]
const turns89a=turns89.flatMap(([mark_x,t],j)=>gates89.flatMap((shutter,k)=>[0,1].map(crumble=>[
 'Jet'+j+'-'+k+'-'+crumble,{mark_x,shutter,crumble},t,crumble?'ViewFrame':'ViewFrame AirGrains Turns'])))
logTables('kinkproof',marked89,[
 ['Ledger',{mark_x:794},1.7933278,'Flights Knock LandingGrid'],
 ...turns89a,
 ['Reset',{mark_x:794,sheet_bounce:0},1.7933278,'Knock'],
 ['Repeat',{mark_x:794},1.7933278,'Flights Knock LandingGrid']
],'736x544')
plan('foldedlight',turns89.flatMap(([mark_x,t])=>[0,1].flatMap(crumble=>[.008,.019,.027,.034,.0404].map(shutter=>[
 mark_x+'   /   '+(crumble?'Five':'One')+'   /   '+Math.round(1000*shutter)+' ms',
 {...marked89,crumble,mark_x,height:2.61,grain_mm:11.61,shutter,cloud_view:19,dust:1.63,ejecta:1.987,opacity:3.73},t]))),'796x535')
const oblique89={...incidence87(2.272,-1.245),...impact87,stock:12,height:22.71,focal_mm:61.3,
 mark_x:16.32,mark_y:14.34,mark_z:6.16,eye_m:10.7,tripod_m:5.1,grain:.29,grain_mm:7.13,sheet_push_s:.945}
plan('splitlight',[1.89,2.104,2.237,2.354,2.487,2.626].flatMap(t=>[.002,.012,.022,.031,.041].map(shutter=>[
 t+' s   /   '+Math.round(1000*shutter)+' ms',{...oblique89,shutter,mark_x:13.2+14*(t-2.),mark_y:12.1+18.72*(t-2.)},t])),'936x613')

import {morning,feeding,plunge as dive90,portrait,rise,bank,arch} from './dawn.mjs'
const kin90=[
 ['Saddle',{}],
 ['Trowel',{paddle:.494,skew:.401,roll:-2.064,notch:1.175,beak:1.227,turn_in:1.016,brow:.314,reach:11.694}],
 ['Long',{reach:14.73,bias:.494,row_depth:2.74}],
 ['Barb',{reach:12.74,bias:.414,paddle:.317,beak:1.017,brow:.351,turn_in:.838,lip_roll:.46,notch:1.112}],
 ['Basin',{paddle:.675,brow:.156,turn_in:1.129,beak:1.186,notch:.712,reach:10.544,jaw:1.059,lip_roll:.562,roll:-2.194}],
 ['Keel',{reach:12.37,bias:.341,notch:1.281,paddle:.658,shoulder:.739,haunch:.218,visor:.951,
    vault:.872,skew:.462,turn_in:.961,beak:1.184,roll:-2.267}]
]
const layouts90=(name,action,views,size)=>plan(name,kin90.flatMap(([id,head])=>views.map(([t,cam,label])=>[
 id+'   /   '+(label??t+' s'),{...morning,...action,...head,...cam},t])),size)
layouts90('cousins',feeding,[1.759,2.145,2.631,2.914,3.411,3.924].map(t=>[t,t>3.26?portrait:rise(t)]),'851x740')
layouts90('mouthful',feeding,[6.671,7.488,7.852,8.307,9.178,10.446].map(t=>[t,{...bank,yaw:-1.68,
 height:t<7.5?33.53:23.51,eye_m:3.51,mark_y:t<7.5?10.24:4.834}]),'918x632')
layouts90('plummet',dive90,[5.923,6.751,7.152,7.619,8.178,10.643].map(t=>[t,arch]),'819x553')
layouts90('morninglight',feeding,[-.849,-.432,-.052,.319,.684].map(yaw=>[3.811,
 {...portrait,yaw,height:56.835,pan:-.053-.094*yaw,rise:.186},Math.round(yaw*180/Math.PI)+'°']),'849x782')
logTables('kinproof',{...morning,...silhouette47},kin90.flatMap(([label,head],j)=>[
 ['Feed '+label,{...feeding,...head},13,'BurrowPlan Tension Meal Correction Girth LandingGrid'],
 ['Dive '+label,{...dive90,...head},13,'BurrowPlan BankError Meal LandingGrid'],
 ...(j===0?['Saddle']:[]).flatMap(()=>[1.623,2.438,3.924,4.49].flatMap(t=>[
  ['Feed '+t,{...feeding,...head},t,'Shell'],['Dive '+t,{...dive90,...head},t,'Shell']
 ]))
]),'289x179')

const yard91={...morning,...feeding,...portrait,ejecta:.12,throw_m:12.383,wind_x:-2.95,wind_z:.67,grain:.589,altitude:.249}
const heights91=[[91,71],[173,86],[173,151],[273,291],[412,156]]
plan('ridgeclouds',heights91.flatMap(([stratus_m,stratus_width])=>[0,.087,.187,.364,.594].map(stratus_tau=>[
 'Height '+stratus_m+'   /   '+stratus_tau,{...yard91,stratus_m,stratus_width,stratus_tau},3.924])),'876x893')
const wide91={...morning,...feeding,mount:4,mark_x:0,mark_y:22.31,mark_z:1.1,height:58.733,
  yaw:-.677,eye_m:5.91,tripod_m:3.6,focal_mm:39,pan:-.132,rise:.06}
const strata91={stratus_tau:.23,stratus_m:173,stratus_width:116}
plan('crosslight',[-392,-217,-61,102,283,470].flatMap(stratus_shift=>[.144,.231,.446,.772].map(stratus_tau=>[
 'Shift '+stratus_shift+'   /   '+stratus_tau,{...wide91,...strata91,stratus_shift,stratus_tau},2.913])),'1072x561')
plan('eastern',[-.653,-.795,-.94,-1.113,-1.32,-1.556].flatMap(yaw=>[0,7,18,39,68].map(sun_mrad=>[
 'Turn '+Math.round(yaw*180/Math.PI)+'°   /   '+sun_mrad+' mrad',{...wide91,...strata91,yaw,sun_mrad:sun_mrad||7,aureole:+(sun_mrad>0)},3.958])),'917x504')
plan('sunsteps',[0,.15,.38,.62].flatMap(stratus_tau=>[.086,.158,.241,.352,.449,.533].map(altitude=>[
  'Sun '+Math.round(altitude*180/Math.PI)+'°   /   '+stratus_tau,
  {...wide91,...strata91,...dive90,yaw:-.824,height:47.307,mark_x:-16.143,mark_y:15.016,
     sun_mrad:21,aureole:.91,altitude,stratus_tau,stratus_shift:117},7.042])),'887x496')
logTables('stratusproof',wide91,[
 ['Clear',{},3.924,'LayerLight'],
 ['Grey',strata91,3.924,'LayerLight'],
 ['Double',{...strata91,stratus_tau:.46},3.924,'LayerLight'],
 ['Eye',{...strata91,yaw:-1.345,elevation:.461},3.924,'LayerLight'],
 ['Wind',{...strata91},7.924,'LayerLight'],
 ['Low',{...strata91,altitude:.032},3.924,'LayerLight'],
 ['Far',{...strata91,altitude:.471,stratus_m:916,stratus_width:53,stratus_shift:132.1},2.218,'LayerLight']
],'285x138')

const sledge92={skiffs:1,skiff_x:-15.347,skiff_z:48.914,skiff_heading:3.021,skiff_mps:1.19,reef:1}
const clouds92={stratus_m:273,stratus_width:291,stratus_tau:.128}
const base92={...morning,...feeding,...clouds92,...sledge92,mount:4,mark_x:sledge92.skiff_x,mark_y:7.46,mark_z:sledge92.skiff_z,
 height:6.88,focal_mm:43,eye_m:-1,tripod_m:-1,elevation:.195,yaw:.226,rise:0,pan:0}
plan('dockside',[-1.2,-.44,.028,.739,1.484,2.491].flatMap(yaw=>[
  ['Plan',{channel:80}],['Clay',{channel:18}],['Copper',{}],['Sun',{sun:yaw+.91,altitude:.446}],
  ['Wind',{reef:.572,skiff_heading:2.53}]
].map(([tag,extra])=>[tag+'   /   '+Math.round(57.296*yaw)+'°',{...base92,yaw,...extra},4])),'814x616')
const cargo92=[[-18,48.86],[-12,51.7],[12,52.7],[-26,17],[-3,21],[30,14]]
plan('raftscale',cargo92.flatMap(([skiff_x,skiff_z])=>[0,1,2,3].map(skiffs=>[
  skiff_x+' m   /   '+skiffs,{...yard91,...sledge92,...clouds92,skiffs,skiff_x,skiff_z},3.924])),'842x881')
const train92={...morning,...feeding,...sledge92,...clouds92,skiffs:3,skiff_mps:2.46,skiff_heading:3.108,skiff_spacing:9.8}
plan('crests',[[-16.83,51.841],[-6.746,52.36],[4.87,50.94],[15,51],[-31,27],[11.389,25]].flatMap(([skiff_x,skiff_z])=>[1.19,1.866,2.957,3.915,5.073].map(t=>[
 'Easting '+skiff_x+'   /   '+t+' s',{...train92,...portrait,skiff_x,skiff_z,yaw:-.094,pan:-.061,rise:.086,height:70},t])),'937x538')
plan('traverse',[-.54,-.314,.077,.374,.677].flatMap(yaw=>[1.437,2.814,3.912,5.419,7.023,8.063].map(t=>[
 Math.round(yaw*57.3)+'°   /   '+t+' s',
 {...train92,...dive90,...arch,skiff_x:-28,skiff_z:18.211,skiff_mps:2.67,skiff_heading:2.524,yaw,
 height:63.1,focal_mm:42.06,mark_x:-7.,mark_y:21.33},t])),'931x507')
logTables('fleetproof',base92,[
 ['First',{skiffs:3},4,'Rigs Shell QuadBvh SurfaceMap'],
 ['Alone',{skiffs:0},4,'Rigs Shell SurfaceMap'],
 ['Second',{skiffs:2,skiff_heading:1.179},2.331,'Rigs Shell'],
 ['Leeward',{skiffs:3,skiff_heading:-2.9,skiff_mps:3},6.144,'Rigs Shell'],
 ['Home',{skiffs:3},4,'Rigs Shell'],
 ['Single',{skiffs:1},4,'Rigs Shell']
],'264x186')

const tack93={...base92,skiff_mps:0,sun:.584,altitude:.285}
const beats93=[.77,1.456,2.078,2.71,3.862,5.729,7.338,8.61,11.124]
const portrait93={...tack93,mark_x:-14.656,mark_y:6.77,mark_z:48.842,
  yaw:.214,height:2.82,focal_mm:51.7,pan:-.1,elevation:.056}
plan('searching',[.002,.436,1.973,2.518,-2.718].flatMap(yaw=>beats93.slice(0,6).map(t=>[
  Math.round(yaw*180/Math.PI)+'°   /   '+t+' s',{...portrait93,yaw},t])),'871x581')
plan('wakewind',[.73,.911,1.073].flatMap(reef=>[.072,.92,1.873,2.751,-.71,-1.92].map(yaw=>[
 'Trim '+reef+'   /   '+Math.round(57.3*yaw)+'°',{...tack93,yaw,reef,elevation:.068},3.762])),'871x724')
const course93={...tack93,...dive90,skiff_mps:1.538,skiff_heading:3.033,skiffs:3}
function chase93(t){
 const d=course93.skiff_mps*(t-4)
 return {...course93,mark_x:course93.skiff_x+Math.cos(course93.skiff_heading)*d,
 mark_z:course93.skiff_z+Math.sin(course93.skiff_heading)*d,height:12.48,yaw:-.226,
 mark_y:7.8,eye_m:7.415,tripod_m:1.56,pan:.128,focal_mm:48.127}
}
plan('windshift',[0,.82,-.782].flatMap(yaw=>beats93.slice(1).map(t=>[
 Math.round(57.3*yaw)+'°   /   '+t+' s',{...chase93(t),yaw},t])),'841x489')
logTables('flyproof',course93,[
 ...beats93.map(t=>['Look '+t,{},t,'Rigs Shell']),
 ['Still',{skiff_heading:0,wind_x:1.538,wind_z:0,skiff_mps:1.538},.67,'Rigs Shell']
],'269x185')

const dust94={...tack93,skiff_mps:3,yaw:.363,elevation:.127,pan:-.102,rise:-.173,
 mark_x:-15.874,mark_y:7.128,mark_z:48.942,height:5.058}
const shoes94=[.11,1.71,3,4.369,6.488]
plan('runners',shoes94.flatMap(skiff_mps=>[['Dry',{skiff_wake:0}],['Flight',{cloud_view:24}],['Light',{skiff_wake:.618}],['Nominal',{}],['Deep',{skiff_wake:1.689}]].map(([name,m])=>[
 skiff_mps+' m/s   /   '+name,{...dust94,skiff_mps,...m},4])),'951x506')
plan('flagline',[-.314,.028,.389,.916,2.349].flatMap(yaw=>[0,.51,1,1.65].map(skiff_wake=>[
 Math.round(57.296*yaw)+'°   /   '+skiff_wake,{...course93,...arch,skiff_x:-28,skiff_z:18.211,skiff_mps:2.67,skiff_heading:2.524,yaw,skiff_wake,
 height:63.1,focal_mm:42.06,mark_x:-7.,mark_y:21.33},8.063])),'1041x575')
plan('lookout',[.021,.318,.54,.787].flatMap(yaw=>[.628,1.268,1.778,2.267,2.674,3.073].map(t=>[
 Math.round(57.296*yaw)+'°   /   '+t+' s',{...chase93(t),yaw,pan:.072,skiffs:1,mark_y:7.015,height:7.218,skiff_wake:1.38},t])),'1006x529')
logTables('whiskproof',dust94,[
 ['Main',{skiffs:3},4,'Shell Rigs CrumbMotes'],
 ['Close',{skiffs:3,shutter:0},4,'CrumbMotes'],
 ['Across',{skiffs:3,yaw:-2.3},4,'CrumbMotes'],
 ['Slower',{skiffs:1,skiff_mps:1.7},2.53,'Shell Rigs CrumbMotes'],
 ['Faster',{skiffs:2,skiff_mps:6.387},4.218,'Shell Rigs CrumbMotes'],
 ['Rest',{skiffs:3,skiff_mps:0},4,'CrumbMotes'],
 ['Absent',{skiffs:0},4,'CrumbMotes']
],'304x171')
import {cameraSets} from './camera_runs.mjs'
const cuts95=[.116,.953,1.522,1.797,2.157,2.492,2.946,3.164,3.492,3.874,4.52,5.084,5.741,
 6.138,6.623,6.913,7.282,7.83,8.356,8.921,9.536,10.19,10.721,11.398,12.14,12.91]
for(const [set,dive] of [['bitewatch',false],['leapwatch',true]]){
 const entries=cameraSets(dive).flatMap(([tag,camera])=>cuts95.map(t=>[tag+'   /   '+t+' s',camera(t),t]))
 for(let j=0;j<3;j++){
   const name=set+j
   plan(name,entries.slice(cuts95.length*j,cuts95.length*(1+j)),'808x455')
   const path=resolve(root,name+'.json')
   const jobs=JSON.parse(readFileSync(path))
   for(const job of jobs)job.bounds=true
   writeFileSync(path,JSON.stringify(jobs,null,2))
 }
}

import {draw,spring} from './camera_runs.mjs'
const marks96=[0,.83,1.33,1.68,1.942,2.234,2.639,2.914,3.165,3.28,3.377,3.581,3.92,4.47,4.82,
 5.383,5.915,6.201,6.61,6.982,7.309,7.553,7.89,8.239,8.591,8.94,9.311,9.492,9.629,10.143,
 10.6,10.963,11.295,11.776,12.416,12.957]
function track96(name,cam){
 const jobs=marks96.map((t,i)=>({label:t+' s',live:cam(t),t,size:'832x468',
   id:name+String(i).padStart(3,'0'),bounds:true}))
 saveSet(resolve(root,name+'.json'),JSON.stringify(jobs,null,2))
}
track96('longbreath',draw)
track96('farspring',spring)

logTables('portproof',{},[
 ...[.84,1.623,2.486,3.364,3.924,4.614,5.741,6.822,7.854,8.924,9.91,11.52,12.9].map(t=>['Fold '+t,draw(t),t,'Shell']),
 ['Tuck',spring(6.583),6.583,'Shell'],
 ['Draw',draw(8.924),8.924,'Flights Knock Sources'],
 ['Spring',spring(8.924),8.924,'Flights Knock Impulse']
],'280x160')

const throws97=[
 ['High',{}],
 ['Lower',{throw_m:16.65}],
 ['Low',{throw_m:11.2}],
 ['Fallen',{throw_m:8.18}],
 ['Carry',{throw_m:14.12,sheet_push_s:.481,sheet_bounce:.312}],
 ['Dull',{throw_m:11.74,sheet_push_s:.274,sheet_bounce:.126}],
 ['Flat',{throw_m:9.83,sheet_lift:.32,sheet_push_s:.452,sheet_bounce:.136}],
 ['Left',{throw_m:11.86,wind_x:-6.148,sheet_push_s:.691,sheet_bounce:.278}],
 ['Breeze',{throw_m:12.12,wind_x:-5.911,winnow:.578,settle_mps:4.837,sheet_push_s:.55,sheet_bounce:.325}],
 ['Falling',{throw_m:9.94,sheet_lift:1,sheet_lead:1,tear:1.023,sheet_push_s:.449,sheet_bounce:.373}]
]
const poses97=[2.241,2.485,2.796,3.314,3.754,3.924]
function frames97(name,variants){
 const list=variants.flatMap(([title,p])=>poses97.map(t=>[title+'   /   '+t+' s',
    {...draw(t),...(t<3.3?rise(t):portrait),...p},t]))
 plan(name,list,'832x468')
 const proof=name+'proof'
 // The print otherwise adds a few blue counts even on a vacant pixel.
 plan(proof,list.map(([title,p,t])=>[title,{...p,cloud_view:6,grain:0,diffusion:0,edition:0},t]),'832x468')
 const path=resolve(root,proof+'.json')
 const entries=JSON.parse(readFileSync(path))
 for(const job of entries)job.ext='.png'
 writeFileSync(path,JSON.stringify(entries,null,2))
}
frames97('firstfall',throws97.slice(0,5))
frames97('lastfall',throws97.slice(5))

// The neck can carry its own ropes across the opening long after
// the wave leaves. Separate that source from the ballistic sheet.
const ebb98={throw_m:12.512,sheet_lift:.93,sheet_push_s:.506,sheet_bounce:.352}
const shed98={...ebb98,cling:.168,carry:.061,glide:1}
frames97('lowfall',[
 ['Control',ebb98],
 ['Dry',{...ebb98,coat:0}],
 ['Slip',shed98],
 ['Hitch',{...shed98,cling:.895}],
 ['Sling',{...shed98,carry:.679}]
])
frames97('clearfall',[
 ['Sheet',{...shed98,throw_m:14.78,tear:1.33,fines:.17}],
 ['Fingers',{...shed98,throw_m:14.78,tear:.27,fines:.17}],
 ['Windward',{...shed98,throw_m:13.281,wind_x:-6.355,wind_z:-2.211}],
 ['Leeward',{...shed98,throw_m:13.281,wind_x:2.232,wind_z:-3.182}],
 ['Swing',{...shed98,throw_m:13.281,sheet_turn:.17,tear:1.09,sheet_lift:1}]
])

const slants99=[-.281,-.239,-.208,-.179,-.134,.114]
const fields99=[
 [.382,.286,1.08],[.408,.286,1.08],[.488,.286,1.08],[.488,.804,1.08],[.542,.511,1.48]
]
const brush99=fields99.flatMap(([pleat_m,branches,slack_m])=>slants99.map(pleat_slope=>[
 pleat_m+'   /   '+pleat_slope+'   /   '+branches,{pleat_m,branches,pleat_slope,slack_m}
]))
plan('combed',brush99.map(([label,p])=>[label,{...print82,...p},3.924]),'967x995')
const spot99={mount:0,closeup:1,height:17.17,focal_mm:53.716,eye_m:-1,tripod_m:-1,
   yaw:-.295,elevation:.168,pan:-.19,rise:.48}
plan('closeweave',brush99.map(([label,p])=>[label,{...print82,...p,...spot99},3.924]),'854x738')
const wide99={...print82,pleat_m:.439,pleat_slope:-.208,branches:.467,slack_m:1.08}
const val99=[.933,.719,.47,.232,.08,-.235]
plan('corners',[.782,.556,.172,-.11,-.381].flatMap(turn_in=>val99.map(beak=>[
  beak+'   /   '+turn_in,{...wide99,beak,turn_in},3.924])),'967x995')
plan('liplight',[92,131,162,226,309].flatMap(rim_mm=>[.67,1.081,1.441,1.918,2.518,3.341].map(rim_gain=>[
  rim_mm+' mm   /   '+rim_gain,{...wide99,rim_mm,rim_gain},3.924])),'967x995')
logTables('toneproof',{},[
 ['Draw',draw(8.924),8.924,'Channels Sources Passage Pressure'],
 ['Spring',spring(8.924),8.924,'Pressure']
],'288x162')

const high100={...shed98,tear:.637,fines:.17}
frames97('nearfall',[15.25,15.962,16.574,17.317,18.681].map(throw_m=>
 ['Rise'+throw_m,{...high100,throw_m}]))
const swing100={...high100,throw_m:17.317}
frames97('arcfall',[.78,1.149,1.251,1.352,1.443].map(spread=>
 ['Arc'+spread,{...swing100,spread}]))
const west100={...swing100,spread:1.348}
frames97('splitfall',[
 ['Hard',{...west100,winnow:.091,settle_mps:9.813}],
 ['Crush',{...west100,winnow:.803,settle_mps:8.99}],
 ['Light',{...west100,throw_m:18.681,winnow:.91,settle_mps:5.28}],
 ['Corner',{...west100,wind_x:-5.093,wind_z:-3.871}],
 ['Side',{...west100,sheet_turn:.16,sheet_lift:1,sheet_push_s:.151,sheet_bounce:.192}]
])

const body101={...print82,pleat_m:.408,pleat_slope:-.179,branches:.286,slack_m:1.08}
const clearer101={...body101,dust:.53,dust_path_m:157,dust_height_m:1.85}
plan('lowhaze',[.22,.373,.53,.718,.882].flatMap(dust=>[41,83,121,157,247].map(dust_path_m=>[
    dust+'   /   '+dust_path_m+' m',{...body101,dust,dust_path_m},3.924])),'967x995')
plan('hazebank',[1.17,1.86,2.38,3.17,3.95].flatMap(dust_height_m=>[.016,.25,.48,.624,.789].map(phase_g=>[
    dust_height_m+' m   /   '+phase_g,{...clearer101,dust_height_m,phase_g},3.924])),'967x995')
plan('warmturn',[.147,.209,.249,.308,.376].flatMap(altitude=>[.233,.384,.513,.642,.782].map(sun=>[
    Math.round(sun*57.296)+'°   /   '+Math.round(altitude*57.296)+'°',{...clearer101,sun,altitude},3.924])),'967x995')
plan('bankedge',[.67,.92,1.12,1.28,1.423].flatMap(foredune=>[-11.27,-6.91,-3.68,.976,6.799].map(dune_shift=>[
    foredune+'   /   '+dune_shift+' m',{...clearer101,foredune,dune_shift},3.924])),'967x995')

const edge102={...body101,pleat_m:.488,pleat_slope:-.208,branches:.286,slack_m:1.08,
              turn_in:.172,beak:.719}
for(const [set,rows,cols,first,second] of [
    ['cupedge',[-.19,.126,.427,.711,.919],[.072,.34,.592,.719,.933,1.184],'paddle','beak'],
    ['tuckedge',[.043,.208,.372,.591,.855],[.041,.265,.4,.52,.672,.89],'lip_roll','saddle'],
    ['turnedge',[.748,.837,.929,1.02,1.126],[-2.231,-2.15,-2.073,-2.03,-1.977,-1.884],'jaw','roll'],
    ['nicked',[.117,.28,.458,.676,.934],[.013,.263,.493,.718,.975,1.224],'weathering','skew']
]){
  plan(set,rows.flatMap(x=>cols.map(y=>[x+'   /   '+y,{...edge102,[first]:x,[second]:y},3.924])),'967x995')
}

const down103={...west100,spread:1.443,throw_m:15.25,winnow:.091,settle_mps:9.813}
frames97('swiftfall',[14.36,14.805,15.25,15.695,16.14].map(throw_m=>
 ['Fast'+throw_m,{...down103,throw_m}]))
frames97('widefall',[.008,.052,.139,.186,.255].map(winnow=>
 ['Pick'+winnow,{...down103,winnow}]))
frames97('schism',[
 ['Flute',{...down103,tear:.173}],
 ['Low',{...down103,tear:.319,sheet_lead:.48}],
 ['Flash',{...down103,sheet_push_s:.147,sheet_bounce:.091,sheet_turn:.35}],
 ['Slow',{...down103,sheet_lift:.76,tear:1.046,settle_mps:4.823}],
 ['Pull',{...down103,carry:.008,cling:.09,sheet_turn:.142,tear:1.261}]
])

logTables('dentalproof',{},Array.from({length:7},(_,i)=>{
 const t=4.382+.38*i/6
 return ['Crown '+i,draw(t),t,'Shell SurfaceMap']
}),'292x166')

const red104={...edge102,sun:.528,altitude:.311,dust:.53,dust_path_m:157,dust_height_m:1.17,
   phase_g:.624,foredune:1.14,dune_shift:-5.39,turn_in:.352,beak:.542,paddle:-.038,lip_roll:.575,
   pad_width_m:2.884,pad_stops:4.22,rim_mm:131,rim_gain:1.441,grain:.486}
for(const [set,rows,cols,first,second] of [
    ['blackedge',[-.18,-.108,-.038,.048,.15],[.057,.172,.296,.427,.556,.654],'paddle','turn_in'],
    ['redvault',[.097,.382,.572,.831,.994],[.214,.481,.693,.872,1.131,1.469],'brow','visor'],
    ['heatspot',[2.44,2.684,2.884,3.19,3.596],[3.57,3.861,4,4.22,4.53,4.926],'pad_width_m','pad_stops'],
    ['knuckle',[.064,.212,.428,.783,1.18],[.81,.674,.581,.49,.398,.284],'neck_wear','relief']
]){
  plan(set,rows.flatMap(x=>cols.map(y=>[x+'   /   '+y,{...red104,[first]:x,[second]:y},3.924])),'967x995')
}

const broken105={...down103,tear:.319,sheet_lead:.48}
frames97('uneven',[0,.177,.399,.614,.817].map(sheet_lift=>
 ['Lift'+sheet_lift,{...broken105,sheet_lift}]))
const lobes105={...broken105,sheet_lift:.473}
frames97('partition',[.037,.29,.482,.731,.997].map(sheet_lead=>
 ['Lead'+sheet_lead,{...lobes105,sheet_lead}]))
frames97('shearfall',[
 ['Pass',{...lobes105,sheet_turn:.061}],
 ['End',{...lobes105,sheet_turn:.972}],
 ['Strike',{...lobes105,sheet_turn:.32,sheet_push_s:.152,sheet_bounce:.08}],
 ['Knock',{...lobes105,sheet_turn:.873,sheet_push_s:.763,sheet_bounce:.48}],
 ['Gust',{...lobes105,sheet_turn:.617,wind_x:-6.5,wind_z:-4.13}]
])

// Separate the height of the ejection from how much adjacent jets share.
for(const [set,sheet_lift,heights] of [
 ['updraft',.177,[18.36,20.56,22.88,25.46,28.941]],
 ['midflight',.473,[18.36,20.56,22.88,25.46,28.941]],
 ['vaultfall',.77,[15.75,16.64,17.69,18.83,20.56]]
])frames97(set,heights.map(throw_m=>['Rise'+throw_m,{...broken105,sheet_lift,throw_m}]))

const high106={...red104,pad_width_m:3.19,pad_stops:4.04,brow:.572,neck_wear:.428,
   beak:.568,paddle:.146,roll:-2.15,turn_in:.337,relief:.48,grain:.518}
for(const [set,rows,cols,first,second] of [
 ['clasp',[-.016,.072,.146,.284,.389],[-2.267,-2.206,-2.15,-2.107,-2.045],'paddle','roll'],
 ['bellylift',[.814,.926,1.018,1.08,1.163],[.062,.39,.674,.942,1.225],'shoulder','haunch'],
 ['ripplefold',[.15,.352,.565,.712,.85],[-2.586,-1.81,-1.142,-.376,.32],'collar_rate','cant_m'],
 ['headarc',[-.497,-.572,-.615,-.672,-.739],[.036,.154,.274,.387,.48],'crown','bow']
]){
  plan(set,rows.flatMap(x=>cols.map(y=>[x+'   /   '+y,{...high106,[first]:x,[second]:y},3.924])),'967x995')
}
