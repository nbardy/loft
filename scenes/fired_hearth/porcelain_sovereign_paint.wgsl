// Local metres. Lay the long stroke along the shoulder line, the short
// one against the ribs. Keep the knees and the inside of each wrist clear.
fn ancestorInk(p:vec3f,foot:f32,royal:bool,size:f32)->f32 {
    let x=abs(p.x);
    let left=p.x<0.;
    let signX=select(1.,-1.,left);
    let brush=vec2f(grain3(p*32.),grain3(p*27.+4.6))-.5;
    let pos=p.xy+.0038*brush;
    let arc=vec2f(x+.45*p.z,pos.y);
    if p.y<1.115 {
        let ankle=vec2f(x-.25+.61*p.z,pos.y-.235+.34*(x-.25));
        let hip=vec2f(x-.219+.51*p.z,pos.y-.855+.27*(x-.22));
        let shin=cloudSpray(ankle,vec2f(.59,-.81),.098*size,foot,signX);
        let thigh=cloudSpray(hip,vec2f(.89,.456),.141*size,foot,-signX);
        let toe=cloudSpray(ankle-vec2f(.083,-.093),vec2f(-.95,.312),.067*size,foot,1.);
        return max(max(shin,thigh),toe*.88);
    }
    let chest=vec2f(pos.x+.11*(p.z-.21),pos.y+.13*sin(4.1*pos.x)*pos.x);
    let shift=select(0.,-.038,royal);
    let breast=cloudSpray(chest-vec2f(-.098,1.657+shift),vec2f(-.974,.226),.146*size,foot,1.);
    let rib=cloudSpray(chest-vec2f(.142,1.512+shift),vec2f(.804,.595),.164*size,foot,-1.);
    let waist=cloudSpray(chest-vec2f(-.072,1.343),vec2f(-.89,.456),.118*size,foot,-1.);
    let bud=cloudSpray(chest-vec2f(.168,1.716+shift),vec2f(.995,.10),.073*size,foot,1.);
    let spray=cloudSpray(chest-vec2f(-.192,1.48+shift),vec2f(.587,-.81),.079*size,foot,1.);
    let trunk=max(max(breast,rib),max(max(waist,bud),.82*spray));
    let shoulder=cloudSpray(arc-vec2f(.431,1.778+.021*signX),vec2f(.704,-.71),(.119+.012*signX)*size,foot,signX);
    let elbow=cloudSpray(arc-vec2f(.511,1.396),vec2f(.61,-.792),.086*size,foot,-signX);
    let hand=cloudSpray(arc-vec2f(.725,1.41),vec2f(-.96,-.28),.096*size,foot,signX);
    let plume=cloudSpray(arc-vec2f(.493,1.623),vec2f(.31,.95),.072*size,foot,-signX);
    let arm=max(max(shoulder,elbow),max(hand,.84*plume));
    return mix(trunk,arm,smoothstep(.274,.353,x))*smoothstep(1.126,1.25,p.y);
}
