// Exposed stock and tool marks follow the same rest coordinates as the
// rolled donor. The field has no UV perimeter, so use seamless charts.
@group(1) @binding(5) var<storage,read> Wear:array<u32>;
fn wear_load(i:u32)->u32 {return Wear[i];}
var<private> filmLook:vec4f;
fn weatherPlate(c:Coat,p:vec3f,n:vec3f,fp:f32,detail:f32,alloy:bool,paint:bool,polish:f32)->Coat {
    let strength=filmLook.x*detail*select(.58,1.,paint || alloy)*(1.-.83*polish);
    let surface=WearSurface(c.color,c.n,c.rough,c.metal,1.);
    var w=wear_coat(surface,p,n,vec2f(0.),strength,fp);
    // Drag marks run along the hull. Project a fixed tool chart, never a
    // camera-derived basis. The stock already supplies its distant roughness.
    let resolved=1.-smoothstep(.002,.0056,fp);
    let gain=.72*strength*resolved*(1.-smoothstep(.58,.92,abs(n.z)));
    if gain>0. {
        let side=vec3f(.805,.593,0.);
        let du=vec3f(0,0,1);
        let visibility=1.-smoothstep(.57,.91,abs(dot(n,side)));
        var cut=scored_detail(vec2f(p.z,dot(p,side)),du,side,.016,fp);
        cut.slope-=n*dot(n,cut.slope);
        let oxide=WearSurface(.52*w.base,n,.55,.43,.72);
        let fresh=WearSurface(vec3f(.56,.58,.59),n,.18,.98,1.);
        w=wear_finish(w,cut,oxide,fresh,gain*visibility);
    }
    return Coat(w.base,w.normal,w.rough,w.metal,c.glow);
}
fn rigLights(){
    filmLook={{LOOK}}();
    fieldStripCount=0;
    if filmLook.y<=0. {return;}
    // Light cards travel with the camera rig in hull space. Cross(length,
    // width) faces the ship. A cool softbox runs along the raised spine,
    // while the low warm card returns changing light from the drive.
    let gain=filmLook.y;
    fieldStrips[0]=FieldStrip(vec3f(-1.97,1.03,-.43),vec3f(0.,0.,1.48),
        vec3f(-.079,-.142,0.),gain*vec3f(3.6,6.4,9.1));
    let heat=.22+.055*reactorPower();
    fieldStrips[1]=FieldStrip(vec3f(.25,-.32,-2.86),vec3f(1.31,0.,0.),
        vec3f(0.,.099,0.),gain*heat*vec3f(17.8,6.52,1.76));
    fieldStripCount=2;
    fieldStripSamples=select(2,4,filmTier()==2);
    fieldStripShadows=filmLook.z>.5;
    fieldStripBounce=filmLook.w>.5;
}
