// One piecewise-linear contract drives the .cube exports and the Loft LUT.
// Input and output are display RGB in [0,1]. Red is the fastest axis.
import {mkdirSync,readFileSync,writeFileSync} from 'node:fs'
import {papers} from './papers.mjs'
import {resolve} from 'node:path'
const root=resolve(process.env.OUT||'out/sandworm_atlas','grades')
mkdirSync(root,{recursive:true})
const terms=JSON.parse(readFileSync(new URL('umber.json',import.meta.url)))
const oxide=papers.find(p=>p.name==='Oxide')
const stock=[
 ['Kiln',.30,'180f0e','372616','75341b','bc542b','d7954d','dac99b','fff1c9'],
 ['Saffron',.25,'180e1c','3a2022','713530','ae5836','da9043','efd089','fff6cf'],
 ['Salt',.22,'0e1015','282832','573a37','92563e','bc8662','ded1b6','fffbee'],
 ['Carmine',.26,'120c0f','2c171c','661a1a','aa3420','db6936','f2b474','ffebc4'],
 ['Night',.21,'090c17','152034','2b3b50','545368','96736d','e1aa78','ffe2b5'],
 ['Silver',0,'121212','282828','484848','717171','9c9c9c','cacaca','f6f6f6'],
 JSON.parse(readFileSync(new URL('sienna.json',import.meta.url))),
 ...papers.map(({name,chroma,stops})=>[name,chroma,...stops.split(' ')]),
 ['Umber',oxide.chroma,...oxide.stops.split(' ')],
 ['Camera',1,...Array.from({length:17},(_,i)=>Math.round(255*i/16).toString(16).padStart(2,'0').repeat(3))]
]
const rgb=h=>[0,2,4].map(i=>parseInt(h.slice(i,i+2),16)/255)
const V=a=>'vec3f('+a.map(v=>v.toFixed(8)).join(',')+')'
function smooth(a,b,x){
  const t=Math.min(1,Math.max(0,(x-a)/(b-a)))
  return t*t*(3-2*t)
}
function adjust(c){
  const shift=[0,0,0]
  const chroma=smooth(0,22,255*(Math.max(...c)-Math.min(...c)))
  for(const {centre,radius,dye} of terms){
    const rr=c.reduce((s,t,i)=>s+(255*t-centre[i])**2,0)
    const q=chroma*Math.exp(-.5*rr/radius**2)/255
    for(let i=0;i<3;i++)shift[i]+=q*dye[i]
  }
  return shift
}
let table='',fitted=''
for(const [k,[name,chroma,...colors]] of stock.entries()){
  const palette=colors.map(rgb)
  const last=palette.length-1
  const paper=name==='Umber'?oxide:papers.find(p=>p.name===name)
  if(paper&&last!==16)throw Error('Need 17 stops for '+name)
  const split=paper?' + deposits(c,l,'+V(paper.red)+','+V(paper.gold)+')':''
  const knots=last===6?[0,.16,.29,.43,.61,.8,1]:palette.map((_,j)=>j/last)
  if(name==='Camera')fitted+='    if idx=='+k+'u {return c;}\n'
  else if(last===6)table+='    case '+k+'u: {return Stock('+palette.map(V).join(',')+','+chroma.toFixed(4)+');}\n'
  else fitted+='    if idx=='+k+'u {\n        let values=array('+palette.map(V).join(',')+');\n'+
      '        let y=l*'+last+'.;\n        let i=min('+ (last-1) +'u,u32(y));\n'+
      '        return saturate(mix(values[i],values[i+1u],y-f32(i))+(c-l)*'+chroma.toFixed(4)+split+')'+
      (name==='Umber'?' + umber_shift(c)':'')+';\n    }\n'
  const lines=['TITLE "Salt Maw / '+name+'"','LUT_3D_SIZE 33','DOMAIN_MIN 0 0 0','DOMAIN_MAX 1 1 1']
  for(let z=0;z<=32;z++)for(let y=0;y<=32;y++)for(let x=0;x<=32;x++){
    const c=[x/32,y/32,z/32]
    const l=.25*c[0]+.65*c[1]+.10*c[2]
    let i=0
    while(i<last-1&&l>knots[i+1])i++
    const u=(l-knots[i])/(knots[i+1]-knots[i])
    const excess=c[0]-2*c[1]+c[2]
    const red=smooth(44,84,255*excess)*smooth(.048,.23,l)*(1-smooth(.351,.538,l))
    const gold=smooth(.037,.136,c[1]-c[2])*(1-smooth(-.059,.071,excess))*smooth(.27,.565,l)*(1-smooth(.61,.816,l))
    const shift=j=>paper?(paper.red[j]*red+paper.gold[j]*gold)/255:0
    const clamp=v=>Math.min(1,Math.max(0,v))
    const extra=name==='Umber'?adjust(c):[0,0,0]
    const raw=c.map((a,j)=>clamp(palette[i][j]*(1-u)+palette[i+1][j]*u+(a-l)*chroma+shift(j)))
    lines.push(c.map((a,j)=>(name==='Camera'?a:clamp(raw[j]+extra[j])).toFixed(7)).join(' '))
  }
  writeFileSync(resolve(root,name+'.cube'),lines.join('\n')+'\n')
}
writeFileSync(resolve(root,'swatches.json'),JSON.stringify(stock,null,2))
writeFileSync(new URL('stock.wgsl',import.meta.url),`// Generated from palette.mjs. Stop positions are in display luma.
struct Stock { a:vec3f,b:vec3f,c:vec3f,d:vec3f,e:vec3f,f:vec3f,g:vec3f,k:f32 }
fn stock(i:u32)->Stock{
  switch i {
${table}    default: {return Stock();}
  }
}
// Red curvature separates red tissue and the yellow slope at the
// same luma. Fade it out where the sky begins to share the signal.
fn deposits(c:vec3f,l:f32,red:vec3f,gold:vec3f)->vec3f {
    let excess=c.r-2.*c.g+c.b;
    let r=smoothstep(44.,84.,255.*excess)*smoothstep(.048,.23,l)*(1.-smoothstep(.351,.538,l));
    let y=smoothstep(.037,.136,c.g-c.b)*(1.-smoothstep(-.059,.071,excess))
        *smoothstep(.27,.565,l)*(1.-smoothstep(.61,.816,l));
    return (red*r+gold*y)/255.;
}
fn deposit_at(c:vec3f,centre:vec3f,radius:f32)->f32 {
    let v=(255.*c-centre)/radius;
    return exp(-.5*dot(v,v));
}
fn umber_shift(c:vec3f)->vec3f {
    let chroma=smoothstep(0.,22.,255.*(max(c.r,max(c.g,c.b))-min(c.r,min(c.g,c.b))));
    var shift=vec3f(0.);
${terms.map(t=>'    shift+='+V(t.dye)+'*deposit_at(c,'+V(t.centre)+','+t.radius+'.);').join('\n')}
    return chroma*shift/255.;
}
fn print_stock(c:vec3f,idx:u32)->vec3f {
    let l=dot(c,vec3f(.25,.65,.1));
${fitted}    let s=stock(idx);
    var q=mix(s.a,s.b,saturate(l/.16));
    q=mix(q,s.c,saturate((l-.16)/.13));
    q=mix(q,s.d,saturate((l-.29)/.14));
    q=mix(q,s.e,saturate((l-.43)/.18));
    q=mix(q,s.f,saturate((l-.61)/.19));
    q=mix(q,s.g,saturate((l-.80)/.20));
    return saturate(q+(c-l)*s.k);
}
`)
