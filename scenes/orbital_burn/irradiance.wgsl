// One cell owns one word. Zero is unbuilt, one is deliberately empty.
// There is no inter-workgroup dependency and a seek reuses the same map.
@group(1) @binding(0) var<storage,read_write> HullBounce:array<u32>;
{{GEOMETRY}}
fn sculpt()->vec3f {return vec3f(0);}
{{FORM}}
@compute @workgroup_size(4,4,4)
fn bake(@builtin(global_invocation_id) cell:vec3u) {
    let index=cell.x+128u*(cell.y+128u*cell.z);
    if HullBounce[index]!=0u {return;}
    let p=(vec3f(cell)+.5-64.)*.0390625;
    HullBounce[index]=1u;
    // The moving radiator is outside this bake. Keep its light analytical.
    if p.z< -.98 || p.z>2.47 || abs(p.y)>.83 || abs(p.x)>1.62 {return;}
    let h=field(p);
    if abs(h.x)>.063 || h.y==0. {return;}
    let e=vec2f(.009,-.009);
    let g=e.xyy*field(p+e.xyy).x+e.yyx*field(p+e.yyx).x
         +e.yxy*field(p+e.yxy).x+e.xxx*field(p+e.xxx).x;
    if dot(g,g)<1.e-18 {return;}
    let n=normalize(g);
    let origin=p+(.014-h.x)*n;
    let x=normalize(cross(n,select(vec3f(0,1,0),vec3f(1,0,0),abs(n.y)>.92)));
    let y=cross(n,x);
    var bounce=vec3f(0);
    // Cosine-weighted Fibonacci disk. Gather indirect color from the first
    // neighboring surface in each cone and leave the actual sun shadow live.
    for(var i=0;i<16;i++){
        let u=(f32(i)+.5)/16.;
        let a=2.399963*f32(i);
        let d=(x*cos(a)+y*sin(a))*sqrt(u)+n*sqrt(1.-u);
        var reach=.028;
        var free=1.;
        var tint=vec3f(.23,.25,.29);
        for(var j=0;j<8;j++){
            let probe=origin+d*reach;
            if probe.z< -1.14 {break;}
            let hit=field(probe);
            if hit.y!=0. {
                let unblocked=saturate(hit.x/(.33*reach));
                if unblocked<free {
                    let metal=select(vec3f(.255,.259,.283),vec3f(.83,.794,.729),hit.y==1.);
                    tint=select(metal,vec3f(.069,.119,.182),hit.y==5.);
                    free=unblocked;
                }
            }
            reach+=max(.021,.85*hit.x);
            if reach>.83 || free<.012 {break;}
        }
        bounce+=mix(tint*(.8+.35*d.y),vec3f(.59,.68,.827)*saturate(.43-.74*d.y),free);
    }
    HullBounce[index]=pack4x8unorm(vec4f(bounce/16.,1.));
}
