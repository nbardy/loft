// Which vertices share this surface? Only the trunk chart wraps. The
// tooth margins are free edges, including those touching another row.
struct Chart { start:u32, stride:u32, x:i32, y:i32, height:i32 }
fn chart_of(i:u32)->Chart {
    if i>=209162u {
        let j=i-209162u;
        return Chart(209162u+81u*(j/81u),9u,i32(j%9u),i32((j/9u)%9u),8);
    }
    if i<139057u {return Chart(0u,241u,i32(i%241u),i32(i/241u),576);}
    if i<150721u {
        let j=i-139057u;
        return Chart(139057u+81u*(j/81u),9u,i32(j%9u),i32((j%81u)/9u),8);
    }
    let j=i-150721u;
    return Chart(150721u,257u,i32(j%257u),i32(j/257u),192);
}
fn relative_to(c:Chart,x:i32,y:i32)->u32 {
    var u=c.x+x;
    if c.start==0u {u=(u+240)%240;}
    else {u=clamp(u,0,i32(c.stride)-1);}
    return c.start+u32(u)+c.stride*u32(clamp(c.y+y,0,c.height));
}
