// Filter narrow cut and shoulders in metres. The darker contact shape
// attaches the shoe to a surface much coarser than the width of its sole.
fn runner_marks(p:vec3f,fp:f32,source:vec3f)->vec3f {
    let sled={{SLED}}();
    let fleet={{FLEET}}();
    if fleet.x<.5 || sled.w<=0. {return source;}
    let axis=vec2f(cos(fleet.w),sin(fleet.w));
    let right=vec2f(-axis.y,axis.x);
    let limit=max(0.,sled.x*min(frame.eye.w+1.,8.1));
    let width=sqrt(.048*.048+min(.27,fp*fp/12.));
    var contact=0.;
    var cut=0.;
    var shelf=0.;
    for(var i=0u;i<3u*u32(round(fleet.x));i++){
        let j=209162u+3888u*(i/3u)+81u*(i%3u)+40u;
        let d=p.xz-Shell[j].pos.xz;
        let u=dot(d,axis);
        let v=dot(d,right);
        if abs(v)>2. || u>1.2 || u< -limit-1.4 {continue;}
        contact+=exp(-u*u*3.67-v*v*21.34);
        if limit<=0. {continue;}
        let mark=(1.-smoothstep(-.22,.38,u))*smoothstep(-limit-.16,-.86*limit,u);
        let strength=mark*.048/width*exp(min(0.,u)/(2.1+sled.x*3.71));
        let a=v/width;
        let b=(abs(v)-.142)/width;
        cut+=strength*exp(-.29*a*a);
        shelf+=strength*exp(-.89*b*b)*(.5+.49*sign(v)*dot(key().xz,right));
    }
    let shadow=exp(-min(2.6,contact*1.83+.59*cut)*sled.w);
    return source*shadow+min(1.,shelf*sled.w)*vec3f(.317,.146,.061);
}
