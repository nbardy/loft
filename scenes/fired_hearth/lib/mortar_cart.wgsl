// Fixed display sculpture
fn mortarCart(p:vec3f)->vec2f {
    let q=vec3f(abs(p.x),p.yz);
    var a=wheel(q-vec3f(.794,.535,.12),.535);
    let base=carvedWagon(p-vec3f(0,.53,-.134),vec3f(.721,.127,1.114));
    a=addPart(a,base.x,base.y);
    // Recessed lacquer panels and bronze edging on the display plinth.
    let board=q-vec3f(.572,.834,.091);
    let endFace=vec3f(board.xy,abs(board.z)-.599);
    let sideFace=vec3f(board.zy,board.x-.123);
    let frontCut=panelCut(endFace,vec2f(.069,.14),.022);
    let sideCut=panelCut(sideFace,vec2f(.462,.142),.027);
    let carved=max(block(board,vec3f(.094,.222,.57))-.029,-min(frontCut,sideCut));
    a=addPart(a,carved,3.+GRAIN_Z);
    let surround=block(vec3f(board.x,abs(board.y-.035)-.18,board.z),vec3f(.123,.013,.595))-.009;
    a=addPart(a,surround,5.);
    let veneer=block(vec3f(endFace.xy,endFace.z+.023),vec3f(.063,.135,.005))-.004;
    a=addPart(a,veneer,6.);
    a=addPart(a,lotusRelief(endFace-vec3f(0,.037,-.014),.062,1.),5.);
    let stud=length(endFace-vec3f(0,-.077,-.009))-.022;
    a=addPart(a,stud,5.);
    let tile=block(sideFace+vec3f(0,0,.026),vec3f(.451,.131,.006))-.006;
    a=addPart(a,tile,6.+GRAIN_Z);
    let petals=lotusRelief(vec3f(abs(sideFace.x)-.385,sideFace.yz)+vec3f(0,0,.015),.057,1.);
    a=addPart(a,petals,5.);
    a=addPart(a,length(q-vec3f(.679,.946,.11))-.106,5.);
    let v=q-vec3f(.244,1.072,.195);
    let z=.818*v.z+.575*v.y;
    let r=length(vec2f(v.x,.818*v.y-.575*v.z));
    // A discontinuous material step left speckles at grazing angles.
    // Evaluate the decorative bands as separate continuous signed fields.
    let trim=min(abs(z-.711)-.067,abs(z+.264)-.048);
    let shell=max(abs(z-.143)-.64,r-.195);
    a=addPart(a,max(shell,min(.147-r,z-.56)),4.);
    a=addPart(a,block(vec3f(r-.21,trim,0),vec3f(.018,0,.1))-.006,5.);
    let bead=length(vec2f(r-.232,abs(trim+.012)))-.008;
    a=addPart(a,bead,12.);
    a=addPart(a,block(q-vec3f(.51,.31,-1.04),vec3f(.08,.31,.088)),3.);
    return addPart(a,length(q-vec3f(.202,.827,-.898))-.201,9.);
}
