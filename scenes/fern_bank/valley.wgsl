// Authoring coordinates stay in the same metres as the individual stones.
// Positive Z follows the runout of the stream, back towards the observer.
const LIP=vec3f(-.91,2.56,-11.50);
const FALL_WIDTH=.436;
const THROW_M=.732;
// Apparent attenuation of downwelling irradiance differs from the loss
// of image contrast along a sightline. Forward scattering can still
// illuminate a pebble even after it has obscured a distant one.
const WATER_IOR=1.333;
const DOWNWELLING=vec3f(.674,.352,.71);
const EXTINCTION=vec3f(1.43,.814,1.61);
fn bed_uv(xz:vec2f)->vec2f {return (xz+vec2f(4.8,14.3))/vec2f(9.6,19.2);}
const BRIDGE=184u;
const REVEAL=vec3f(.962,.779,1.034);
const RIDGE_START=4704000u;
const ROCK_END=1028352u;
const RIDGE_LENGTH=442368u;
fn wilderness()->bool {return studio()==5u;}
const GRAVEL=220u;
fn clast_index(id:u32)->u32 {return select(id-10u,id-GRAVEL+160u,id>=GRAVEL);}
fn clast_id(index:u32)->u32 {return select(10u+index,GRAVEL+index-160u,index>=160u);}
fn bed_load(id:u32)->bool {return wilderness() && ((id>=10u && id<170u) || id>=GRAVEL);}
fn outdoors()->bool {return studio()==0u || wilderness();}

// A bar on the inside of a bend. Use its toe again to place sorted clasts.
// The 12 cm wash at the bottom remains damp well past the edge of the pool.
fn bar_line(z:f32)->f32 {
    let head=max(0.,-4.37-z);
    // A narrow scour channel at the head widens below the arch.
    // The dry clasts and wrack use the same contour as the sand.
    let scour=.418*exp(-.284*(z+3.124)*(z+3.124));
    // The bypass behind the downstream boulder undercuts the reveal.
    // Let the same contour carry the scattered gravel around the turn.
    let inlet=1.76*exp(-1.36*(z+5.14)*(z+5.14));
    return 1.319+scour+.223*(z+2.)+.186*max(0.,z+3.11)*(z+3.11)
        +.136*head*head+.114*cos(z*2.73+.41)+.047*cos(6.61*z+2.32)
        +bend().x*(inlet+.19*exp(-1.18*(z+3.14)*(z+3.14)));
}
fn valley_floor(xz:vec2f)->f32 {
    let x=xz.x;
    let z=xz.y;
    let river=x-.04-.862*cos(.46*z);
    let pool=exp(-.278*river*river);
    let deep=-.312-1.164*pool-.32*exp(-.67*dot(xz-vec2f(-.9,-10.4),xz-vec2f(-.9,-10.4)));
    let dx=x-bar_line(z)+.054*cos(8.72*x+1.49*z);
    let steep=smoothstep(-4.56,-2.737,z);
    // Saturated sand rolls over into the pool at a steeper angle.
    // Keep the exposed slope and its surveyed waterline unchanged.
    let bank=.108*dx+(.445+.264*steep)*min(0.,dx)+.279*max(0.,dx-1.58)
        -.214*smoothstep(.067,.926,-dx);
    let terrace=1.-smoothstep(.51,1.94,length((xz-vec2f(2.57,-6.03))*vec2f(.728,.82)));
    // The far shoal tapers obliquely into the water, leaving the rock
    // surrounded by a continuous shallow channel at ordinary water level.
    let wet_terrace=terrace*(1.-bend().x*smoothstep(-6.38,-5.51,z-.38*(x-2.)));
    let high=.41*max(0.,-x-1.46);
    // A crescent of sand banks against the upstream cliff. Lift the
    // back of the shoal into the light, sloping down to the bypass.
    let shoreward=smoothstep(1.24,2.53,x+.147*(z+7.));
    let rise=.41*smoothstep(6.05,8.42,-z);
    let berm=bend().x*shoreward*smoothstep(-9.31,-8.31,z)*rise;
    let bed=max(deep+high,mix(bank,.116+.071*(x-2.21),wet_terrace)+berm);
    // Leave a submerged plinth beneath the outer foot and its apron.
    // A continuous trench through the rock would strand it in midwater.
    let apron=(xz-vec2f(.787,-5.124))*vec2f(1.067,.764);
    let h=bed+bend().x*max(0.,-.209-.583*max(0.,dot(apron,apron)-.62)-bed);
    return h+.028*sin(5.13*x+3.28*z)*sin(4.91*z-1.93*x)
        +.013*cos(12.*x+18.1*z+.76*sin(13.*x))+.045*cos(.72*x+2.31*z);
}
// Concentrate the existing grid in the band with the steepest sediment
// gradients. Both directions are linear on each of the three intervals.
const TOE=vec2f(-.46,-6.21);
const END_BAR=vec2f(4.24,.92);
fn floor_node(grid:vec2f)->vec2f {
    let width=vec2f(64.,88.);
    let v=grid-48.;
    return TOE+min(v,vec2f(0.))*(TOE+vec2f(7.,15.))/48.
        +clamp(v,vec2f(0.),width)*(END_BAR-TOE)/width
        +max(v-width,vec2f(0.))*(vec2f(7.,6.)-END_BAR)/vec2f(16.,24.);
}
fn floor_grid(xz:vec2f)->vec2f {
    return 48.+min(xz-TOE,vec2f(0.))*48./(TOE+vec2f(7.,15.))
        +saturate((xz-TOE)/(END_BAR-TOE))*vec2f(64.,88.)
        +max(xz-END_BAR,vec2f(0.))*vec2f(16.,24.)/(vec2f(7.,6.)-END_BAR);
}
fn on_bar(xz:vec2f)->f32 {
    // A stone sits on the piecewise-linear surface that is actually
    // submitted. The continuous height between samples can differ by
    // more than the entire radius of a grain.
    let grid=floor_grid(xz);
    let p=floor(grid);
    let v=grid-p;
    let middle=select(vec2f(1,0),vec2f(0,1),v.y>v.x);
    let weights=vec3f(1.-max(v.x,v.y),abs(v.x-v.y),min(v.x,v.y));
    let h=vec3f(valley_floor(floor_node(p)),valley_floor(floor_node(p+middle)),valley_floor(floor_node(p+1.)));
    return dot(h,weights);
}
fn valley_stone(id:u32)->Stone {
    let seed=seed_of_bank();
    let k=seed+id*641u;
    if id==1u {return Stone(vec3f(-.787,-.146,1.747),vec3f(1.239,.768,.924),-.379,seed);}
    if id==BRIDGE {
        let t=bend().x;
        // Translating the breach preserves the bedding angle and keeps
        // the original yaw constant for shader trigonometry.
        let home=Stone(vec3f(2.013,.237,-4.849),vec3f(1.56,1.34,.72),-.283,k);
        if t==0. {return home;}
        return Stone(home.centre+t*vec3f(.187,0.,-.551),home.size,home.yaw,k);
    }
    if id>=GRAVEL {
        // Sorted into bars parallel to the submerged toe. Boulders
        // catch the coarser grains where the bed flattens.
        let j=id-GRAVEL;
        let lanes=array<vec2f,4>(vec2f(1.462,-.479),vec2f(.902,-1.92),
            vec2f(.139,-2.462),vec2f(1.252,1.13));
        let offset=polar(2.39996323*f32(j)+.416*rand(k+3u));
        let c=lanes[j/8u]+offset*vec2f(.434,.716)*sqrt(.063+.91*rand(k+31u));
        let r=.058+.201*pow(rand(k+1u),2.31);
        let size=r*vec3f(1.,.379+.43*rand(k+47u),.66+.41*rand(k+11u));
        let y=on_bar(c)+.153*size.y;
        return Stone(horizontal(c,y),size,3.1*rand(k),k);
    }
    if id>=181u {return Stone(vec3f(0),vec3f(2.36,1.82,3.86),0.,k);}
    if id<10u {
        let centres=array<vec3f,8>(
            vec3f(-2.121,.29,.193),vec3f(-1.586,.088,-.512),
            vec3f(-2.012,.613,-2.811),vec3f(3.257,.263,-2.236),
            vec3f(.894,.121,-4.407),vec3f(3.21,.448,-4.465),
            vec3f(-2.191,1.54,-1.173),vec3f(-1.023,.294,2.431));
        let sizes=array<vec3f,8>(
            vec3f(.717,.812,.873),vec3f(.46,.421,.689),
            vec3f(.649,1.166,1.212),vec3f(.451,.322,.696),
            vec3f(.573,.429,.61),vec3f(.623,.807,.779),
            vec3f(.681,.504,.974),vec3f(.897,.523,.91));
        var centre=centres[id-2u];
        var size=sizes[id-2u];
        if id==6u {
            centre+=bend().x*vec3f(.016,-.041,-.452);
            size+=bend().x*vec3f(.036,.013,.087);
        }
        if id==7u {
            // Broken footfall laps over the upstream joint.
            centre+=bend().x*vec3f(.036,-.084,-.178);
            size+=bend().x*vec3f(.079,-.122,.065);
        }
        return Stone(centre,size,(rand(k+318u)-.5)*1.41,k);
    }
    if id>=173u {
        // Secondary shoulders break the high skyline and occlude the ends
        // of the cross-channel sill. Leave air behind the bridge's opening.
        let centres=array<vec3f,8>(
            vec3f(-2.48,2.69,-3.87),vec3f(-3.026,2.89,-.295),
            vec3f(-2.842,1.55,-7.05),vec3f(-3.291,4.53,-10.58),
            vec3f(1.092,1.694,-8.916),vec3f(3.129,3.879,-5.564),
            vec3f(4.439,2.871,-2.84),vec3f(2.39,6.3,-8.9));
        let sizes=array<vec3f,8>(
            vec3f(.892,1.273,1.436),vec3f(1.162,1.565,1.348),
            vec3f(.867,1.864,1.592),vec3f(1.164,2.576,1.59),
            vec3f(.612,1.91,1.283),vec3f(1.259,1.629,1.472),
            vec3f(1.521,1.901,1.236),vec3f(1.886,2.687,2.184));
        var centre=centres[id-173u];
        // A notch right through the high strata admits light above
        // the shoal, even at the back edge of the low arch.
        if id==178u {centre+=bend().x*vec3f(.717,.153,.428);}
        if id==180u {centre+=bend().x*vec3f(1.048,.0,-.958);}
        return Stone(centre,sizes[id-173u],.91*(rand(k)-.6),k);
    }
    let small=id>=42u;
    if id<15u {
        let row=id-10u;
        let toe=array<vec2f,5>(vec2f(2.714,-2.384),vec2f(2.711,-2.011),vec2f(2.854,-1.874),
            vec2f(3.078,-1.642),vec2f(2.84,-1.411));
        let xz=toe[row];
        let axes=vec3f(1.,.391+.47*rand(k+1u),.79+.33*rand(k+2u))*
            array<f32,5>(.119,.179,.084,.146,.137)[row];
        return Stone(horizontal(xz,on_bar(xz)+.165*axes.y),axes,2.3*rand(k),k);
    }
    if id<24u {
        // A fresh tongue of pale clasts descends to the water.
        let z=-1.197+.142*(f32(id-15u)+.612*rand(k));
        let xz=vec2f(bar_line(z)+.187+.438*rand(k+248u),z);
        let axes=(.064+.119*rand(k+3u))*vec3f(1.,.26+.264*rand(k+1u),.61+.291*rand(k+2u));
        return Stone(horizontal(xz,on_bar(xz)+.327*axes.y),axes,2.4*rand(k),k);
    }
    let z=mix(-4.395,.141,rand(k+52u));
    let line=bar_line(z);
    let drift=.31*cos(4.75*z+1.4)+.26*rand(k+159u)-.046;
    let gravel_bar=select(.0,.51+.592*rand(k+62u),small && id%3u==0u);
    var xz=vec2f(line+drift+gravel_bar,z);
    if id%5u==3u {xz=vec2f(-1.12-.26*rand(k),2.38-4.91*rand(k+127u));}
    if small && id%11u==3u {
        let shoal=vec2f(1.968+.631*rand(k+17u),-6.15-.58*rand(k+27u));
        xz+=bend().x*(shoal-xz);
    }
    let r=select(.053+.109*pow(rand(k+1u),2.),.016+.054*pow(rand(k+1u),2.),small);
    let axes=r*vec3f(1.,.283+.491*rand(k+3u),.47+.63*rand(k+4u));
    return Stone(horizontal(xz,on_bar(xz)+axes.y*(.063+.194*rand(k+5u))),axes,
        2.91*rand(k+6u),k);
}
