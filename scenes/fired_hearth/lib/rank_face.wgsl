// Shared between the marching escort and the articulated first rank.
// Local -X points out of the muzzle. The neck joint is at the origin.
fn rankFace(head:vec3f,i:u32,h:vec2f)->vec2f {
    var hit=h;
    let r=vec3f(head.xy,abs(head.z));
    let mane=egg(head-vec3f(.069,-.014,0),vec3f(.184,.232,.182));
    for(var k=0;k<4;k++){
        let u=f32(k);
        let lock=sweep(r,vec3f(-.031+.062*u,.095-.022*u,.125),
            vec3f(.062+.079*u,-.193+.033*u,.181-.023*u),.081,.011);
        hit=addPart(hit,lock,select(11.,9.,k==2));
    }
    let beard=sweep(r,vec3f(-.022,.016,.108),vec3f(.055,-.223,.162),.092,.021);
    hit=addPart(hit,min(mane,beard),select(11.,9.,i==2u));
    hit=addPart(hit,egg(head-vec3f(-.076,.013,0),vec3f(.137,.147,.141)),9.);
    hit=addPart(hit,egg(head-vec3f(-.194,-.028,0),vec3f(.089,.065,.102)),10.);
    hit=addPart(hit,length(head-vec3f(-.268,.006,0))-.037,4.);
    hit=addPart(hit,length(r-vec3f(-.045,.153,.124))-.057,9.);
    hit=addPart(hit,length(r-vec3f(-.181,.05,.082))-.022,4.);
    return hit;
}
