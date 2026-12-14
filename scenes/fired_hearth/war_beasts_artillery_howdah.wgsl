// Local metres. The saddle pad and both girths use the *same* signed
// mid-surface as the quilt, including its load pleats and hip allowance.
fn saddleLeather(q:vec3f,face:f32,above:f32)->vec2f {
    let z=abs(q.z+.403);
    let reach=drapery().y;
    let skirt=4.288-reach+.13*z*z+.047*cos(6.*z);
    let margin=min(q.y-skirt,1.013-z);
    let pad=rolledApron(face-.158,-margin,.036-face,.049);
    var a=vec2f(pad,select(3.,5.,margin<.044));
    // Solid saddle tree fills the space under each deck runner.
    // Hollow the rails between the two load points. Let the pad cover
    // their lower ends and leave the deck edge proud of the saddle.
    let run=max(q.x,z);
    let arc=4.046+.161*exp(-8.*z*z)+.054*smoothstep(.73,.97,z);
    let tree=hangingHem(max(run-.987,q.y-4.374),arc-q.y,.055);
    a=addPart(a,hangingHem(tree,.093-face,.04),3.);
    let rim=length(vec2f(run-.987,q.y-arc-.04))-.022;
    a=addPart(a,max(rim,.114-face),5.);
    let anchor=block(vec3f(q.x-1.003,q.y-4.217,z-.62),vec3f(.037,.136,.096))-.015;
    a=addPart(a,anchor,6.);
    let boss=length(vec3f(q.x-1.042,q.y-4.269,z-.62))-.043;
    a=addPart(a,boss,5.);

    // The leather follows the raised pad, then passes through a brass
    // keeper. Below the skirt it hugs the outside of the loose quilt.
    let along=z-(.707-.087*smoothstep(1.84,3.79,q.y));
    let rise=smoothstep(-.134,.041,q.y-skirt);
    let skin=face-.089-.096*rise;
    let width=.071+.016*rise;
    let belt=block(vec3f(skin,along,0),vec3f(.022,width,.02))-.008;
    let end=max(-.048-above,q.y-4.362);
    a=addPart(a,max(belt,end),select(6.,3.,abs(along)>width-.013));
    // A broad return turns behind the fringe and lies beneath the belly.
    let edgeX=fringeRoot(clamp(q.z,-1.65,.77)).x+.027;
    let underside=1.082+.109*min(z*z,1.);
    let returnBand=length(vec2f(q.x/edgeX,(q.y-elephantHem(q.z))/(elephantHem(q.z)-underside)))-1.;
    let back=max(abs(returnBand)*.408-.027,max(above-.012,abs(along)-.075));
    a=addPart(a,back,select(6.,3.,abs(along)>.059));
    let keeper=vec2f(along,q.y-3.268);
    let loopEdge=abs(block(vec3f(keeper,0),vec3f(.102,.124,1.)))-.019;
    a=addPart(a,max(loopEdge,abs(skin-.039)-.022),5.);
    let tongue=block(vec3f(along,keeper.y,skin-.044),vec3f(.111,.015,.017));
    a=addPart(a,tongue,5.);
    let pin=length(vec3f(along,abs(keeper.y)-.226,skin-.031))-.028;
    return addPart(a,pin,5.);
}

// Fourfold symmetry is local to the architecture. Fold into the octant
// between a face centre and a corner so each roof rib meets its neighbour.
fn howdah(q:vec3f)->vec2f {
    let z=abs(q.z+.403);
    let u=max(q.x,z);
    let v=min(q.x,z);
    let y=q.y;
    let p=vec3f(u,y,v);
    let deck=block(p-vec3f(0,4.421,0),vec3f(1.051,.068,1.051))-.018;
    var a=vec2f(deck,3.);
    a=addPart(a,block(p-vec3f(1.063,4.451,0),vec3f(.015,.014,1.063)),5.);
    let col=p-vec3f(.746,4.951,.746);
    let shaft=max(length(col.xz)-.067,abs(col.y)-.526);
    a=addPart(a,shaft,3.);
    let collar=block(vec3f(col.x,abs(col.y)-.354,col.z),vec3f(.091,.051,.091))-.008;
    a=addPart(a,collar,select(3.,5.,abs(col.y)>.383));

    let post=vec3f(u-.964,y-4.694,v-.482*round(v/.482));
    a=addPart(a,block(post,vec3f(.037,.226,.037))-.005,3.);
    a=addPart(a,length(post-vec3f(0,.246,0))-.044,5.);
    let rail=block(vec3f(u-.963,abs(y-4.694)-.091,v),vec3f(.036,.023,.966))-.007;
    a=addPart(a,rail,3.);

    // Stepped corbels with a concave lower reveal and projecting end grain.
    let head=block(p-vec3f(.746,5.303,0),vec3f(.081,.078,.914))-.01;
    a=addPart(a,head,3.);
    let bracket=block(vec3f(u-.89,y-5.196,v-.746),vec3f(.194,.114,.071))-.012;
    let cut=length(vec2f(u-1.066,y-5.049))-.193;
    a=addPart(a,max(bracket,-cut),3.);
    let step=block(p-vec3f(.831,5.297,.746),vec3f(.295,.037,.115))-.008;
    a=addPart(a,step,select(3.,5.,u>1.095));
    let rise=drapery().z;
    let knee=lockShape(p,vec3f(.743,5.121,.743),vec3f(1.097,5.316+.697*rise,1.097),.081,.049);
    a=addPart(a,knee,3.);

    let beam=block(p-vec3f(.789,5.23,.341),vec3f(.071,.039,.142));
    let notch=length(vec2f(v-.341,y-5.166))-.102;
    a=addPart(a,max(beam,-notch),3.);
    let lintel=block(p-vec3f(.807,5.253,0),vec3f(.028,.019,.716));
    a=addPart(a,lintel,5.);
    for(var j=0;j<2;j++){
        let tier=f32(j);
        let radius=1.238-.526*tier;
        let t=min(1.,u/radius);
        let s=min(1.,v/radius);
        let bend=rise*(1.-.48*tier)*s*s*s;
        let height=5.327+.402*tier+(.403-.057*tier)*(1.-t)*(1.-t)+bend;
        let offset=y-height;
        let sheet=hangingHem(abs(offset)-.056,u-radius,.023);
        a=addPart(a,sheet,3.);
        let fascia=block(vec3f(u-radius+.027,offset+.037,0),vec3f(.041,.019,.1))-.009;
        a=addPart(a,fascia,5.);
        let hip=length(vec2f((u-v)*.707,offset-.066))-.045;
        a=addPart(a,max(hip,u-radius-.023),3.);
        let rib=abs(v-.142*round(v/.142));
        a=addPart(a,max(length(vec2f(rib,offset-.054))-.016,u-radius),3.);
    }
    // Short clerestory joins the upper tier to the main roof.
    a=addPart(a,block(p-vec3f(0,5.613,0),vec3f(.431,.111,.431))-.02,3.);
    let spire=lockShape(p,vec3f(0,6.064,0),vec3f(0,6.315,0),.093,.008);
    a=addPart(a,spire,5.);
    return addPart(a,max(length(p.xz)-.109,abs(y-6.133)-.021),3.);
}
