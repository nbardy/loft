// Fold the fingers toward the palm in the mirrored wrist frame. Positive Z
// is the thumb side. Each segment keeps its length as curl changes.
fn lionHand(p:vec3f,flex:f32)->vec2f{
    let palm=vec3f(.002,-.046,.005);
    var skin=oval(p-palm,vec3f(.043,.063,.064));
    var claw=1.;
    for(var i=0;i<4;i++){
        let f=f32(i)-1.5;
        let short=abs(f-.27);
        let size=1.04-.112*short;
        let spread=.087*f;
        let bend=flex*(1.-.17*f);
        let kn=palm+vec3f(.014-.004*f*f,-.049+.008*short,.03*f);
        let first=.47*bend-.14;
        let second=first+.33+.75*bend;
        let third=second+.27+.46*bend;
        let a=kn+.043*size*vec3f(-sin(first),-cos(first),spread);
        let b=a+.031*size*vec3f(-sin(second),-cos(second),spread*.45);
        let tip=b+.022*size*vec3f(-sin(third),-cos(third),-.02*f);
        let metacarpal=tube(p,vec3f(.023,-.008,.018*f),kn,.014,.019*size);
        var digit=blendD(metacarpal,tube(p,kn,a,.018*size,.0165*size),.009);
        digit=blendD(digit,tube(p,a,b,.017*size,.013*size),.007);
        digit=blendD(digit,tube(p,b,tip,.014*size,.012*size),.006);
        skin=blendD(skin,digit,.011);
        let end=tip+.029*size*vec3f(-sin(third+.43),-cos(third+.43),-.08*f);
        let arch=.005*vec3f(cos(third),-sin(third),0);
        claw=min(claw,taperedLock(p,tip,end,arch,.0095*size));
    }
    let joint=vec3f(-.045,-.071,.071);
    let thumb=joint+vec3f(-.014,-.04,.01-.021*flex);
    skin=blendD(skin,tube(p,vec3f(-.012,-.029,.037),joint,.031,.021),.024);
    skin=blendD(skin,tube(p,joint,thumb,.022,.016),.009);
    claw=min(claw,taperedLock(p,thumb,thumb+vec3f(.011,-.025,-.012),vec3f(-.004,0,.004),.011));
    return pickNear(vec2f(skin,1),claw,4);
}
