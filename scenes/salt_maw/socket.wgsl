// Find the piece of the deformed inner wall immediately under a sample
// of a replacement tooth. The shell is available here in exactly the
// same triangulation that was used to seat the four sides of the plate.
struct Backing { thickness:f32, through:vec3f, source:vec4f, blurred:vec4f }
fn tooth_support(f:Fragment)->Backing {
    let column=240.*fract(f.uv.x/6.28318530718);
    let x=min(239u,u32(column));
    let u=column-f32(x);
    let s=f.uv.y;
    var top=416u;
    var base=576u;
    for(var j=0;j<8;j++){
        let mid=(top+base)/2u;
        let first=mid*241u+x;
        if mix(Shell[first].uv.y,Shell[first+1u].uv.y,u)>s {top=mid;}else{base=mid;}
    }
    let i=top*241u+x;
    let high=vec2f(Shell[i].uv.y,Shell[i+1u].uv.y);
    let low=vec2f(Shell[i+241u].uv.y,Shell[i+242u].uv.y);
    let bottom=s<mix(low.x,high.y,u);
    let y=select((mix(high.x,high.y,u)-s)/(high.x-low.x),(s-mix(low.x,low.y,u))/(high.y-low.y),bottom);
    let along=select(u,1.-u,bottom);
    let across=clamp(y,0.,1.-along);
    let w=vec3f(1.-along-across,along,across);
    let ids=select(vec3u(i,i+1u,i+241u),vec3u(i+242u,i+241u,i+1u),bottom);
    let a=Shell[ids.x].pos.xyz;
    let b=Shell[ids.y].pos.xyz;
    let c=Shell[ids.z].pos.xyz;
    let n=cross(c-a,b-a);
    let p=w.x*a+w.y*b+w.z*c;
    let d=max(0.,dot(n,f.pos.xyz-p)/max(1.e-9,length(n)));
    var through=vec3f(0.);
    var source=vec4f(0.);
    var blurred=vec4f(0.);
    for(var k=0u;k<3u;k++){
        let id=ids[k];
        through+=w[k]*SurfaceMap[id].through.rgb;
        if id/241u<560u && stain().w>0. {
            let j=(id/241u-416u)*240u+(id%241u)%240u;
            let v=LampRead[1920u+j];
            source+=w[k]*v.source;
            blurred+=w[k]*v.once;
        }
    }
    return Backing(d,through,source,blurred);
}
