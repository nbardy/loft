import {readFileSync,writeFileSync,copyFileSync,existsSync} from 'node:fs'
import {resolve,dirname} from 'node:path'
import {fileURLToPath} from 'node:url'
import {trail} from './trail.mjs'
import {catalog} from './catalog.mjs'
const src=dirname(fileURLToPath(import.meta.url))
const root=resolve(process.env.OUT||'out/sandworm_atlas')
const read=p=>JSON.parse(readFileSync(resolve(root,p),'utf8'))
const titles=Object.fromEntries([...readFileSync(resolve(src,'boards.sh'),'utf8').matchAll(/^board (\w+) (\d+) "([^"]+)" "([^"]+)"/gm)].map(m=>[m[2]+'-'+m[1]+'.webp',[m[3],m[4]]]))
const groups=[
  [1,2,3,11,18,23,28,29,32,39,45,46,59,60,94,95,97,98,132,133,134,135,152,158,159,200],
  [10,14,16,19,20,24,25,31,33,40,41,42,43,44,61,62,63,64,65,66,67,68,71,72,73,74,76,77,81,82,83,85,89,91,93,99,101,107,108,109,110,111,112,113,114,115,116,117,118,119,120,121,126,131,137,138,139,140,141,142,153,163,169,170,171],
  [5,7,8,9,12,17,21,26,34,35,36,37,38,47,48,75,78,79,80,86,96,100,102,103,154,155,156,157,160,161,162,164,165,166,172,173,174,175,176,177,178,191,192,194,195,179,180,181,182,183,184,185,186,187,188],
  [4,6,13,15,22,27,30,49,50,51,52,53,54,55,56,57,58,69,70,84,87,88,90,92,104,105,106,122,123,124,125,127,128,129,130,136,143,144,145,146,147,148,149,150,151,167,168,189,190,193]
]
groups[1].push(199)
groups[3].push(196,197,198)
groups[0].push(201,202,203)
groups[1].push(206,207)
groups[2].push(204,205)
groups[0].push(208,212)
groups[2].push(209,210,211,213)
groups[0].push(214,215,216,218,219)
groups[1].push(217,220,221)
groups[3].push(222,223,224,225,226)
groups[3].push(227,228,229,230)
groups[0].push(231,232,233,234,235,236)
groups[0].push(240,241)
groups[2].push(237,238,239,242,243,244,245)
groups[1].push(246)
groups[3].push(247,248,249,250)
groups[1].push(251)
groups[0].push(252,253,254)
groups[0].push(255)
groups[3].push(256,257,258,259)
groups[0].push(260)
groups[3].push(261)
groups[1].push(262,263,264,265,266)
groups[1].push(267,268,269,270)
groups[1].push(271,272,273)
groups[1].push(274,275,276,277)
groups[1].push(278,279,280)
groups[3].push(281)
groups[1].push(282,283,284,285)
groups[1].push(286,287,288,289)
groups[1].push(290,291,292)
groups[1].push(293,294,295,296)
groups[1].push(297,298,299,300,301)
groups[1].push(302,303,304,305)
groups[1].push(306,307,308,309)
groups[1].push(310,311,312)
groups[2].push(313,314)
groups[1].push(315)
groups[2].push(316,317,318)
groups[2].push(319,320,321,322)
groups[1].push(323,324,325)
groups[1].push(326)
groups[1].push(327,328,330,331)
groups[3].push(329)
groups[1].push(332,333,334)
groups[3].push(335)
groups[1].push(336,337,338)
groups[1].push(339)
groups[1].push(340,341,342,343,344,345)
groups[1].push(346,347,348,349,350)
groups[1].push(351,352,353,354)
groups[3].push(355)
groups[1].push(356,357,358,359)
groups[3].push(360,361,362)
groups[1].push(363,364)
groups[3].push(365,366)
groups[0].push(367)
groups[0].push(368,369,370,371,372)
groups[0].push(373,374,376)
groups[1].push(375,377,378)
groups[0].push(381)
groups[1].push(379,380,382)
groups[0].push(383,384,385)
groups[1].push(386)
groups[3].push(387,388,389)
groups[2].push(390,391,392,393)
groups[2].push(394,395,396,397)
groups[3].push(398,399,400,401,402,403)
groups[1].push(404,405,406)
groups[1].push(407,408,409,410)
groups[1].push(411)
groups[1].push(412,413,414,415,416)
groups[1].push(417,418,419,420,421)
groups[1].push(422,423,424)
groups[0].push(425,428)
groups[1].push(426,427)
groups[3].push(429,430,431,432)
groups[0].push(433,434)
groups[1].push(435,436)
groups[0].push(438)
groups[1].push(437,439)
groups[1].push(440,441,442,443,444,445,446,447,448)
groups[1].push(449,450)
groups[1].push(451,452,453,454)
groups[1].push(455,456)
groups[0].push(462)
groups[1].push(457,458,459,464,465,466)
groups[2].push(460,461)
groups[3].push(463)
groups[0].push(467)
groups[2].push(468,469)
groups[3].push(470,471,472,473)
groups[0].push(474,475,476,477)
groups[1].push(478,479,480,483,484)
groups[3].push(481,482)
groups[0].push(485,486)
groups[2].push(488)
groups[3].push(487)
groups[3].push(489,490)
groups[1].push(491,492,493)
groups[2].push(494,495)
groups[1].push(496,497,498)
groups[1].push(499,500,501)
groups[2].push(502,503)
groups[0].push(507,508,509,510)
groups[1].push(504,505,506)
groups[0].push(511,512,513,514)
groups[1].push(515,516,517,518,519)
groups[0].push(520,521,523)
groups[2].push(522)
groups[0].push(524)
groups[3].push(525)
groups[2].push(526,527)
groups[3].push(528)
groups[2].push(530,531)
groups[3].push(529)
groups[0].push(532)
groups[1].push(533,534)
groups[0].push(535,536)
groups[2].push(537,538)
groups[1].push(540)
groups[2].push(539)
let count=0
// Old links may still refer to earlier names of the same mounted print.
const boards=Object.keys(titles).sort((a,b)=>parseInt(a,10)-parseInt(b,10)).map(x=>{
  const group=groups.findIndex(a=>a.includes(parseInt(x,10)))+1
  if(!group)throw Error('Ungrouped plate '+x)
  if(!existsSync(resolve(root,'boards',x))||!existsSync(resolve(root,'previews',x)))throw Error('Missing plate '+x)
  const study=x.slice(x.indexOf('-')+1,-5)
  count+=read(study+'/manifest.json').length
  return [x,titles[x][0],group,titles[x][1]]
})
if(new Set(boards.map(([path])=>path.slice(path.indexOf('-')+1))).size!==boards.length)throw Error('Duplicate set in boards.sh')
if(boards.some(([path],i)=>parseInt(path,10)!==i+1))throw Error('Incomplete plate sequence')
const stocks=read('grades/swatches.json')
const {target,results}=read('grades/reading2.json')
const tones=[['Reference',target.colors],['Sienna',results.find(x=>x.key==='fitted/fitted002.webp').colors]]
const oxide=read('grades/checks45.json').results.find(x=>x.key==='reproof/dye01.png')
tones.push(['Oxide',oxide.colors])
const umber=read('grades/umber.json')
const chips=col=>col.map(h=>'#'+h)
tones.push(['Umber',chips(umber.records[1].outside)])
const pad=[['Reference',chips(umber.goal)],...umber.records.slice(0,2).map(v=>[v.paper,chips(v.colors)])]
const {rows}=read('sand.json')
const ledger=read('patchproof/ledger.json')
const flights=read('delivery/mass.json')
// Store signed changes in millimetres. Skip stationary runs in the
// time-major buffer. The volumes below always use the original f32 data.
function pack(src){
  const bytes=readFileSync(resolve(root,src))
  if(bytes.length!==rows.length*3072*8)throw Error('Incompatible sand histories')
  const codes=Buffer.alloc(6*bytes.length/8)
  let n=0,skip=0
  const previous=new Int16Array(3072)
  function advance(){
    if(skip===0)return
    codes.writeInt16LE(0,n)
    codes.writeUInt16LE(skip,n+2)
    skip=0;n+=4
  }
  for(let i=0;i<bytes.length/8;i++){
    const h=Math.round(1000*bytes.readFloatLE(8*i))
    if(!Number.isFinite(h)||Math.abs(h)>32767)throw Error('Invalid sand height')
    const j=i%3072,d=h-previous[j]
    if(!d){
      if(++skip===65535)advance()
    }else{
      advance()
      codes.writeInt16LE(d,n)
      n+=2
      previous[j]=h
    }
  }
  advance()
  return codes.subarray(0,n).toString('base64')
}
const capture=(set,lo,hi)=>read(set+'/manifest.json').slice(lo,hi).map(({args})=>({out:set+'/'+args.out,t:args.t}))
const fields=flights.results.map(({rows:r},i)=>({
  mm:pack('delivery/delivery'+['005','009','012'][i]+'.bin'),
  net:r.map(x=>x.measured),slip:r.map(x=>x.exchange),
  air:r.map(x=>x.air),coat:r.map(x=>x.bound),escaped:r.map(x=>x.exported),
  poses:capture('tracked',i*53,(i+1)*53)
}))
fields.push({mm:pack('patchproof/patchproof000.bin'),net:ledger.rows.map(r=>r.sum),slip:ledger.rows.map(r=>r.exchange),poses:capture('action3')})
const beats=read('whip/manifest.json').filter((_,i)=>i%3===0).map(j=>j.args.t)
const tips=read('renew/projections.json')
const html=readFileSync(resolve(src,'folio.html'),'utf8').replace('/*DATA*/null',()=>JSON.stringify({boards,stocks,rows,fields,beats,count,tones,pad,tips}))
const script=html.split('<script>')[1].split('</script>')[0]
new Function(script)
for(const file of ['NORTH_STAR.md','RESEARCH.md','README.md'])copyFileSync(resolve(src,file),resolve(root,file))
const assets=new Set(['README.md','height.webp','veil.webp','grades/swatches.json','grades/agreement.json','grades/reprint.json','grades/checks45.json','grades/reading2.json','selected/manifest.json','spine/frames.json'])
for(const m of html.split('<script>')[0].matchAll(/(?:src|href|poster)="([^"#]+)"/g))assets.add(m[1])
for(const [src] of boards)for(const folder of ['boards','previews'])assets.add(folder+'/'+src)
for(const name of ['clay','whip','cards','cortex','presshead','presslip','pressrise','presswet','action3','editions','tracked','renew','renewlight']){
  for(const {args} of read(name+'/manifest.json'))assets.add(name+'/'+args.out)
}
for(const path of ['wall/manifest.json','oxide.webp','claybank.webp','indigo.webp','portrait.webp','hook.webp','valves.webp',
                   'sundial.webp','spindrift.webp','overhang.webp'])assets.add(path)
for(const j of read('wall/manifest.json'))assets.add('wall/'+j.args.out)
for(const [name] of stocks)assets.add('grades/'+name+'.cube')
for(const name of ['Read me.txt','Salt-Maw.gpl','Salt-Maw.ase','Salt-Maw.css','Salt-Maw.json'])assets.add('grades/'+name)
// The trail reads the completed register.
catalog(boards,assets)
trail(assets)
await import('./portable.mjs')
assets.add('review.html')
for(const name of ['sculpt_mesh','viewer','sessions','release','crown','crest','incline','open','shut','lift','dive'])assets.add('sculpt/'+name+'.js')
assets.add('cousins/cousins005.webp')
for(const name of assets)if(!existsSync(resolve(root,name)))throw Error('Missing '+name)
writeFileSync(resolve(root,'index.html'),html)
writeFileSync(resolve(root,'assets.txt'),['index.html',...assets].join('\n')+'\n')
console.log({plates:boards.length,studies:count,assets:assets.size,bedSamples:rows.length})
