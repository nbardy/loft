// The cockpit set: an interior built for the camera, not the inside of the
// ship's nose (the film cuts into it, so the two are never seen together).
// It keeps the ship's own console (its instrument panels, screens, lamp
// boards, pedestal and the toys), copied triangle for triangle from the baked
// hull (`keep` boxes, extras.cjs), and builds around it with the ship's mesh
// helpers and paints: a tall, nearly upright windscreen of several panes
// behind thin struts, side walls with pipes and panels, a roof with an
// overhead panel, and the pilot's seat as a dark foreground shape. In the
// shot the hull itself is hidden (cabin-mesh.wgsl, Lens[33].y), so only the
// set and the parts are drawn.
//
// Proportions (`proportions` below, one entry per variant):
//   half   windscreen half width at the sill
//   top    height of the windscreen's top edge (the roof)
//   rake   lean back from vertical, radians
//   wrap   how far the side panes turn back toward the walls
const {PI,cos,sin,tan}=Math

const steel=[96,104,108,152], dark=[34,38,41,153], wall=[70,86,92,153], rubber=[34,32,30,126]
const brass=[178,128,70,154], copper=[160,90,52,154], leather=[46,36,30,125], pad=[30,26,24,22]
const quartz=[30,36,40,146]
const lampLit=rgb=>[...rgb,0,3]

// Hull regions whose triangles are copied into the set unchanged: the
// console with its panels, pedestal and toys (clamped below y=0.428 so no
// stray upper canopy shards float above the windscreen sill).
const keep=[
  [[-.15,.29,1.9],[.15,.428,2.08]],
]
// The ship's own two seats fall inside those boxes; they are left out (the
// set has its own seat). Paint codes of the seats (mesh.js bucket, chair.js).
const seats={boxes:[[[.02,.28,1.84],[.135,.56,1.975]],[[-.135,.28,1.84],[-.02,.56,1.975]]],
  codes:[24,22,125,151,126,124,127,0,12,115]}

const sill={y:.425,z:2.085}       // the windscreen's lower edge, just behind the console
const floor=.29, back=1.66, wallX=.27

const proportions={
  // Wide: the windscreen runs nearly the set's width.
  wide:{half:.22,top:.68,rake:.21,wrap:.05},
  // Tall: a little narrower, taller, more upright.
  tall:{half:.19,top:.73,rake:.12,wrap:.07},
}

function cockpitSet(h,name='wide') {
  const p=proportions[name]
  if(!p)throw Error(`Unknown set proportions ${name}: ${Object.keys(proportions).join(', ')}`)
  const H=p.top-sill.y, topZ=sill.z+H*tan(p.rake)
  // Windscreen plane: z at height y.
  const zAt=y=>sill.z+(y-sill.y)*tan(p.rake)
  const glass=(x0,x1,z0,z1)=>h.grid(1,1,(u,v)=>{
    const y=sill.y+H*v, x=x0+(x1-x0)*u, z=zAt(y)+(z1-z0)*u+z0
    return [x,y,z]},quartz)
  // Front panes (one sheet; the struts stand in front of it) and the two
  // wrap panes turning back to the walls.
  glass(-p.half,p.half,0,0)
  for(const s of [-1,1]){
    h.grid(1,1,(u,v)=>{const y=sill.y+H*v;return [s*(p.half+(wallX-p.half)*u),y,zAt(y)-p.wrap*u-.002]},quartz)
  }
  // Thin struts, the sill and the header.
  const strut=(x,dz=0)=>h.beam([x,sill.y,zAt(sill.y)-.004+dz],[x,p.top,zAt(p.top)-.004+dz],.006,.008,dark)
  for(const x of [-p.half*.5,0,p.half*.5])strut(x)
  for(const s of [-1,1]){strut(s*p.half);h.beam([s*wallX,sill.y,zAt(sill.y)-p.wrap-.004],[s*wallX,p.top,zAt(p.top)-p.wrap-.004],.012,.012,dark)}
  h.beam([-wallX,sill.y-.004,sill.z-.006],[wallX,sill.y-.004,sill.z-.006],.012,.012,steel)
  h.beam([-wallX,p.top+.004,topZ-.004],[wallX,p.top+.004,topZ-.004],.016,.014,steel)
  // Below the sill, a solid dark front bulkhead closes all the way down to the
  // floor so space never leaks under the dashboard, plus a clean glareshield ledge.
  h.grid(1,1,(u,v)=>[-wallX+2*wallX*u,floor+(sill.y-floor)*v,sill.z+.004],dark)
  h.grid(1,1,(u,v)=>[-wallX+2*wallX*u,.386,2.025+(sill.z+.004-2.025)*v],dark)
  // Roof from the header back, with two ribs.
  h.grid(1,1,(u,v)=>[-wallX+2*wallX*u,p.top+.012,back+(topZ-back)*v],dark)
  for(const z of [1.78,1.92])h.beam([-wallX,p.top+.004,z],[wallX,p.top+.004,z],.014,.01,steel)
  // Overhead panel hanging into the top of the frame, with lamps.
  h.box(0,p.top-.028,1.93,.15,.04,.08,dark)
  h.box(0,p.top-.049,1.93,.14,.003,.075,wall)
  for(let i=0;i<6;i++)for(let j=0;j<2;j++)
    h.box(-.05+.02*i,p.top-.051,1.905+.05*j,.008,.002,.008,lampLit(i%3===0?[255,60,40]:i%3===1?[255,170,40]:[90,255,140]))
  // Side walls with panels and pipes, cool painted steel (plus lower forward gusset closing to the sill).
  for(const s of [-1,1]){
    h.grid(1,1,(u,v)=>[s*wallX,floor+(p.top-floor)*v,back+(sill.z-p.wrap-back)*u],wall)
    h.grid(1,1,(u,v)=>[s*wallX,floor+(sill.y-floor)*v,(sill.z-p.wrap)+(sill.z+.006-(sill.z-p.wrap))*u],dark)
    for(const [z0,z1] of [[1.7,1.8],[1.82,1.95]])
      h.plate((u,v,d)=>[s*(wallX-.002-d),.47+.06*v,(z0+z1)/2+(z1-z0)/2*u],steel,.004)
    for(const [y,r,m] of [[.55,.006,copper],[.565,.004,brass],[.36,.008,copper]])
      h.pipe([[s*(wallX-.012),y,back],[s*(wallX-.012),y,sill.z-p.wrap-.01]],r,m,[0,1,0],10)
    h.box(s*(wallX-.006),.6,1.87,.004,.02,.03,lampLit([90,220,255]))
    // A lamp board on each wall beside the console: a dark plate of warm lamps.
    h.box(s*(wallX-.01),.47,1.98,.006,.06,.09,dark)
    for(let i=0;i<5;i++)for(let j=0;j<4;j++)
      h.box(s*(wallX-.014),.448+.014*j,1.945+.017*i,.002,.006,.006,lampLit((i+j)%4===0?[255,60,40]:(i+j)%3===0?[90,255,200]:[255,180,60]))
  }
  // Floor.
  h.grid(1,1,(u,v)=>[-wallX+2*wallX*u,floor,back+(sill.z-back)*v],rubber)
  // The pilot's seat (port side), contoured back and headrest as a dark foreground anchor.
  const seatX=-.045
  h.box(seatX,.33,1.9,.088,.02,.09,pad)
  h.box(seatX,.398,1.86,.082,.116,.024,leather)
  h.box(seatX,.472,1.859,.052,.032,.022,leather)
  for(const s of [-1,1])h.box(seatX+s*.044,.39,1.874,.011,.09,.046,pad)
}

if(typeof module!=='undefined')module.exports={cockpitSet,proportions,keep,seats}
