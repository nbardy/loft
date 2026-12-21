// Comparative cross sections. Every drawn contour is the intersection
// of a Loft shell and a fixed plane, using the same scale for all cuts.
import {execFileSync} from 'node:child_process'
import {readFileSync,mkdirSync} from 'node:fs'
import {resolve} from 'node:path'
const root=resolve(process.env.OUT||'out/sandworm_atlas')
const [folder,number,title]=process.argv.slice(2)
const {contours}=JSON.parse(readFileSync(resolve(root,folder,'sections.json')))
const W=5830,H=3370
const m=30.6,paper='#1e1917',ivory='#f5dfbd',copper='#df8752',muted='#ba9c80'
const commands=['push graphic-context','viewbox 0 0 '+W+' '+H,'stroke none fill '+paper,'rectangle 0,0 '+W+','+H]
const xy=(x,y)=>x.toFixed(1)+','+y.toFixed(1)
function type(text,x,y,size,font='Avenir-Book',color=ivory){
 commands.push('fill '+color+' stroke none font '+font+' font-size '+size+' text '+xy(x,y)+' "'+text+'"')
}
function line(a,b,c,d,color,size=2){
 commands.push('fill none stroke '+color+' stroke-width '+size+' line '+xy(a,b)+' '+xy(c,d))
}
function circle(x,y,r,color){
 commands.push('fill '+color+' stroke none circle '+xy(x,y)+' '+xy(x+r,y))
}
function shape(cx,cy,points,ink,size,fill='none'){
 commands.push('stroke '+ink+' stroke-width '+size+' fill '+fill+' polygon '+points.map(([x,z])=>xy(cx+m*x,cy+m*z)).join(' '))
}
type('S A L T     M A W       /       A N A T O M Y       '+number,134,117,41,'Avenir-Heavy',copper)
type(title,127,296,158,'Baskerville')
type('Distance below the roots of the three tongues',3226,117,50,'Baskerville')
for(const [i,color,label] of [[0,'#eb6c3b','13.08 m'],[1,'#e9ba76','31.80 m'],[2,'#f8e6ce','6.36 m']]){
 const start=3226+i*657
 line(start,227,start+157,227,color,i?5:41)
 type(label,start+190,245,44,'Menlo-Regular')
}
line(132,374,W-132,374,'#725748',2)
const pad=116,sx=1120
for(const [i,cut] of contours.entries()){
 const cx=pad+sx*(i%5)+sx/2,cy=952+1272*Math.floor(i/5)
 const sample=cut.data[3],ahead=cut.data[4],behind=cut.data[1]
 for(let j=-3;j<=3;j++){
   const d=5*j*m,l=m*15
   line(cx-l,cy+d,cx+l,cy+d,'#38302b')
   line(cx+d,cy-l,cx+d,cy+l,'#38302b')
 }
 shape(cx,cy,sample.points,'#ee703a',6,i===9?'#b14724':'#8f391f')
 for(let j=0;j<sample.points.length;j+=10){
   const [x,z]=sample.points[j]
   line(cx+x*m*.913,cy+z*m*.913,cx+x*m,cy+z*m,'#db6132',3)
 }
 shape(cx,cy,behind.points,'#e9ba76',4)
 shape(cx,cy,ahead.points,'#f8e6ce',5)
 line(cx-44,cy,cx+44,cy,ivory,3)
 line(cx,cy-44,cx,cy+44,ivory,3)
 for(const j of [0,80,160]){
   const [x,z]=sample.points[j]
   circle(cx+x*m,cy+z*m,15,paper)
   circle(cx+x*m,cy+z*m,9,copper)
 }
 type(String(i+1).padStart(2,'0'),cx-458,cy+589,46,'Menlo-Regular',copper)
 type(cut.label,cx-351,cy+591,77,'Baskerville')
 type(sample.area.toFixed(2)+' m²',cx-351,cy+672,45,'Menlo-Regular',ivory)
 type('R/r  '+sample.ratio.toFixed(2),cx+82,cy+672,40,'Menlo-Regular',muted)
}
line(132,3052,W-132,3052,'#725748')
type('The three dots follow the same lines of skin. The last specimen grows a collar.',132,3178,64,'Baskerville')
type('Area and ratio of longest to shortest radius are measured at the coloured section.',134,3270,42,'Avenir-Book',muted)
const x=W-633
line(x,3185,x+10*m,3185,ivory,5)
for(const i of [0,5,10]){
 line(x+i*m,3164,x+i*m,3206,ivory,4)
 type(String(i)+(i===10?' m':''),x+i*m-12,3264,40,'Menlo-Regular')
}
commands.push('pop graphic-context')
mkdirSync(resolve(root,'boards'),{recursive:true})
const out=resolve(root,'boards',number+'-'+folder+'.webp')
execFileSync('magick',['-limit','thread','2','-limit','memory','440MiB','-size',W+'x'+H,'mvg:-','-quality','95',out],{input:commands.join('\n')+'\n'})
console.log(out,W,H)
