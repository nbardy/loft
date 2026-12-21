'use strict'
;(()=>{
const $=id=>document.getElementById(id)
const {dates,proofs,films,sound,prints,extra,papers,covers,updated,version}=window.trailData
const {entries,exposures}=window.catalog
const pretty=n=>n.toLocaleString('en-US')
function element(tag,text,cls){
 const e=document.createElement(tag)
 if(text!==undefined)e.textContent=text
 if(cls)e.className=cls
 return e
}
function a(text,href){
 const el=element('a',text);el.href=href;return el
}
function img(src,alt){
 const x=new Image();x.alt=alt;x.loading='lazy';x.decoding='async';x.src=src;return x
}
function button(title,click){
 const b=element('button',title);b.onclick=click;return b
}
function date(ms,day=true){
 return new Date(ms).toLocaleString('en-GB',{timeZone:'Asia/Seoul',...(day?{day:'numeric',month:'short'}:{}),hour:'2-digit',minute:'2-digit'})
}
const file=(b,i)=>b.set+'/'+b.rows[i][0]
const unit=b=>b.proof?'Test · '+b.set:'Plate '+b.number
const count=a=>a.reduce((s,x)=>s+x.rows.length,0)
for(const b of entries){
 ;[b.stamp,b.tags]=dates[b.set]
 ;[b.cover,b.thumb]=covers[b.set]
}
for(const b of proofs){
 b.tags=['Working tests'];b.title=b.set.replace(/proof$/,' proof').replaceAll('-',' ')
 b.caption=b.rows[0][1];[b.cover,b.thumb]=covers[b.set]
}
const all=[...entries,...proofs]
const bySet=new Map(all.map(b=>[b.set,b]))
$('when').textContent='Updated '+date(updated)+' KST'
$('tally').textContent=[pretty(entries.length)+' artboards',pretty(exposures)+' frames',films.length+' films',papers.length+' notes'].join('  ·  ')
const buttons=(id,i)=>Array.from($(id).children).forEach((e,k)=>e.setAttribute('aria-pressed',String(k===i)))
function video(i){
 const v=films[i],player=$('film')
 player.pause();player.poster=v.poster;player.src=v.src
 $('filmTitle').textContent=v.name+'  /  '+v.seconds+' s  ·  '+(v.sound?'Stereo':'Silent')
 $('filmOpen').href=v.src;$('strip').href=v.strip;$('filmNote').textContent=v.caption
 buttons('films',i)
}
films.forEach(({name},i)=>$('films').append(button(name,()=>video(i))))
if(films.length)video(0)
if(extra.includes('motion/movement.html'))$('jump').prepend(a('Move the anatomy ↗','motion/movement.html'))
if(extra.includes('anatomy.html'))$('jump').prepend(a('Cut through the mouth ↗','anatomy.html'))
if(extra.includes('cutting.html'))$('films').after(a('Over the ridge   /   Play the 18 shots and compare the cuts ↗','cutting.html'))
for(const path of prints){
 const name=path.split('.')[0],el=a('',path)
 el.append(img(path,name),element('span',name+' ↗'));$('prints').append(el)
}
const names={master_3d:'Stereo mix',mono:'Mono',folds:'Three tips',mouth:'Breath',pressure:'Bed pressure',inlet:'At the lip',front:'The break',curtain:'Falling sand',bank:'At the bank',wind:'Wind'}
Object.assign(names,{dry:'Before resonance',driven:'Inside the throat',transfer:'Impulse response',point:'Point of release',short:'Short crease',wide:'Broad crease','point-mix':'Point · mix','short-mix':'Short · mix','wide-mix':'Broad · mix'})
sound.forEach(({name},i)=>$('mixes').add(new Option(name,i)))
function listen(){ $('listen').src=$('stems').value }
function mix(){
 $('stems').replaceChildren(...sound[+$('mixes').value].clips.map(([key,path])=>new Option(names[key],path)))
 listen()
}
$('mixes').onchange=mix;$('stems').onchange=listen
if(sound.length)mix()
$('listen').onplay=()=>$('film').pause()
$('film').onplay=()=>$('listen').pause()
const N=18
const filters=['All','Form','Movement','Sand','Teeth','Materials','Light & colour','Camera','Working tests']
let kind='All',page=0,subset=[],active=null,frame=0,pin=0,onlyNew=false
const key='loft.salt-maw.last-plate'
try{pin=Number(localStorage.getItem(key))||0}catch{}
const totalNew=()=>Math.max(0,entries.length-pin)
function markers(){
 $('remember').textContent=pin===entries.length?'Read through '+pin+' ✓':'Mark through '+entries.length
 $('unread').hidden=!pin||!totalNew()
 $('unread').textContent=onlyNew?'All dates':totalNew()+' new'
}
$('remember').onclick=()=>{
 pin=entries.length
 try{localStorage.setItem(key,String(pin))}catch{$('remember').textContent='Saved for this visit'}
 onlyNew=false;markers();show()
}
$('unread').onclick=()=>{onlyNew=!onlyNew;kind='All';page=0;show()}
$('fresh').onclick=()=>location.reload()
// Read a tiny sibling file while the page is visible. Do not replace
// the reader's frame, video time or selection when a new plate arrives.
let checking=false
window.inTheCut={}
const pending=['draught','descent','overbank'].filter(id=>!films.some(f=>f.key===id))
const observed=new Map()
function footage(){
 if(document.hidden)return
 for(const key of pending){
   const el=element('script')
   el.src='work-'+key+'.js?at='+Date.now()
   el.onerror=()=>el.remove()
   el.onload=()=>{
     el.remove()
     const f=window.inTheCut[key]
     if(!f||observed.get(key)===f.at)return
     observed.set(key,f.at)
     const bar=element('progress'),panel=element('article')
     bar.max=f.frames;bar.value=f.count;bar.setAttribute('aria-label',f.title+' captured')
     const info=element('div')
     const note=f.label.includes(' / ')?f.label.split(' / ')[0]+'   ·   ':''
     info.append(element('b',f.title+'   /   '+(f.count===f.frames?'Awaiting review':'In progress')),
      element('span',pretty(f.count)+' of '+pretty(f.frames)+' frames captured'),bar,
      element('span',note+'Frame '+(f.index+1)+'   ·   '+date(f.at)))
     panel.id='work-'+key
     if(f.preview&&extra.includes('cutting.html'))info.append(a('Play '+(f.prefix/24).toFixed(1)+' seconds and see the storyboard ↗','cutting.html'))
     panel.append(img(f.still,'Latest decoded frame from '+f.title),info)
     if($(panel.id))$(panel.id).replaceWith(panel)
     else $('work').append(panel)
     $('work').hidden=false
   }
   document.head.append(el)
 }
}
footage()
function edition(){
 if(checking||document.hidden)return
 footage()
 if(!$('notice').hidden)return
 const el=document.createElement('script')
 checking=true
 el.src='logbook-version.js?at='+Date.now()
 el.onerror=()=>{checking=false;el.remove()}
 el.onload=()=>{
   const fresh=window.logbookEdition
   if(fresh&&fresh.version!==version){
     const more=fresh.plates-entries.length
     $('notice').textContent=(more>0?more+' new '+(more===1?'plate':'plates'):'Updated trail')+'  ·  Refresh ↻'
     $('notice').hidden=false
   }
   el.remove();checking=false
 }
 document.head.append(el)
}
$('notice').onclick=()=>location.reload()
document.addEventListener('visibilitychange',edition)
setInterval(edition,60000)
markers()
const controls=['order','layout','search']
function route(b,i=0){
 const q=new URLSearchParams()
 if(b){q.set('set',b.set);q.set('frame',i+1)}
 if(kind!=='All')q.set('topic',kind)
 for(const id of controls)if($(id).value&&$(id).value!==$(id).options?.[0].value)q.set(id,$(id).value)
 if(page&&$('layout').value!=='wall')q.set('page',page)
 return '#'+(q.toString()||'sheets')
}
function record(){history.replaceState(null,'',route(active,frame))}
function card(b){
 const block=element('article')
 const open=a('',route(b,b.cover))
 open.onclick=e=>{if(e.metaKey||e.ctrlKey||e.shiftKey)return;e.preventDefault();study(b,b.cover)}
 const sheet=$('layout').value==='sheet'&&!b.proof
 const mark=element('div','','line')
 mark.append(element('b',unit(b)),element('span',date(b.stamp)))
 open.append(img(sheet?'previews/'+b.plate:file(b,b.cover),b.title),mark,element('h3',b.title))
 const links=element('div','','actions'),start=a(b.rows.length+' frames →',open.href)
 start.onclick=open.onclick
 links.append(start,b.proof?a('Settings ↗',b.proof):a('Full artboard ↗','boards/'+b.plate))
 block.append(open,element('p',b.caption),links)
 return block
}
function wallView(){
 const field=$('tiles')
 let selected=null
 function focus(cell,b){
    if(selected===cell)return
    selected?.removeAttribute('aria-current')
    if(selected)selected.tabIndex=-1
    cell.tabIndex=0;cell.setAttribute('aria-current','true')
    selected=cell
    $('wallLabel').textContent=unit(b)+' · '+date(b.stamp)
    $('wallTitle').textContent=b.title
    $('wallCount').textContent=b.rows.length+' frames   ↗'
    $('wallNote').textContent=b.caption
    $('wallImage').src=b.thumb;$('wallImage').alt=b.title
    $('wallStudy').href=cell.href
    $('wallStudy').onclick=cell.onclick
 }
 field.replaceChildren(...subset.map((b,k)=>{
    const cell=a('',route(b,b.cover))
    cell.tabIndex=-1;cell.dataset.set=b.set
    cell.setAttribute('aria-label',unit(b)+' / '+b.title)
    const thumbnail=img(b.thumb,'')
    cell.append(thumbnail)
    cell.onfocus=()=>focus(cell,b)
    cell.onpointerenter=e=>{if(e.pointerType==='mouse')focus(cell,b)}
    cell.onclick=e=>{
       if(e.metaKey||e.ctrlKey||e.shiftKey)return
       e.preventDefault();focus(cell,b);study(b,b.cover)
    }
    cell.onkeydown=e=>{
       const columns=getComputedStyle(field).gridTemplateColumns.split(' ').length
       const delta={ArrowLeft:-1,ArrowRight:1,ArrowDown:columns,ArrowUp:-columns,Home:-k,End:subset.length-k-1}[e.key]
       if(delta===undefined)return
       e.preventDefault()
       const next=field.children[k+delta]
       if(next){next.focus({preventScroll:true});next.scrollIntoView({block:'nearest'})}
    }
    return cell
 }))
 if(field.children.length)focus(field.firstElementChild,subset[0])
}
$('tileSize').oninput=()=>$('tiles').style.setProperty('--tile',$('tileSize').value+'px')
function show(update=true){
 markers()
 const q=$('search').value.trim().toLowerCase(),id=q.match(/^#?0*(\d+)$/)
 const list=kind==='Working tests'?proofs:entries
 subset=list.filter(b=>(kind==='All'||b.tags.includes(kind))&&(!onlyNew||+b.number>pin)&&
   (!q||(id?+b.number===+id[1]:[b.title,b.set,b.caption,...b.rows.map(r=>r[1])].join(' ').toLowerCase().includes(q))))
 if(($('order').value==='new')===(list===entries))subset.reverse()
 const wall=$('layout').value==='wall'
 const pages=wall?1:Math.max(1,Math.ceil(subset.length/N))
 page=Math.max(0,Math.min(Math.round(page),pages-1))
 buttons('filter',filters.indexOf(kind))
 $('pages').replaceChildren(...Array.from({length:pages},(_,i)=>new Option((i+1)+' / '+pages,i)))
 $('pages').value=String(page)
 $('prev').disabled=page===0;$('next').disabled=page+1===pages
 const start=page*N,rows=wall?subset:subset.slice(start,start+N)
 $('total').textContent=rows.length?(start+1)+'–'+(start+rows.length)+' of '+pretty(subset.length)+(kind==='Working tests'?' tests':' artboards')+' · '+pretty(count(subset))+' frames':'No matches. Try another term or reset the filters.'
 $('wall').hidden=!wall||!rows.length
 $('results').hidden=wall
 $('prev').parentElement.hidden=wall
 if(wall){
    $('results').replaceChildren()
    wallView()
 }else{
    $('tiles').replaceChildren()
    $('results').replaceChildren(...rows.map(card))
 }
 if(update)record()
}
function move(p){page=p;show();$('sheets').scrollIntoView()}
filters.forEach(title=>$('filter').append(button(title,()=>{kind=title;onlyNew=false;page=0;show()})))
for(const id of controls)$(id).oninput=()=>{page=0;show()}
$('clear').onclick=()=>{kind='All';onlyNew=false;markers();$('search').value='';$('order').selectedIndex=$('layout').selectedIndex=0;move(0)}
$('pages').onchange=()=>move(+$('pages').value)
$('next').onclick=()=>move(page+1);$('prev').onclick=()=>move(page-1)
const dialog=$('study')
function study(b,i){
 active=b;frame=Math.max(0,Math.min(b.rows.length-1,Math.round(i)||0))
 const [fileName,label,size,t,live,shutter,path]=b.rows[frame]
 $('sheetNumber').textContent=unit(b)+'   /   '+date(b.stamp)+' KST'
 $('studyTitle').textContent=b.title
 $('essay').textContent=b.caption
 $('large').src=$('original').href=$('full').href=file(b,frame)
 $('large').alt=label
 $('plate').href=b.proof||'boards/'+b.plate
 $('plate').textContent=b.proof?'Settings ↗':'Artboard ↗'
 $('compare').hidden=!!b.proof
 if(!b.proof)$('compare').href='compare.html#a='+Number(b.number)+'.'+(frame+1)+'&b='+Number(b.number)+'.'+(frame===0?b.rows.length:frame)
 $('values').hidden=!!b.proof
 if(!b.proof)$('values').querySelector('pre').textContent=JSON.stringify({fileName,size,t,live:live?{...b.common,...live}:undefined,shutter,path},null,2)
 $('label').textContent=label+'  ·  '+size+(Number.isFinite(t)&&!/\d\s?s\b/.test(label)?'  ·  '+t.toFixed(3)+' s':'')
 $('counter').textContent=(frame+1)+' / '+b.rows.length
 $('at').max=b.rows.length;$('at').value=frame+1
 $('back').disabled=!frame;$('forward').disabled=frame+1===b.rows.length
 const k=subset.indexOf(b)
 $('earlier').disabled=k<1;$('later').disabled=k===-1||k===subset.length-1
 $('link').textContent='Copy link'
 if(!dialog.open)dialog.showModal()
 record()
}
function step(d){
 const b=subset[subset.indexOf(active)+d]
 if(b){page=Math.floor(subset.indexOf(b)/N);study(b,b.cover);dialog.scrollTop=0}
}
$('at').oninput=()=>study(active,Number($('at').value)-1)
$('back').onclick=()=>study(active,frame-1);$('forward').onclick=()=>study(active,frame+1)
$('earlier').onclick=()=>step(-1);$('later').onclick=()=>step(1)
$('link').onclick=async()=>{try{await navigator.clipboard.writeText(location.href);$('link').textContent='Copied'}catch{$('link').textContent='Use address bar'}}
$('dismiss').onclick=()=>dialog.close()
dialog.onclose=()=>{
 if(!active||dialog.open)return
 const p=active
 active=null;show()
 const target=$('layout').value==='wall'?[...$('tiles').children].find(x=>x.dataset.set===p.set):
   [...$('results').querySelectorAll('article>a')].find(x=>x.hash.includes('set='+p.set+'&'))
 target?.focus({preventScroll:true});target?.scrollIntoView({block:'nearest'})
}
dialog.onkeydown=e=>{
 if(e.target.id==='at')return
 if(['ArrowLeft','ArrowRight'].includes(e.key)){
    e.preventDefault()
    const sign=e.key==='ArrowLeft'?-1:1
    if(e.shiftKey)step(sign);else study(active,frame+sign)
 }
}
for(const [no,heading,article] of papers.toReversed()){
 const entry=element('details'),h=element('summary')
 entry.id='note'+no;h.append(element('b','§'+no),document.createTextNode(heading));entry.append(h)
 for(const p of article.split(/\n\n+/))entry.append(element('p',p))
 $('papers').append(entry)
}
$('findNote').oninput=()=>{
 const q=$('findNote').value.toLowerCase().trim()
 for(const entry of $('papers').children)entry.hidden=!entry.textContent.toLowerCase().includes(q)
}
function address(){
 // Opening another bookmarked plate in this tab only changes the
 // fragment. Browsers keep the original script and dialog alive.
 const hash=new URLSearchParams(location.hash.slice(1))
 if(location.hash==='#wall'){hash.set('layout','wall');hash.set('order','old')}
 const b=bySet.get(hash.get('set'))
 if(b||hash.has('topic')||hash.has('page')||controls.some(k=>hash.has(k))){
    kind=filters.includes(hash.get('topic'))?hash.get('topic'):'All'
    page=Number(hash.get('page'))||0;onlyNew=false
    for(const id of controls){
       const q=hash.get(id)
       if(id==='search')$(id).value=q||''
       else $(id).value=[...$(id).options].some(x=>x.value===q)?q:$(id).options[0].value
    }
    show(false)
    if(b){
       if(!subset.includes(b)){kind=b.proof?'Working tests':'All';$('search').value='';show(false)}
       page=Math.floor(subset.indexOf(b)/N)
       show(false);$('sheets').scrollIntoView();study(b,Number(hash.get('frame'))-1)
       return
    }
    $('sheets').scrollIntoView()
 }
 if(dialog.open){active=null;dialog.close()}
 if(/^#note\d+$/.test(location.hash)){
    const entry=$(location.hash.slice(1))
    if(entry){$('findNote').value='';$('findNote').oninput();entry.open=true;entry.scrollIntoView()}
 }
}
show(false)
address()
addEventListener('hashchange',address)
})()
