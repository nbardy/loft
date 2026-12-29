@group(1) @binding(2) var<storage,read> SheetSums:array<SheetKernel>;
fn normaliser(i:u32,ring:bool)->vec3f {
    return select(SheetSums[i].along.xyz,SheetSums[i].around.xyz,ring);
}
fn transfer(i:u32,w:u32,scale:vec3f,ring:bool,offset:u32)->vec4f {
    let origin=source_at(i,offset);
    let den=normaliser(i+offset,ring);
    let limit=support(w,ring);
    let far=radius_limit(scale);
    var result=origin;
    for(var s=-1;s<=1;s+=2){
        var j=i;
        var prev=SheetPoints[i].point;
        var d=0.;
        for(var k=0u;k<limit;k++){
            j=adjacent(j,s,w,ring);
            if j>=arrayLength(&SheetPoints) {break;}
            let p=SheetPoints[j].point;
            d+=distance(prev.xyz,p.xyz);
            if d>far {break;}
            // A shared denominator makes the two fluxes cancel even
            // when the seam and the unrolled side have unequal areas.
            let divisor=max(den,normaliser(j+offset,ring));
            let weight=p.w*gaussian(d,scale)/max(vec3f(1.e-16),divisor);
            result+=weight*(source_at(j,offset)-origin);
            prev=p;
        }
    }
    return vec4f(result,1.);
}
