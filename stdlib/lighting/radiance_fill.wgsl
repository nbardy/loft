// Include radiance_grid and bind Radiance as array<atomic<u32>>.
// Positions passed to rgRaster are in cell coordinates, at cell corners.
// Resolve ownership before shading. Reserve zero for empty space. Give
// priority to the largest projected coverage, breaking ties by draw order.
// The caller supplies a nonzero 24-bit surface ID and shades each winning
// cell once in a separate dispatch before reducing its radiance.
fn rgTag(id:u32,coverage:f32)->u32 {
    return (id & 0xffffffu) | (u32(round(coverage*255.))<<24u);
}
fn rgDeposit(grid:u32,cell:vec3i,light:u32) {
    if all(cell>=vec3i(0)) && all(cell<vec3i(RG_SIZE)) {
        atomicMax(&Radiance[rgBase(grid,0u)+rgIndex(RG_SIZE,vec3u(cell))],light);
    }
}
fn rgProject(v:vec3f,axis:u32)->vec3f {
    return select(select(v,v.yzx,axis==0u),v.zxy,axis==1u);
}
fn rgCrossing(a:vec2f,b:vec2f,y:f32)->vec2f {
    let span=vec2f(min(a.x,b.x),max(a.x,b.x));
    if abs(b.y-a.y)<1.e-6 {
        return select(vec2f(1.e6,-1.e6),span,abs(y-a.y)<1.e-6);
    }
    let t=(y-a.y)/(b.y-a.y);
    return select(vec2f(1.e6,-1.e6),vec2f(mix(a.x,b.x,t)),t>= -.00001 && t<=1.00001);
}
fn rgRaster(grid:u32,a:vec3f,b:vec3f,c:vec3f,tag:u32){
    let area=cross(b-a,c-a);
    let m=abs(area);
    let axis=select(select(2u,1u,m.y>m.z),0u,m.x>max(m.y,m.z));
    let weight=m[axis];
    if weight<1.e-9 {return;}
    let low=min(a,min(b,c));
    let high=max(a,max(b,c));
    if any(high<vec3f(0.)) || any(low>=vec3f(RG_SIZE)) {return;}
    // Sub-cell rivets and seams keep projected area. A centroid still
    // contributes when a triangle covers no pixel centre at this scale.
    if all(floor(low)==floor(high)) {
        let q=clamp(.5*weight,.016,1.);
        rgDeposit(grid,vec3i(floor(low)),rgTag(tag,q));
        return;
    }
    let p=rgProject(a,axis);
    let q=rgProject(b,axis);
    let r=rgProject(c,axis);
    let start=rgProject(low,axis);
    let end=rgProject(high,axis);
    let size=vec3i(rgProject(vec3f(RG_SIZE),axis));
    let plane=rgProject(area,axis);
    let slope=-plane.xy/plane.z;
    let first=max(vec2i(0),vec2i(floor(start.xy)));
    let last=min(size.xy-1,vec2i(floor(end.xy)));
    let alpha=clamp(weight/max(1.,max(end.x-start.x,end.y-start.y)),.08,1.);
    let word=rgTag(tag,alpha);
    // Project along the dominant normal, clip each row to the three
    // half-planes, then recover depth from the original triangle plane.
    // The cost is proportional to covered area even on a long thin brace.
    for(var y=first.y;y<=last.y;y++){
        let h=clamp(f32(y)+.5,start.y,end.y);
        let e0=rgCrossing(p.xy,q.xy,h);
        let e1=rgCrossing(q.xy,r.xy,h);
        let e2=rgCrossing(r.xy,p.xy,h);
        let left=min(e0.x,min(e1.x,e2.x));
        let right=max(e0.y,max(e1.y,e2.y));
        let xMin=max(first.x,i32(floor(left)));
        let xMax=min(last.x,i32(floor(right)));
        for(var x=xMin;x<=xMax;x++){
            let uv=vec2f(clamp(f32(x)+.5,left,right),h);
            let z=i32(floor(p.z+dot(slope,uv-p.xy)));
            let pos=vec3i(x,y,z);
            let cell=select(select(pos,pos.zxy,axis==0u),pos.yzx,axis==1u);
            rgDeposit(grid,cell,word);
        }
    }
}
