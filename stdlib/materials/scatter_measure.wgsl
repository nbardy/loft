{{COMMON}}
@group(1) @binding(0) var<storage,read_write> SheetSums:array<SheetKernel>;
fn total(i:u32,w:u32,scale:vec3f,ring:bool)->vec4f {
    let centre=SheetPoints[i].point;
    var den=vec3f(centre.w);
    let limit=support(w,ring);
    let far=radius_limit(scale);
    for(var s=-1;s<=1;s+=2){
        var j=i;
        var prev=centre;
        var d=0.;
        for(var k=0u;k<limit;k++){
            j=adjacent(j,s,w,ring);
            if j>=arrayLength(&SheetPoints) {break;}
            let p=SheetPoints[j].point;
            d+=distance(prev.xyz,p.xyz);
            if d>far {break;}
            den+=p.w*gaussian(d,scale);
            prev=p;
        }
    }
    return vec4f(den,1.);
}
@compute @workgroup_size(64) fn measure(@builtin(global_invocation_id) id:vec3u){
    let radius={{SPREAD}}();
    let i=id.x;
    let size=arrayLength(&SheetPoints);
    if radius.w<=0. || i>=size {return;}
    let w=u32({{WIDTH}});
    for(var k=0u;k<profile_count();k++){
        let scale=radius.xyz*width_at(k);
        SheetSums[i+k*size]=SheetKernel(total(i,w,scale,true),total(i,w,scale,false));
    }
}
