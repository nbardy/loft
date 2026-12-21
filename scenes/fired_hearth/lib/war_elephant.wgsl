// Hem, fringe roots and woven border all follow the same loaded curve.
fn elephantHem(z:f32)->f32 {
    let u=z+.49;
    return 1.587+.225*u*u-.162*exp(-6.*u*u)+.039*sin(6.*z+.36);
}
fn clothFlare(z:f32)->f32 {
    let u=z+.49;
    return .137*hemFlare()+.037*sin(9.*u+.48*sin(4.*u))+.018*cos(17.*u);
}
// Carry the apron over the outer thigh before releasing the pleats.
// The same longitudinal compression locates the fur on the lining.
fn blanketZ(z:f32,y:f32)->f32 {
    let offset=z+.31;
    let hip=1.-smoothstep(2.63,3.98,y);
    return offset*(1.-hip*.556);
}
fn fringeRoot(z:f32)->vec3f {
    let u=blanketZ(z,elephantHem(z))/1.85;
    return vec3f(1.29*sqrt(1.-u*u)+.068+clothFlare(z),elephantHem(z)+.041,z);
}
fn elephantDrape(q:vec3f)->vec2f {
    // Clamp the vertical coordinate below the girth, leaving an air gap
    // between the falling side and the abdomen. Only the cloth is clipped.
    let u=q.z+.49;
    let hem=elephantHem(q.z);
    let above=q.y-hem;
    let drop=1.-smoothstep(hem,3.39,q.y);
    let wall=oval(vec3f(q.x,max(q.y-2.687,0.),blanketZ(q.z,q.y)),vec3f(1.29,1.54,1.85));
    let pleat=clothFlare(q.z+.043*above*sin(5.*u));
    let face=wall-.073-drop*pleat;
    let tack=saddleLeather(q,face,above);
    let edge=1.283-abs(u+.034*drop*sin(5.*q.y));
    let cloth=rolledApron(face-.059,-above,-face-.059,.049);
    let piping=length(vec2f(face-.043,above-.047))-.041;
    let seam=min(edge,above);
    var hit=vec2f(hangingHem(min(cloth,piping),-edge,.038),select(7.,5.,seam<.096));
    hit=addPart(hit,tack.x,tack.y);
    if q.y<2.57 && q.y>.49 && q.x>.32 {
        // Evaluate three adjacent bunches. The transverse spacing limits
        // overlap even as the hair turns out over the loaded hem.
        let index=clamp(round(u/.103),-11.,11.);
        var fur=2.;
        for(var j=-1;j<=1;j++){
            let i=index+f32(j);
            let root=fringeRoot(i*.103-.49);
            let end=root+vec3f(.037+.067*sin(5.*i),-.309-.096*cos(2.41*i),.059*cos(4.*i));
            fur=min(fur,furLock(q,root,end,vec3f(1,0,0),.102+.018*sin(i*2.),.063,.78*sin(1.84*i)));
            let little=root+vec3f(.032,-.016,.041);
            fur=min(fur,furLock(q,little,end+vec3f(.071,.072,.042),vec3f(1,0,0),.05,.046,-.46));
        }
        hit=addPart(hit,fur,2.);
    }
    return hit;
}

fn trunkRelief(p:vec3f)->f32 {
    // Offset the banks of each fold independently. The inside of the
    // hooked tip is compressed, the stretched front surface stays broad.
    let x=p.x;
    let y=p.y+.19*(p.z-2.4)-.46*x*x+.022*sin(11.*x+2.*p.y);
    var folds=skinPleat(y-2.87+.26*x,x-.105,.058,.381,.044);
    folds+=skinPleat(y-2.68-.19*x,x+.143,.041,.368,.032);
    folds+=skinPleat(y-2.513-.063*x,x-.03,.046,.383,.024);
    folds+=skinPleat(y-2.205+.311*x,x-.115,.055,.318,.035);
    folds+=skinPleat(y-2.062+.131*x,x+.131,.038,.263,.021);
    folds+=skinPleat(y-1.819-.22*x,x-.11,.042,.258,.022);
    folds+=skinPleat(y-1.478+.34*x,x+.077,.048,.263,.026);
    folds+=skinPleat(y-1.333+.19*x,x-.046,.033,.226,.019);
    folds+=skinPleat(y-.957-.23*x,x+.059,.038,.198,.019);
    return folds;
}
fn legRelief(q:vec3f,knee:vec3f,ankle:vec3f,side:f32)->f32 {
    let b=q-knee;
    let a=q-ankle;
    let h=b.y+.46*b.x*b.x+.124*b.z+.107*side*b.x;
    let low=a.y+.176*a.z-.153*side*a.x;
    let pad=skinPleat(h+.025,b.x-.074,.079,.441,.045)
           +skinPleat(h+.163-.15*b.x,b.x+.103,.048,.28,.026);
    let rear=skinPleat(h-.117+.14*b.x,b.x,.084,.398,.035);
    let cuff=skinPleat(low-.023,a.z-.122,.066,.428,.036)
            +skinPleat(low+.109+.12*a.x,a.z-.238,.044,.272,.024);
    return mix(rear,pad,smoothstep(-.19,.225,b.z))+cuff*smoothstep(-.15,.17,a.x);
}

fn warElephant(p:vec3f)->vec2f {
    return elephantField(p,controls().z);
}
fn elephantField(p:vec3f,k:f32)->vec2f {
    let q=vec3f(sqrt(p.x*p.x+.0001),p.yz);
    let rib=oval(p-vec3f(0,2.687,-.31),vec3f(1.29,1.54,1.85));
    var d=meld(rib,oval(p-vec3f(0,3.117,1.31),vec3f(.964,1.093,.884)),.44);
    let front=q.z>0.;
    let foot=vec3f(.757,.254,select(-1.29,.923,front)+.206*p.x);
    let ankle=foot+vec3f(.018,.347,-.063);
    let knee=foot+vec3f(.052,.978,select(-.193,.028,front));
    d=meld(d,lockShape(q,knee,foot+vec3f(-.084,2.364,-.111),.419,.621),.34);
    d=meld(d,lockShape(q,ankle,knee,.338,.412),.176);
    d=meld(d,lockShape(q,foot,ankle,.428,.346),.127);
    d=meld(d,oval(q-foot,vec3f(.467,.347,.536)),.114);
    d+=.76*k*legRelief(q,knee,ankle,p.x);
    let trunk=curvedTaper(p,vec3f(0,3.391,1.854),vec3f(-.118,2.082,2.394),vec3f(.063,.826,2.553),.423,.189);
    let curl=curvedTaper(p,vec3f(.063,.826,2.553),vec3f(.104,.182,2.784),vec3f(-.232,.479,2.94),.191,.124);
    let flex=trunkRelief(p)*k*.69;
    d=meld(d,meld(trunk+flex,curl,.103),.279);
    let ear=q-vec3f(1.096,3.104,1.383);
    let fan=vec3f(ear.x-.293*ear.y,ear.y,ear.z+.524*ear.x+.046*sin(8.*ear.x+2.*ear.y));
    let lobe=oval(fan,vec3f(.654,.946,.207));
    let bowl=oval(fan-vec3f(.033,-.063,.278-.054*k),vec3f(.526,.761,.159));
    d=meld(d,-meld(-lobe,bowl,.062),.081);
    // The curled leading edge of the ear turns into the cheek above the tusk.
    let rim=curvedTaper(q,vec3f(.669,3.659,1.744),vec3f(1.086,4.145,1.591),vec3f(1.653,3.667,1.243),.089,.044);
    d=meld(d,rim,.088);
    let cheek=lockShape(q,vec3f(.551,2.994,1.872),vec3f(.55,2.453,2.011),.239,.197);
    d=meld(d,cheek,.101);
    let eye=animalOrbit(d,q-vec3f(.586,3.198,2.004),vec2f(.6,.8),.133,k);
    var a=addPart(vec2f(eye.x,11),eye.y,0.);
    let tusk=curvedTaper(q,vec3f(.537,2.574,1.946),vec3f(.734,1.039,2.416),vec3f(.832,1.625,3.105),.159,.008);
    a=addPart(a,tusk,8.);
    let toe=round(clamp((q.x-foot.x)*4.47,-1.,1.))*.224;
    a=addPart(a,oval(q-foot-vec3f(toe,-.138,.498-abs(toe)*.366),vec3f(.112,.151,.106)),8.);
    let rug=elephantDrape(q);
    a=addPart(a,rug.x,rug.y);
    let brow=oval(p-vec3f(0,3.117,1.31),vec3f(.964,1.093,.884));
    let edge=3.514+.521*q.x;
    a=addPart(a,max(abs(brow-.065)-.073,edge-q.y),select(7.,5.,q.y<edge+.084));
    let seat=howdah(q);
    return addPart(a,seat.x,seat.y);
}
