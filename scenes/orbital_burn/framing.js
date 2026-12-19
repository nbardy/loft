// One camera library for Loft and the archived WebGL comparison.
const fittedViews={
    Aft:{yaw:2.39,pitch:-.435,roll:-.045,range:7.95,size:3.67,aim:[0,.255,-.21]},
    Glass:{yaw:2.23,pitch:-.39,roll:-.16,range:3.42,size:2.09,aim:[0,.11,-1.62]},
    Approach:{yaw:-0.53,pitch:0.58,roll:-0.33,range:7.800000,size:2.770000,aim:[-0.029,0.01,0.09],aperture:0,sun:105,exposure:1,world:1},
    Overhead:{yaw:-1.84,pitch:0.84,roll:0.21,range:5.960000,size:2.310000,aim:[0,0.04,-0.17],aperture:0,sun:135,exposure:1,world:1},
    Radiator:{yaw:-1.08,pitch:0.675,roll:0.04,range:2.511598,size:0.713673,aim:[-0.3603,0.4775,-0.0661],aperture:0.13,sun:116,exposure:1,world:0},
    Hatch:{yaw:-1.21,pitch:0.591,roll:0.04,range:1.199162,size:0.312569,aim:[-0.2552,0.5876,-0.1909],aperture:0.24,sun:116,exposure:1,world:0},
    Cells:{yaw:-1.91,pitch:0.526,roll:0.06,range:1.679481,size:0.405051,aim:[-0.516734,0.313302,-0.120904],aperture:0.26,sun:21,exposure:1,world:0},
    Shuttle:{yaw:-1.99,pitch:0.29,roll:-0.12,range:0.935604,size:0.143862,aim:[-0.5869,0.1576,-0.3152],aperture:0.42,sun:0,exposure:1,world:0},
    Scoop:{yaw:2.632,pitch:.42,roll:-.32,range:.426,size:.091,near:.024,aim:[1.335755,.282816,.170333],sun:-62,world:0,aperture:.102},
    Intake:{yaw:0.58,pitch:0.266,roll:-0.14,range:0.708187,size:0.218277,aim:[1.355534,0.045734,0.516604],aperture:0.25,sun:0,exposure:1,world:0},
    Cowl:{yaw:1.018,pitch:0.48,roll:0.35,range:0.601383,size:0.171542,aim:[1.3325,0.284,0.128],aperture:0.38,sun:132,exposure:1,world:0},
    Registry:{yaw:-1.23,pitch:0.265,roll:-0.15,range:0.725000,size:0.243000,aim:[-0.339,0.136,1.049],aperture:0.16,sun:92,exposure:1,world:0},
    Dorsal:{yaw:-2.01,pitch:.56,roll:.15,range:8.7,size:3.56,aim:[0,-.03,-.22]},
    Neck:{yaw:-1.82,pitch:.626,roll:.084,range:2.76,size:.88,aim:[-.17,.344,1.094],sun:49,world:1},
    Rake:{yaw:-1.82,pitch:.626,roll:.084,range:2.76,size:.88,aim:[-.17,.344,1.094],sun:139,world:1},
    Cover:{yaw:-1.24,pitch:.73,roll:.016,range:0.8812,size:0.255645,aim:[-0.201297,0.438206,1.30697],sun:109,world:1,aperture:.19},
    Latch:{yaw:-1.09,pitch:.737,roll:-.26,range:0.4024,size:0.097881,near:.029,aim:[-0.21702,0.382092,1.106575],sun:118,world:1,aperture:.19},
    Keeper:{yaw:-1.815,pitch:0.568,roll:0.25,range:0.46,size:0.112,aim:[-0.218,0.39,1.129],sun:92,aperture:0.255,world:1},
    Filler:{yaw:-1.76,pitch:0.732,roll:-0.266,range:0.498,size:0.166,aim:[-0.23,0.33,0.591],sun:122,aperture:0.31,world:1},
    Rail:{yaw:-1.047,pitch:0.73,roll:-0.345,range:0.61,size:0.124,aim:[-0.295,0.381,1.293],sun:137,aperture:0.22,world:1},
    Guard:{yaw:-2.16,pitch:0.633,roll:0.032,range:0.673,size:0.259,aim:[-0.152,0.564,1.62],sun:106,aperture:0.21,exposure:0.86,world:1},
    Saddle:{yaw:-1.004,pitch:0.874,roll:0.116,range:0.633,size:0.248,aim:[-0.126,0.39,0.382],sun:102,aperture:0.22,world:1},
    Seam:{yaw:-1.82,pitch:0.612,roll:0.97,range:0.294,size:0.05,near:0.015,aim:[-0.177,0.437,1.192],sun:114,aperture:0.121,world:1},
    Hinge:{yaw:-2.898,pitch:.54265,roll:.17,range:.4752,size:.1437,near:.028,aim:[-.171383,.438728,1.192133],sun:67,world:1,aperture:.19},
    Vent:{yaw:-1.05,pitch:.594,roll:.224,range:0.6002,size:0.156446,aim:[-0.205045,0.358485,0.844041],sun:95,world:1,aperture:.23},
    Spine:{yaw:-1.38,pitch:.946,roll:-.19,range:1.1313,size:0.317392,aim:[0.019462,0.465391,0.969309],sun:96,world:1,aperture:.18},
    Head:{yaw:-1.01,pitch:.322,roll:-.112,range:1.945,size:.636,aim:[-.118,.396,1.922],sun:92,world:1},
    Quarter:{yaw:-.477,pitch:.184,roll:-.072,range:2.35,size:.853,aim:[-.092,.415,1.938],sun:-26,world:1},
    Brow:{yaw:-1.009,pitch:.533,roll:-.203,range:0.8658,size:0.287977,aim:[-0.23888,0.511589,1.849621],sun:101,world:1,aperture:.125},
    Blinds:{yaw:-.534,pitch:.036,roll:.078,range:.4211,size:.1395,near:.024,aim:[-.274026,.507734,1.825031],sun:-24,world:1,aperture:.141},
    Apron:{yaw:-.63,pitch:.48,roll:.215,range:.732,size:.214,near:.034,aim:[-.024,.296,2.222],sun:-19,world:1,aperture:.21},
    Landing:{yaw:-.67,pitch:.232,roll:.24,range:.411,size:.102,near:.026,aim:[-.019,.215,2.319],sun:96,world:1,aperture:.138},
    Shoulder:{yaw:-1.24,pitch:.41,roll:-.018,range:1.79,size:.636,aim:[-.26,.48,-.11],sun:119,world:1},
    Ridge:{yaw:-1.03,pitch:.74,roll:.14,range:.4745,size:.1356,near:.026,aim:[-.2438,.5934,-.2041],sun:116,world:1,aperture:.205},
    Fin:{yaw:-1.37,pitch:.59,roll:-.23,range:1.1011,size:0.452872,aim:[-0.423099,0.652279,-1.69198],sun:113,world:1,aperture:.16},
    Tip:{yaw:-1.086,pitch:.818,roll:.21,range:.4426,size:.1485,near:.023,aim:[-.4034,.7594,-1.9366],sun:101,world:1,aperture:.148},
    Vane:{yaw:-1.876,pitch:.186,roll:.18,range:.63473,size:.22491,near:.025,aim:[-.39914,.71426,-1.78841],sun:74,world:1,aperture:.13},
    Elbow:{yaw:-.726,pitch:.627,roll:-.14,range:.48291,size:.13588,near:.025,aim:[-.28889,.47212,-1.38753],sun:81,world:1,aperture:.13},
    Returns:{yaw:-.2,pitch:1.29,roll:.27,range:.67368,size:.18594,near:.025,aim:[-.27285,.64302,-1.76417],sun:106,world:1,aperture:.13},
    Bank:{yaw:-1.791,pitch:.804,roll:-.432,range:1.39,size:.591,aim:[-.401,.669,-1.736],sun:-43,world:1,aperture:.112},
    Tail:{yaw:-2.305,pitch:.27,roll:-.16,range:2.1,size:.846,aim:[-.397,.343,-1.742],sun:113,world:1},
    Truss:{yaw:-2.06,pitch:.894,roll:.105,range:2.7,size:.938,aim:[-.78,.183,-.102],sun:99,world:1},
    // The shorter lenses focus on individual fittings, in hull coordinates.
    Ring:{yaw:1.06,pitch:.53,roll:-.34,range:.87,size:.579,aim:[.47,.30,-.896],aperture:.09,sun:112},
    Clamps:{yaw:2.098,pitch:.684,roll:.39,range:.565,size:.191,aim:[.4,.4,-.896],aperture:.17,sun:147},
    Manifold:{yaw:.945,pitch:.39,roll:-.48,range:.463,size:.123,aim:[.472,.271,-.897],aperture:.14,sun:58},
    Band:{yaw:2.28,pitch:.407,roll:.36,range:.55,size:.177,aim:[1.452,.043,.056],aperture:.18,sun:132},
    Collar:{yaw:.616,pitch:.172,roll:.136,range:.72,size:.207,aim:[.469,.27,-1.239],aperture:.39},
    Rivets:{yaw:.735,pitch:.532,roll:.1784,range:.54,size:.138,aim:[.463,.283,-1.242],aperture:.23},
    Studs:{yaw:1.041,pitch:.655,roll:.262,range:.317,size:.043,near:.024,aim:[.47,.277,-1.24],aperture:.095,sun:69},
    Lines:{yaw:1.238,pitch:.796,roll:-.2,range:.48,size:.11,aim:[.398,.326,-1.097],aperture:.177,sun:93},
    Shields:{yaw:2.262,pitch:.526,roll:-.31,range:.414,size:.112,aim:[1.409,.061,-.391],aperture:.22,sun:150},
    Nozzle:{yaw:2.718,pitch:.273,roll:-.16,range:.925,size:.429,aim:[0,0,-2.16],aperture:.14,sun:155},
    Strut:{hangar:true,yaw:-1.018,pitch:.14,roll:-.065,range:.97,size:.49,aim:[-.51,-.733,-.46],power:.18,aperture:.145},
    Turbine:{yaw:2.59,pitch:.558,roll:3.25,range:.78,size:.312,aim:[1.395,.077,-.405],aperture:.43},
    Bridge:{yaw:.956,pitch:.577,roll:.085,range:1.25,size:.795,aim:[0,.396,1.952],aperture:.18},
    Canopy:{yaw:2.96,pitch:1.34,roll:.08,range:.75,size:.279,aim:[.032,.398,1.972],aperture:.067},
    Deck:{yaw:3.12465,pitch:0.35190,roll:0.009,range:0.188582,size:0.259,aim:[0,0.441,1.92],near:0.0025,aperture:0.011,exposure:1.28},
    Console:{yaw:-3.07153,pitch:0.39268,roll:0.085,range:0.185542,size:0.22,aim:[0.109,0.424,1.917],near:0.0025,aperture:0.012,exposure:1.46},
    Aisle:{yaw:-0.11413,pitch:0.01178,roll:-0.045,range:0.254674,size:0.28,aim:[0.017,0.446,1.723],near:0.0025,aperture:0.018,exposure:1.24},
    Wash:{yaw:-0.08314,pitch:-0.08286,roll:-0.009,range:0.048332,size:0.069,aim:[0.055,0.402,2.023],near:0.001,aperture:0.026,exposure:1.17},
    Rex:{yaw:-.36,pitch:.097,roll:-.052,range:.0168,size:.014,aim:[.0545,.405,2.025],near:.0007,aperture:.005,exposure:1.21},
    Pilot:{yaw:3.28,pitch:.802,roll:.147,range:.136,size:.133,aim:[.061,.381,1.980],near:.0035,aperture:.043},
    Panel:{yaw:3.14159,pitch:.555,roll:0,range:.149,size:.181,aim:[0,.383,1.980],near:.004,aperture:.029},
    Scope:{yaw:3.136,pitch:.918,roll:.14,range:.109,size:.094,aim:[-.061,.375,1.974],near:.0035,aperture:.054},
    Gauges:{yaw:2.77,pitch:1.26,roll:-.16,range:.068,size:.046,aim:[.059,.369,1.950],near:.002,aperture:.063},
    Wing:{yaw:.69,pitch:.74,roll:-.14,range:0.4567,size:0.185986,aim:[0.73909,0.022088,-0.141372],aperture:.26},
    Socket:{yaw:.51,pitch:-.84,roll:.12,range:.63,size:.23,aim:[-.077,-.664,-.239],aperture:.31},
    Keel:{yaw:1.81,pitch:-.63,roll:.08,range:7.6,size:3.66,aim:[0,.04,-.21]}
  }
function fittedAxes({yaw,pitch,roll}){
    const {sin,cos}=Math
    const x=sin(yaw),z=cos(yaw),c=cos(pitch),s=sin(pitch),u=cos(roll),v=sin(roll)
    return [[-c*x,-s,-c*z],[u*z-v*x*s,v*c,-u*x-v*z*s],[-v*z-u*x*s,u*c,v*x-u*z*s]]
  }

// One two-sided ray on a click. The same posed triangles carry the glass,
// latch and hardware, with no GPU readback on the interaction path.
function pickHull(p,faces,origin,ray,near=.25,end=faces.length){
  const [x,y,z]=origin,[dx,dy,dz]=ray
  let hit=Infinity
  for(let i=0;i<end;i+=3){
    const a=6*faces[i],b=6*faces[i+1],c=6*faces[i+2]
    const ux=p[b]-p[a],uy=p[b+1]-p[a+1],uz=p[b+2]-p[a+2]
    const vx=p[c]-p[a],vy=p[c+1]-p[a+1],vz=p[c+2]-p[a+2]
    const hx=dy*vz-dz*vy,hy=dz*vx-dx*vz,hz=dx*vy-dy*vx
    const det=ux*hx+uy*hy+uz*hz
    if(Math.abs(det)<1e-12)continue
    const sx=x-p[a],sy=y-p[a+1],sz=z-p[a+2]
    const u=(sx*hx+sy*hy+sz*hz)/det
    if(u<0||u>1)continue
    const qx=sy*uz-sz*uy,qy=sz*ux-sx*uz,qz=sx*uy-sy*ux
    const v=(dx*qx+dy*qy+dz*qz)/det
    if(v<0||u+v>1)continue
    const d=(vx*qx+vy*qy+vz*qz)/det
    if(d>=near && d<25.25 && d<hit)hit=d
  }
  return Number.isFinite(hit)?hit:0
}

if(typeof module!=='undefined')module.exports={fittedViews,fittedAxes,pickHull}
