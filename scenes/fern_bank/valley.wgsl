// Authoring coordinates stay in the same metres as the individual stones.
// Positive Z follows the runout of the stream, back towards the observer.
const LIP=vec3f(-.91,2.56,-11.50);
const FALL_WIDTH=.436;
const THROW_M=.732;
const EXTINCTION=vec3f(1.624,.512,1.27);
const BRIDGE=184u;
const RIDGE_START=4641792u;
const ROCK_END=966144u;
const RIDGE_LENGTH=442368u;
fn wilderness()->bool {return studio()==5u;}
fn outdoors()->bool {return studio()==0u || wilderness();}

// A bar on the inside of a bend. Use its toe again to place sorted clasts.
// The 12 cm wash at the bottom remains damp well past the edge of the pool.
fn bar_line(z:f32)->f32 {
    let head=max(0.,-4.37-z);
    return 1.075+.162*(z+2.)+.308*max(0.,z+2.22)*(z+2.22)
        +.41*head*head+.114*cos(z*2.73+.41)+.047*cos(6.61*z+2.32);
}
fn valley_floor(xz:vec2f)->f32 {
    let x=xz.x;
    let z=xz.y;
    let river=x+.47-.45*cos(.51*z);
    let bend=exp(-.278*river*river);
    let deep=-.21-.93*bend-.32*exp(-.67*dot(xz-vec2f(-.9,-10.4),xz-vec2f(-.9,-10.4)));
    let dx=x-bar_line(z)+.054*cos(8.72*x+1.49*z);
    let bank=.151*dx+.221*min(0.,dx)+.46*max(0.,dx-1.34);
    let high=.41*max(0.,-x-1.46);
    let h=max(deep+high,bank);
    return h+.028*sin(5.13*x+3.28*z)*sin(4.91*z-1.93*x)
        +.013*cos(12.*x+18.1*z+.76*sin(13.*x))+.045*cos(.72*x+2.31*z);
}
fn valley_stone(id:u32)->Stone {
    let seed=seed_of_bank();
    let k=seed+id*641u;
    if id==1u {return Stone(vec3f(-.947,.082,1.51),vec3f(1.19,.76,.852),-.369,seed);}
    if id==BRIDGE {return Stone(vec3f(2.064,.148,-4.91),vec3f(1.56,1.34,.72),-.283,k);}
    if id>=181u {return Stone(vec3f(0),vec3f(2.36,1.82,3.86),0.,k);}
    if id<10u {
        let centres=array<vec3f,8>(
            vec3f(-2.121,.29,.193),vec3f(-1.586,.088,-.512),
            vec3f(-2.012,.613,-2.811),vec3f(2.775,.364,-1.964),
            vec3f(.532,.137,-4.49),vec3f(2.871,.328,-4.18),
            vec3f(-2.191,1.54,-1.173),vec3f(-1.097,.224,2.357));
        let sizes=array<vec3f,8>(
            vec3f(.717,.812,.873),vec3f(.46,.421,.689),
            vec3f(.649,1.166,1.212),vec3f(.449,.538,.795),
            vec3f(.573,.429,.61),vec3f(.566,.556,.739),
            vec3f(.681,.504,.974),vec3f(.897,.523,.91));
        return Stone(centres[id-2u],sizes[id-2u],(rand(k+318u)-.5)*1.41,k);
    }
    if id>=173u {
        // Secondary shoulders break the high skyline and occlude the ends
        // of the cross-channel sill. Leave air behind the bridge's opening.
        let centres=array<vec3f,8>(
            vec3f(-2.48,2.69,-3.87),vec3f(-2.89,2.93,-.26),
            vec3f(-2.842,1.55,-7.05),vec3f(-3.291,4.53,-10.58),
            vec3f(1.638,1.741,-8.29),vec3f(2.676,3.74,-5.671),
            vec3f(4.306,2.89,-2.92),vec3f(2.39,6.3,-8.9));
        let sizes=array<vec3f,8>(
            vec3f(.892,1.273,1.436),vec3f(1.137,1.651,1.32),
            vec3f(.867,1.864,1.592),vec3f(1.164,2.576,1.59),
            vec3f(.984,2.37,1.283),vec3f(1.526,1.678,1.307),
            vec3f(1.521,1.901,1.236),vec3f(1.886,2.687,2.184));
        return Stone(centres[id-173u],sizes[id-173u],.91*(rand(k)-.6),k);
    }
    let small=id>=42u;
    let z=mix(-4.43,.947,rand(k+52u));
    let line=bar_line(z);
    let drift=.31*cos(4.75*z+1.4)+.26*rand(k+159u)-.046;
    let gravel_bar=select(.0,.551,small && id%3u==0u);
    var xz=vec2f(line+drift+gravel_bar,z);
    if id%5u==3u {xz=vec2f(-1.12-.26*rand(k),2.38-4.91*rand(k+127u));}
    let r=select(.057+.158*pow(rand(k+1u),2.),.016+.054*pow(rand(k+1u),2.),small);
    let axes=r*vec3f(1.,.283+.491*rand(k+3u),.47+.63*rand(k+4u));
    return Stone(horizontal(xz,valley_floor(xz)+axes.y*(.16+.28*rand(k+5u))),axes,
        2.91*rand(k+6u),k);
}
