// Flight effects from preview.js. Work in the original 520-line gate with
// (+x right, +y down) film coordinates measured from the center of the lens.
fn jumpProject(z:f32, focal:f32) -> vec3f {
    let p = vec3f(0.,0.,z)-eye;
    let depth = dot(p,forwardAxis);
    let film = vec2f(dot(p,rightAxis),-dot(p,upAxis));
    return vec3f(film*(focal/max(.001,depth)),depth);
}

fn jumpSq(x:f32) -> f32 { return x*x; }

// Evaluate four entries in the exact 256² seeded preview lattice without
// a new table binding. Each squaring doubles the stride of the affine LCG.
fn jumpNoise(q:vec2f) -> f32 {
    let ij = vec2u(vec2i(floor(q)));
    let x = (ij.x+vec4u(0,1,0,1)) & vec4u(255);
    let y = (ij.y+vec4u(0,0,1,1)) & vec4u(255);
    var address = x+256u*y;
    var m = 1664525u;
    var b = 1013904223u;
    var s = vec4u(3192646926u); // First step from seed 19371.
    for(var k=0; k<16; k++){
        s = select(s,s*m+b,(address & vec4u(1))!=vec4u(0));
        address = address >> vec4u(1);
        b = b*(m+1u);
        m = m*m;
    }
    let h = vec4f(s)*(1./2147483648.)-1.;
    let f = fract(q);
    let w = f*f*(3.-2.*f);
    return mix(mix(h.x,h.y,w.x),mix(h.z,h.w,w.x),w.y);
}

// The gas is left behind in the ignition plane. A unit direction avoids
// a longitude seam as the pressure front sweeps past the camera.
fn jumpWave(ray:vec3f,age:f32,focal:f32,gate:f32) -> vec4f {
    if(age<=0. || age>=1.24 || ray.z<=.00001) { return vec4f(0.); }
    let dist = (-2.252-travel-eye.z)/ray.z;
    if(dist<=0.) { return vec4f(0.); }
    let p = eye.xy+dist*ray.xy;
    let r = length(p);
    let expansion = age*(9.4+2.14*age);
    let thick = .023+.104*age;
    if(r<=expansion*.61-9.*thick || r>=expansion*1.07+8.*thick) { return vec4f(0.); }
    let shock = smoothstep(0.,.064,age)*(1.-smoothstep(.68,1.24,age))*exp(-1.89*age);
    if(shock<=.001) { return vec4f(0.); }
    let n = p/max(.001,r);
    let cloud = jumpNoise(4.*n+vec2f(age,-2.*age));
    let fold = jumpNoise(12.*n+vec2f(cloud+age*3.,age));
    let grit = jumpNoise(49.*n+vec2f(fold,-4.*age));
    let d = (r-expansion*(1.+.027*cloud+.011*fold+.003*grit))/thick;
    let arc = .68+.29*n.y+.28*cloud+.24*fold+.11*grit;
    let density = shock*max(.08,arc);
    let edge = exp(-1.62*d*d);
    let haze = exp(-.041*jumpSq(d+1.4));
    let slip = jumpNoise(22.*n+vec2f(.74*d+fold,-.27*d-8.*age));
    let eddy = exp(-.032*jumpSq(d+5.+3.*fold))*(.55+.45*slip);
    let plasma = density*(.84*edge+.32*haze+.57*eddy);
    let veil = density*(.87*exp(-.31*jumpSq(d-.93))+.29*haze+.15*eddy);
    let shift = 6.4*shock*d*exp(-.32*d*d)/max(1.,r*focal*gate/dist);
    return vec4f(vec3f(1.23,.62,.16)*plasma+vec3f(.29,.44,1.06)*veil,shift);
}

// Film-space beam with perspective-correct axial distance. Carry eddies
// in the coasting frame so they don't stretch with the advancing nozzle.
fn jumpGas(p:vec2f,nozzle:vec3f,age:f32,focal:f32,gate:f32,intensity:f32) -> vec3f {
    if(intensity<=.001) { return vec3f(0.); }
    let fire = smoothstep(.14,1.,thrust);
    let pilot = min(1.,thrust/.14);
    let reach = .025+.142*heat+1.38*pilot*pilot*(1.-fire)+4.08*fire+travel;
    let end = jumpProject(-2.252-reach,focal);
    let axis = end.xy-nozzle.xy;
    let span = max(.00001,length(axis));
    let delta = p-nozzle.xy;
    let along = dot(delta,axis)/span;
    let across = dot(delta,vec2f(axis.y,-axis.x))/span;
    let fraction = max(0.,along/span);
    if(fraction>=1. || end.z<=0. || nozzle.z<=0.) { return vec3f(0.); }
    let z = 1./mix(1./nozzle.z,1./end.z,fraction);
    let d = reach*fraction*z/end.z;
    let spread = 1.-exp(-d*2.35);
    let radius = max(.86/gate,focal*(.049+.048*heat+spread*(.046+.302*fire)+min(.158,.021*d))/z);
    let lateral = across/radius;
    let cap = min(0.,along)/radius;
    let rr = lateral*lateral+cap*cap;
    if(rr>=9.) { return vec3f(0.); }
    let stream = d-travel-3.45*age;
    let fine = min(1.,radius*gate*.102);
    let swirl = jumpNoise(vec2f(2.6*stream,3.4*lateral+.6*age));
    let roll = jumpNoise(vec2f(5.2*stream+swirl,8.*lateral+1.3*swirl));
    let grain = jumpNoise(vec2f(13.*stream+roll,20.*lateral+1.5*roll))*fine;
    let billow = .61*swirl+.32*roll+.19*grain;
    let phase = 16.2*log(1.+1.73*d)-5.3*age;
    let cell = cos(phase)*exp(-.35*d);
    let q = lateral+spread*(.152*billow+.045*sin(2.*stream+3.*age));
    let radial = length(vec2f(q,cap))/(.89+.12*cell+.19*spread*billow);
    let cells = jumpSq(jumpSq(.5-.5*cell));
    let life = intensity*(1.-smoothstep(.13,1.,fraction))*(1.-smoothstep(5.8,9.,rr));
    let knot = exp(-radial*radial*(9.8-4.6*cells))*(1.+.81*cells);
    let edge = exp(-38.*jumpSq(radial-.71-.098*roll));
    let body = exp(-2.31*radial*radial);
    let strand = jumpNoise(vec2f(3.3*stream,24.*q+2.4*swirl+roll))*fine;
    let hot = life*knot*(.86+.39*billow+.21*strand)*(.86+1.34*fire);
    let flame = life*(body*(1.2+.74*billow+.39*strand)+edge*(.42+.31*roll+.12*grain));
    let halo = life*exp(-.63*rr);
    let ion = fire*life*exp(-19.*jumpSq(radial-.94))*(.19+.16*swirl+.11*strand);
    return vec3f(3.5,1.05+.79*fire,.18+.81*fire)*hot+vec3f(1.85,.38,.042)*flame
        +vec3f(.36,.086,.015)*halo+vec3f(.24*ion,.36*ion,max(0.,ion));
}

// Reduce i*34.453 in integer turns before the sine. Direct f32 evaluation
// at large angles changes which streaks get the bright tips.
fn jumpSeed(i:u32) -> f32 {
    // One step is 2076037959 + 28495/65536 units of a 32-bit turn.
    // Reflect the far half so the floating angle stays within ±π/2.
    let turns = i*2076037959u+((i*28495u+32768u)>>16u);
    let folded = select(turns,0x80000000u-turns,turns>0x40000000u && turns<0xc0000000u);
    let angle = f32(bitcast<i32>(folded))*1.4629180792671596e-9;
    return fract(sin(angle)*3298.477);
}

// 2.39996 radians is 144/377 turns to within 0.307 bins over all 310
// streaks. 144 is its own inverse modulo 377. Visit just the angular
// bins touching this pixel, then evaluate the actual projected segment.
fn jumpStreaks(p:vec2f,age:f32,gate:f32) -> vec3f {
    let r = length(p);
    let speed = smoothstep(.12,.47,age)*(1.-smoothstep(.66,1.31,age));
    if(speed<=0. || r<40.-1./gate) { return vec3f(1.); }
    let nearest = i32(round(atan2(p.y,p.x)*(377./6.283185307)));
    let reach = i32(ceil(.81+60.01*(.58+.5/gate)/max(1.,r)));
    var trans = vec3f(1.);
    for(var k = -reach; k<=reach; k++){
        let id = (u32(nearest+k+377)*144u)%377u;
        if(id>=310u) { continue; }
        let a = f32(id)*2.39996;
        let dir = vec2f(cos(a),sin(a));
        let across = abs(dot(p,vec2f(dir.y,-dir.x)));
        if(across>.58+.5/gate) { continue; }
        let d = jumpSeed(id)*510.+(age-.65)*(270.+jumpSeed(id+1u)*520.);
        if(d<40.) { continue; }
        let span = jumpSeed(id+4u)*.21*d;
        let along = dot(p,dir)-d;
        if(along<0. || along>span || span<=0.) { continue; }
        let width = .34+.82*jumpSeed(id+3u);
        let coverage = clamp(.5+gate*(.5*width-across),0.,min(1.,gate*width));
        let u = along/span;
        let ramp = min(u/.83,(1.-u)/.17);
        let tint = mix(mix(vec3f(112,132,255),vec3f(181,199,255),min(1.,u/.83)),
                       vec3f(222,233,255),max(0.,(u-.83)/.17));
        let alpha = .69*speed*jumpSq(jumpSq(jumpSeed(id+8u)))*coverage*ramp;
        trans *= 1.-tint*(alpha/255.);
    }
    return trans;
}

// Match the three radial gradient intervals, including stop alpha
// saturation before interpolation at the ignition flash and final wink.
fn jumpGlow(offset:vec2f,radii:vec2f,alpha:f32,tint:vec3f) -> vec3f {
    let r = length(offset/radii);
    if(r>=1. || alpha<.002) { return vec3f(0.); }
    let a = min(vec3f(1.),alpha*vec3f(1.,.58,.21));
    if(r<.12) { return tint*(mix(a.x,a.y,r/.12)/255.); }
    if(r<.38) { return tint*(mix(a.y,a.z,(r-.12)/.26)/255.); }
    return tint*(a.z*(1.-r)/(.62*255.));
}

fn jumpForward(color:vec3f,p:vec2f,nozzle:vec3f,focal:f32,gate:f32) -> vec3f {
    // The camera and optical effects share the rolled view axes. The
    // original canvas added the forward glow before screening the wake.
    var plate = color;
    let tip = p-nozzle.xy;
    if(instant<13.15){
        let center = jumpProject(-1.741,focal);
        let radius = focal/max(.001,center.z);
        let a = smoothstep(5.55,7.4,instant)*min(1.,2.86*heat*heat);
        let cold = saturate((heat-.44)*2.)*(1.-smoothstep(12.57,12.96,instant));
        let hue = round(mix(vec3f(255,117,23),vec3f(96,215,255),cold));
        plate += jumpGlow(p-center.xy,radius*vec2f(1.,.89),a*.43,hue);
        plate += jumpGlow(tip,vec2f(.46*radius),a*.78,hue);
        plate += jumpGlow(tip,vec2f(1.35*radius,1.5/gate+.006*radius),a*.41,hue);
        plate = saturate(plate);
    }
    return plate;
}

// Apply to display RGB after the lens and film curve, like the canvas.
fn jump(uv:vec2f,color:vec3f) -> vec3f {
    if(instant<=5.55 || instant>=14.81) { return color; }
    let dims = vec2f(textureDimensions(SceneDepth));
    let gate = dims.y/520.;
    let focal = 260./extent.y;
    let p = (uv-.5)*dims/gate;
    let nozzle = jumpProject(-2.252,focal);
    let tip = p-nozzle.xy;
    var plate = jumpForward(color,p,nozzle,focal,gate);
    if(instant<=8.93) { return plate; }
    let age = instant-13.;
    let origin = jumpProject(-2.252-travel,focal).xy;
    let intensity = sqrt(max(0.,thrust))*(1.-smoothstep(.72,1.57,age));
    let ray = forwardAxis+(p.x*rightAxis-p.y*upAxis)/focal;
    let wave = jumpWave(ray,age,focal,gate);
    if(abs(wave.w)*dims.x>.03){
        // Read the undisturbed plate. Never feed the pressure front back
        // into itself or sample a neighbour being written by this pass.
        let source = uv+((p-origin)*gate-.5)*wave.w/dims;
        let halfTexel = .5/dims;
        let shifted = clamp(source,halfTexel,1.-halfTexel);
        plate = jumpForward(jumpPlate(shifted),(shifted-.5)*dims/gate,nozzle,focal,gate);
    }
    let gas = wave.rgb+jumpGas(p,nozzle,age,focal,gate,intensity);
    var trans = 1.-plate;
    if(gas.x+gas.z>.0004) { trans *= exp(-gas); }
    let limit = jumpProject(10000.,focal).xy;
    trans *= jumpStreaks(p-limit,age,gate);
    let size = min(1.,7.5/max(.001,nozzle.z));
    trans *= 1.-jumpGlow(tip,vec2f(148,136)*size,.65*intensity,vec3f(255,128,33));
    trans *= 1.-jumpGlow(tip,vec2f(49,43)*size,.87*intensity,vec3f(255,206,116));
    let flash = smoothstep(-.028,.013,age)*exp(-jumpSq((age-.047)/.069));
    trans *= 1.-jumpGlow(p-origin,vec2f(693,427),.61*flash,vec3f(255,147,62));
    trans *= 1.-jumpGlow(p-origin,vec2f(168,145),1.37*flash,vec3f(255,232,173));
    trans *= 1.-jumpGlow(p-origin,vec2f(491,12),.69*flash,vec3f(255,207,149));
    let wink = exp(-jumpSq((age-1.331)/.163));
    let glint = p-mix(nozzle.xy,limit,smoothstep(1.3,1.59,age));
    trans *= 1.-jumpGlow(glint,vec2f(22,22),1.6*wink,vec3f(255,235,194));
    trans *= 1.-jumpGlow(glint,vec2f(118,3),1.02*wink,vec3f(255,190,119));
    return saturate(1.-trans);
}
