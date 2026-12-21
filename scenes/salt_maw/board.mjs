// Contact prints from Loft stills. Only mounting, typography and resizing
// happen here. All lighting and colour decisions happen in the scene.
import {execFileSync} from 'node:child_process'
import {readFileSync,mkdirSync,renameSync} from 'node:fs'
import {resolve} from 'node:path'
const root=resolve(process.env.OUT||'out/sandworm_atlas')
const [folder,number,title,caption,cols,width,height]=process.argv.slice(2)
const jobs=JSON.parse(readFileSync(resolve(root,folder,'manifest.json')))
const w=+width,h=+height,n=+cols,gap=16,margin=58,top=195
const sx=w+gap,sy=h+68
const W=n*sx-gap+margin*2,H=Math.ceil(jobs.length/n)*sy+top+48
const args=['-limit','thread','2','-limit','memory','384MiB','-size',W+'x'+H,'xc:#1c1917','-gravity','NorthWest']
function type(text,x,y,size,font='Avenir-Heavy',color='#f3e2c3'){
  args.push('-font',font,'-pointsize',String(size),'-fill',color,'-annotate','+'+x+'+'+y,text)
}
type('S A L T   M A W      /      L O F T      +      S T U D I E S                                      '+number,margin,30,19,'Avenir-Heavy','#e18e5a')
type(title,margin-2,58,68,'Baskerville')
type(caption,margin,140,23,'Avenir-Book','#d5c6b3')
jobs.forEach(({args:{out},label},i)=>{
  const x=margin+(i%n)*sx,y=top+Math.floor(i/n)*sy
  args.push('(',resolve(root,folder,out),'-resize',w+'x'+h,')','-geometry','+'+x+'+'+y,'-composite')
  type(String(i+1).padStart(2,'0'),x,y+h+13,18,'Menlo-Regular','#d48555')
  type(label||out,x+44,y+h+9,22,'Avenir-Book')
})
mkdirSync(resolve(root,'boards'),{recursive:true})
const file=resolve(root,'boards',number+'-'+folder+'.webp')
// A large print can span a reservation. Only a completed WebP may
// be picked up by the preview pass or count as an existing board.
execFileSync('magick',[...args,'-quality','95','webp:'+file+'.next'])
renameSync(file+'.next',file)
console.log(file,W,H)
