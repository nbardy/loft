// Run with agent-build --gpu-share node scenes/optics_library/bridge.cjs.
// Build a disposable sibling of the v4 graph. No edits to the set, mesh or film stock.
const fs = require('node:fs'), path = require('node:path')
const {execFileSync} = require('node:child_process')
const root = path.resolve(__dirname,'../..')
const main = path.join(require('node:os').homedir(),'git/loft')
const loft = process.env.LOFT || main+'/target/lab/loft'
const set = 'scenes/serenity_studies/inserts'
const source = root+'/'+set
const out = root+'/out/optics_library'
fs.mkdirSync(out,{recursive:true})
const m = require(source+'/inserts.cjs')
const rig = require('../orbital_burn/fitted-lens.js')()
const assets = main+'/out/fitted-loft'
const extra = main+'/out/serenity-studies/astra-v4/work/bridge/tables'
const parts = fs.readdirSync(extra).filter(f=>/^extra-.*\.bin$/.test(f))
if(parts.length!==1) throw Error('Expected one Astra v4 bridge Extra table')
const read = name => fs.readFileSync(root+'/'+name,'utf8')
const link = (src,dst) => {if(!fs.existsSync(dst))fs.symlinkSync(src,dst)}
function variant(rows){
  const dir = out+'/'+set
  fs.mkdirSync(dir,{recursive:true})
  for (const key of ['orbital_burn','serenity_studies/baseline','serenity_studies/planet'])
    link(root+'/scenes/'+key,out+'/scenes/'+key)
  link(root+'/stdlib',out+'/stdlib')
  for(const file of fs.readdirSync(source)) {
    if(!/\.(loft|wgsl)$/.test(file)||['extras_scene.loft','extras-surface.wgsl','surface.wgsl'].includes(file))continue
    fs.copyFileSync(source+'/'+file,dir+'/'+file)
  }
  // V4 uses string-based includes. Bind complete library sources in the existing
  // surface slot, and require a unique source anchor at every adaptation.
  function edit(text,anchor,value) {
    const parts=text.split(anchor)
    if(parts.length!==2) throw Error('V4 source drift at '+anchor)
    return parts.join(value)
  }
  let film=read('stdlib/engines/forward_film.loft')
  film=edit(film,'writes [Film0]', 'writes [Unwrapped]')
  film=edit(film,'  pass film_mip_1',`  light_wrap_depth(Unwrapped, scene_depth, Film0, gain: 0.34, thresh: 0.04,
    inner_px: 2.0, outer_px: 5.0, proj_a: ${rows[22]}, proj_b: ${-rows[23]})
  pass film_mip_1`)
  film=film.split('"../post/').join('"../../../stdlib/post/')
  fs.writeFileSync(dir+'/optical_film.loft','use stdlib::post::light_wrap::{light_wrap_depth}\ntarget Unwrapped: rgba16f view\n'+film)
  fs.writeFileSync(dir+'/extras_scene.loft',edit(read(set+'/extras_scene.loft'),'stdlib::engines::forward_film','self::optical_film'))
  let surface=read(set+'/surface.wgsl')
  let entry=read(set+'/extras-surface.wgsl')
  // Differentiate the geometric normals before the cabin cut, never a divergent stock sample.
  entry=edit(entry,'    if extrasCut',`    let normal = normalize(i.N);
    let frame = edge_orthonormal_frame(normal,vec3f(0.,1.,0.));
    let deltaX = dpdx(normal);
    let deltaY = dpdy(normal);
    let gx = vec2f(dot(deltaX,frame[0]),dot(deltaX,frame[1]));
    let gy = vec2f(dot(deltaY,frame[0]),dot(deltaY,frame[1]));
    if extrasCut`)
  entry=edit(entry,'return shade(i);','return shade(i,gx,gy);')
  entry=edit(entry,'let c=shade(i);','let c=shade(i,vec2f(0.),vec2f(0.));')
  fs.writeFileSync(dir+'/extras-surface.wgsl',entry)
  surface=edit(surface,'fn shade(i: Varying)','fn shade(i: Varying,gx:vec2f,gy:vec2f)')
  surface=edit(surface,'    var a=paintJob.metal;',`    var a=paintJob.metal;
    let basis = edge_orthonormal_frame(gn,vec3f(0.,1.,0.));
    let aa = edge_filter_footprint(vec2f(a.rough*a.rough),gn,basis[0],basis[1],gx,gy,1.,.16);
    a.rough = sqrt(length(aa.alpha_xy)*.70710678);`)
  surface=edit(surface,'let scatter=dust*(.45+.55*(1.-nv));',`let dustLayer = glass_laminate_edge(gap,.032,.008,grit,.62,vec3f(.8),.45,nv);
                    let scatter = 1.-dustLayer.transmittance.x;
                    let sn = glass_snell_fresnel(nv,1.,glass_cauchy_ior(1.5168,64.17,532.));
                    let slab = glass_incoherent_slab(vec3f(sn.fresnel),glass_beer_lambert(vec3f(.55),.018/sn.cos_t));
                    seen = slab.reflectance*glass*dustLayer.transmittance;
                    transmit = slab.transmittance.x*dustLayer.transmittance.x;`)
  surface=edit(surface,'transmit*=1.-.135*scatter;','')
  surface=edit(surface,'transmit=max(.90,transmit-dot(inner,vec3f(.33))*.22);','transmit=max(0.,transmit-dot(inner,vec3f(.33))*.22);')
  fs.writeFileSync(dir+'/surface.wgsl',read('stdlib/materials/edge_optics.wgsl')+read('stdlib/materials/glass.wgsl')+surface)
  return dir+'/extras.loft'
}
for (const shot of require(source+'/watch.cjs').filter(x=>['bridge-wide','cockpit-wide-planet'].includes(x.name))){
  const rows=m.frameRows(shot.patch,shot.frame,shot.camera)
  const time=m.frameTime(shot.patch,shot.frame)
  const args=['--size',m.plan.size,'--time',String(time),'--preroll','collect='+(rig.steps(time)-1),'--table','Extra='+extra+'/'+parts[0]]
  for(const key of Object.keys(require(assets+'/assets.json').hashes))args.push('--table',key+'='+assets+'/'+key+'.bin')
  for(const [name,data] of Object.entries({Lens:rows,Gear:rig.gearRows(0),Dials:rig.dials()})){
    fs.writeFileSync(out+'/'+name+'.bin',data)
    args.push('--table',name+'='+out+'/'+name+'.bin')
  }
  for(const side of ['a','b']){
    const graph=side==='a'?source+'/extras.loft':variant(rows)
    execFileSync(loft,['render',graph,...args,'--out',out+'/'+shot.name+'-'+side+'.png'],{stdio:'inherit'})
  }
}
