// node scenes/optics_aaa/serenity/bridge.cjs fast aaa
// Reuse the locked v4 draw, planet, film and animation verbatim in a scratch graph.
// Only this study changes its Extra payload and the surface lighting.
const fs=require('node:fs'),path=require('node:path'),{execFileSync}=require('node:child_process')
const root=path.resolve(__dirname,'../../..')
const home=require('node:os').homedir()
const main=home+'/git/loft'
const set='scenes/serenity_studies/inserts'
const source=root+'/'+set
const out=root+'/out/aaa-serenity'
const gallery=main+'/out/optics_library_aaa'
const loft=main+'/target/lab/loft'
const dir=out+'/'+set
const rig=require('../../orbital_burn/fitted-lens.js')()
const m=require(source+'/inserts.cjs')
const shot=require(source+'/watch.cjs').find(s=>s.name==='cockpit-wide-planet')
const camera={...shot.camera,target:[.158,.463,2.07],lens:.846}
const rows=m.frameRows(shot.patch,84,camera)
const time=m.frameTime(shot.patch,84)
const read=file=>fs.readFileSync(file,'utf8')
const tables=main+'/out/serenity-studies/astra-v4/work/bridge/tables'
const assets=main+'/out/fitted-loft'
const bins=fs.readdirSync(tables).filter(f=>/^extra-.*\.bin$/.test(f))
if(bins.length!==1)throw Error('Expected one v4 Extra table')
fs.mkdirSync(dir,{recursive:true})
fs.mkdirSync(gallery,{recursive:true})
for(const f of ['stdlib','scenes/orbital_burn','scenes/serenity_studies/baseline','scenes/serenity_studies/planet'])
    if(!fs.existsSync(out+'/'+f))fs.symlinkSync(root+'/'+f,out+'/'+f)
for(const f of fs.readdirSync(source))if(/\.(loft|wgsl)$/.test(f))fs.copyFileSync(source+'/'+f,dir+'/'+f)

function pack(){
    const src=fs.readFileSync(tables+'/'+bins[0])
    const a=new Float32Array(src.buffer,src.byteOffset,src.byteLength/4)
    const turn=(i,b,t)=>{
        const y=a[i+1]-(b?rows[b+1]:0),z=a[i+2]-(b?rows[b+2]:0)
        a[i+1]+=y*(Math.cos(t)-1)-z*Math.sin(t)
        a[i+2]+=y*Math.sin(t)+z*(Math.cos(t)-1)
    }
    // Freeze both lever groups once, so the raster and reflected hits agree.
    for(let i=0;i<a.length;i+=16) {
        if(a[i+15]===2){turn(i,88,rows[91]);turn(i+4,0,rows[91])}
        if(a[i+15]>=1){turn(i,64,rows[63]);turn(i+4,0,rows[63]);a[i+15]=0}
    }
    const tris=[]
    for(let k=0;k<330000;k+=3){
        const i=k*16
        if(a[i+2]===0)continue
        const p=[0,1,2].map(j=>[a[i+j],a[i+16+j],a[i+32+j]])
        tris.push({k,lo:p.map(x=>Math.min(...x)),hi:p.map(x=>Math.max(...x)),c:p.map(x=>x[0]+x[1]+x[2])})
    }
    const data=[]
    function build(ts){
        const row=data.length
        const lo=[Infinity,Infinity,Infinity],hi=lo.map(x=>-x)
        for(const t of ts)for(let j=0;j<3;j++){
            lo[j]=Math.min(lo[j],t.lo[j])
            hi[j]=Math.max(hi[j],t.hi[j])
        }
        const leaf=ts.length<=4
        data.push(...lo,0,...hi,leaf?ts.length:0,0,0,0,0,0,0,0,0)
        if(leaf)ts.forEach((t,j)=>data[row+8+j]=t.k)
        else {
            const span=hi.map((x,j)=>x-lo[j])
            const axis=span.indexOf(Math.max(...span))
            ts.sort((a,b)=>a.c[axis]-b.c[axis])
            const mid=ts.length>>1
            build(ts.slice(0,mid));build(ts.slice(mid))
        }
        data[row+3]=342000+data.length/16
    }
    build(tris)
    console.log(tris.length,'opaque triangles,',data.length/16,'nodes')
    fs.writeFileSync(out+'/Extra.bin',Buffer.concat([src,Buffer.from(new Float32Array(data).buffer)]))
    return 342000+data.length/16
}
function edit(s,a,b) {
    const parts=s.split(a)
    if(parts.length!==2)throw Error('Legacy source drift: '+a)
    return parts.join(b)
}
function interval(s,a,b,r){
    const i=s.indexOf(a),j=s.indexOf(b,i)
    if(i<0||j<0)throw Error('Legacy source drift: '+a)
    return s.slice(0,i)+r+s.slice(j)
}
const capacity=pack()
const graph=edit(read(source+'/extras.loft'),'capacity: 342000','capacity: '+capacity)
const split=graph.indexOf('pass sky_b')
if(split<0)throw Error('Missing second exposure')
fs.writeFileSync(dir+'/extras.loft',graph.slice(0,split)+graph.slice(split).replaceAll('surface: "surface.wgsl"','surface: "rear.wgsl"'))
const args=['--size',process.env.SIZE||'1200x520','--time',String(time),'--preroll','collect='+(rig.steps(time)-1),'--table','Extra='+out+'/Extra.bin']
rows.set(args[1].split('x').map(Number),32)
for(const key of Object.keys(require(assets+'/assets.json').hashes))args.push('--table',key+'='+assets+'/'+key+'.bin')
for(const [name,data] of Object.entries({Lens:rows,Gear:rig.gearRows(0),Dials:rig.dials()})){
    fs.writeFileSync(out+'/'+name+'.bin',data)
    args.push('--table',name+'='+out+'/'+name+'.bin')
}
for(const mode of process.argv.slice(2)){
    if(!['fast','aaa','reflection','transmission'].includes(mode))throw Error('Unknown plate')
    const paths=mode==='fast'?0:Number(process.env.SPP||1)
    // Legacy graph already declares Fitting and the Extra slot. Link only
    // the functions of the standalone shader at its existing surface slot.
    const lib=read(__dirname+'/bridge.wgsl')
    let s=read(source+'/surface.wgsl')
    s=interval(s,'    c+=stem*metalStrip','    // Limit the angular',`
    if stem>0. {
        let stock=max(a.base,vec3f(.1));
        let desk=deckPractical(p,n,.5,false)*stock*.61;
        var returned=desk;
        if PATHS>0u {returned=deckReturn(p,n,v,stock,pixel,PATHS);}
        c+=stem*(.98*returned+metalStrip(a,v,normalize(vec3f(.42,-.74,-.52)),vec3f(.8,1.7,2.4),vec3f(1.,0.,0.),.54,.12)+stock*vec3f(.057,.164,.245)*(.4+.6*sat(-n.y)));
    }
`)
    s=edit(s,'if bridge && code==148. {',`if watch && bridge && code==148. {return vec4f(deckScope(chart,P.x>.334)*4.,1.);}
    if bridge && code==148. {`)
    s=interval(s,'                let sill=pow(1.-smoothstep(.385','            }\n        }\n        return vec4f(signDark(seen)',`
                let x=abs(P.x-.172);
                let gap=min(min(P.y-.405+.113*x,.591-.085*x-P.y),min(x-.048,.251+.61*(P.y-.353)-x));
                let grit=.2+.47*lsNoise(P*149.)+.33*lsNoise(P*814.);
                let dust=glass_laminate_edge(gap,.032,.008,grit,.37,vec3f(.8),.55,nv);
                let sn=glass_refract_dir(v,gn,1.,1.5168);
                let wall=.0026/max(sn.cos_t,.001);
                let slab=glass_incoherent_slab(vec3f(sn.fresnel),glass_beer_lambert(vec3f(.6),wall));
                // The parallel exit preserves the distant planet direction.
                // The rear reflection leaves the front at a lateral offset.
                // Split the two specular paths across the two jittered exposures.
                let offset=select(vec3f(0.),2.*wall*(sn.wt+gn*sn.cos_t),BACK && PATHS>0u);
                let reflected=deckMirror(P+offset,gn,v,i.clip.xy,PATHS);
                var weight=slab.reflectance;
                if PATHS>0u {
                    weight=2.*select(vec3f(sn.fresnel),slab.reflectance-vec3f(sn.fresnel),BACK);
                }
                seen=dust.transmittance*weight*reflected;
                seen+=(1.-dust.transmittance)*vec3f(.078,.144,.19);
                transmit=slab.transmittance.x*dust.transmittance.x;
                ${mode==='reflection'?'transmit=0.;':mode==='transmission'?'seen=vec3f(0.);':''}
`)
    for(const back of [true,false])fs.writeFileSync(dir+(back?'/rear.wgsl':'/surface.wgsl'),'const BACK='+back+';\n'+read(root+'/stdlib/materials/glass.wgsl')+'\nconst PATHS='+paths+'u;\n'+lib.slice(lib.indexOf('struct DeckHit'))+s)
    const png=out+'/bridge-'+mode+'.png'
    execFileSync(home+'/.local/bin/agent-build',['--gpu-burst',loft,'render',dir+'/extras.loft',...args,'--out',png],{stdio:'inherit'})
    execFileSync('cwebp',['-quiet','-q','95',png,'-o',gallery+'/bridge-'+mode+'.webp'])
}
