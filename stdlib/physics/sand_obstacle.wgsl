// For a depth map stored as near and far Z per horizontal pixel,
// project a penetrated grain to the closest free point in its XZ slice.
// The caller supplies column_depth(index), with x > y for empty space.
fn clear_column(p:vec2f,x:f32,z:vec2f,pad:f32)->vec2f {
    if p.y<z.x || p.y>z.y {return vec2f(x,0);}
    let offsets=z-p.y;
    return vec2f(x,select(offsets.y+pad,offsets.x-pad,-offsets.x<offsets.y));
}
fn clear_slice(p:vec2f,lo:f32,dx:f32,n:u32,base:u32)->vec2f {
    let j=i32(floor((p.x-lo)/dx));
    if j<0 || j>=i32(n) {return vec2f(0);}
    let pad=.032*dx;
    var best=clear_column(p,0.,column_depth(base+u32(j)),pad);
    if best.y==0. {return best;}
    for(var r=1;r<=16;r++){
        let left=lo+f32(j+1-r)*dx-pad-p.x;
        let right=lo+f32(j+r)*dx+pad-p.x;
        let limit=min(-left,right);
        if limit*limit>=dot(best,best) {break;}
        for(var side=0u;side<2u;side++){
            let q=select(j-r,j+r,side==1u);
            let d=select(left,right,side==1u);
            var delta=vec2f(d,0.);
            if q>=0 && q<i32(n) {
                delta=clear_column(p,d,column_depth(base+u32(q)),pad);
            }
            if dot(delta,delta)<dot(best,best) {best=delta;}
        }
    }
    return best;
}
