import {jobs,save} from './vellum.mjs'
const {live:body,t}=jobs('topcoat')[17]
const lit={arc_gain:.78,arc_turn:.465,arc_half:.31,arc_rays:5}
const label=(k,t)=>k+'   /   '+t
const cases=[
   ['Off',{arc_gain:0},t,'ArcExposure'],
   ['Sun',{},t,'ArcExposure Shell VertexLamps QuadBvh'],
   ['Lens',{yaw:-1.4,pan:.073},t,'ArcExposure'],
   ['Narrow',{arc_half:.012,arc_turn:.78},t,'ArcExposure'],
   ['Opposite',{arc_half:1.32,arc_turn:-1.04},t,'ArcExposure'],
   ['One ray',{arc_rays:1},t,'ArcExposure'],
   ['Many rays',{arc_rays:19},t,'ArcExposure'],
   ['Turn',{},5.195,'ArcExposure Shell VertexLamps'],
   ['Dive',{action:3},6.827,'ArcExposure Shell VertexLamps'],
   ['Again',{},t,'ArcExposure']
]
save('flareproof',cases.flatMap(([label,settings,t,tables])=>tables.split(' ').map(dump=>({
  label,live:{...body,...lit,...settings,channel:24},t,dump,ext:'.png'
}))), '332x320')
function plate(name,heading,rows){
  save(name,rows.map(([label,settings])=>({label,t,live:{...body,...lit,...settings},heading})))
}
plate('rimarc','A strip of light on the turn',
    [.21,.335,.465,.571,.684,.816].flatMap(arc_turn=>[0,.268,.512,.943,1.77].map(arc_gain=>[
       label(arc_turn+' rad',arc_gain),{arc_turn,arc_gain}
    ])))
plate('halfarc','How far the light travels around a ring',
    [.043,.134,.215,.31,.473,.631].flatMap(arc_half=>[.214,.386,.593,.804,1.272].map(arc_gain=>[
       label('Half angle '+arc_half,arc_gain),{arc_half,arc_gain}
    ])))
// When the lens goes behind the animal, the edges should come into
// light in the reverse order. The jaw and the key stay fixed.
save('westward',[-1.105,-.579,-.245,body.yaw,.472,.925,1.583].flatMap(yaw=>[
   ['Off',0,.465],['Close',.76,.254],['Far',.76,.465],['Too wide',1.3,.818]
].map(([setting,arc_gain,arc_turn])=>({
   label:label(yaw+' rad',setting),t,heading:'The lit side at seven angles',
   live:{...body,...lit,arc_gain,arc_turn,yaw,pan:-.062,height:76.35}
}))), '770x793')
