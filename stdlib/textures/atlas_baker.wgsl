{{GABOR}}
{{HISTOGRAM}}
{{FLAKES}}

@group(1) @binding(0) var<storage, read_write> AtlasReady: array<u32>;
@group(1) @binding(1) var AtlasSubstrate: texture_2d<f32>;
@group(1) @binding(2) var<storage, read> AtlasGrowth: array<vec4f>;
@group(1) @binding(3) var AtlasAlbedoAO: texture_storage_2d<rgba16float,write>;
@group(1) @binding(4) var {{RELIEF_OUT}}: texture_storage_2d<rgba32float,write>;
@group(1) @binding(5) var {{RELIEF_IN}}: texture_2d<f32>;
@group(1) @binding(6) var AtlasNormalRT: texture_storage_2d<rgba16float,write>;
@group(1) @binding(7) var MineralGrade: texture_2d<f32>;
const RECIPE: u32 = {{RECIPE}}u;
const_assert RECIPE <= 4u;

struct Surface {
    pigment: vec3f, ao: f32, height: f32, rough: f32, thickness: f32
}
struct Habitat { geo: vec4f, growth: vec4f }
fn habitat(uv: vec2f) -> Habitat {
    let p = fract(uv)*128.-.5;
    let base = vec2i(floor(p));
    let w = fract(p);
    var h = Habitat(vec4f(0),vec4f(0));
    for (var j=0; j<2; j++) { for (var i=0; i<2; i++) {
        let q = (base+vec2i(i,j))&vec2i(127);
        let k = select(1.-w.x,w.x,i==1)*select(1.-w.y,w.y,j==1);
        h.geo += k*textureLoad(AtlasSubstrate,q,0);
        h.growth += k*AtlasGrowth[q.y*128+q.x];
    }}
    return h;
}
// A strip detaches on one side, exposes bast and thins into a free tip.
// Only the short lifted ends can cast a strong local cavity into a neighbour.
fn bark_splinters(p: vec2f) -> vec3f {
    let period = vec2i(39,8);
    let site = fract(p)*vec2f(period);
    let base = vec2i(floor(site));
    var result = vec3f(0);
    for (var j=-1;j<=1;j++) { for (var i=-1;i<=1;i++) {
        let step = vec2i(i,j);
        let k = tb_cell(base+step,period,1207u);
        let d = fract(site)-vec2f(step)-vec2f(tb_uniform(k),tb_uniform(k+1u));
        let len = .16+.69*tb_uniform(k+2u);
        let t = d.y/len+.5;
        if t<=0. || t>=1. {continue;}
        let center = (.66*tb_uniform(k+3u)-.33)*t + (.53*tb_uniform(k+5u)-.265)*t*t;
        let width = (.043+.18*tb_uniform(k+6u))*pow(max(0.,sin(3.14159*t)),.66)*(1.-.78*t);
        let offset = d.x-center;
        let cover = 1.-smoothstep(width*.68,width+.028,abs(offset));
        let lip = cover*t*t;
        let ridges = .5+.5*cos(52.*offset+5.*t);
        if cover>result.x {result=vec3f(cover,lip,cover*(.36+.64*ridges)*(.35+.65*tb_uniform(k+7u)));}
    }}
    return result;
}
// Interleaved ribbons of outer bark. Each has its own slant, sun-bleached
// face, dark broken end and a split length that varies across its fibres.
fn peeling_bark(uv: vec2f, fibre: f32) -> vec4f {
    let period = vec2i(15,5);
    let p = fract(uv)*vec2f(period);
    let base = vec2i(floor(p));
    var top = vec4f(0);
    var order = -1.;
    for (var j=-1;j<=1;j++) { for (var i=-1;i<=1;i++) {
        let shift = vec2i(i,j);
        let k = tb_cell(base+shift,period,153u);
        let d = fract(p)-vec2f(shift)-vec2f(tb_uniform(k),tb_uniform(k+1u));
        let depth = tb_uniform(k+2u);
        let len = .54+1.27*tb_uniform(k+3u);
        let half_width = .17+.32*tb_uniform(k+4u);
        let v = .5+d.y/len;
        if v < -.18 || v>1.18 || depth<order {continue;}
        let bow = (.46*tb_uniform(k+5u)-.23)*d.y + .14*sin(4.*v+tb_uniform(k+6u)*6.);
        let u = (d.x-bow)/half_width;
        let taper = .78+.22*sin(v*3.14159)-.22*max(0.,v);
        if abs(u)>taper+.14 {continue;}
        let rip = .10*sin(5.*u+depth*19.)+.067*sin(17.*u-3.*depth)+.047*fibre;
        let end = min(v+.55*rip,1.-v+rip);
        let edge = min((taper-abs(u))*.5,end);
        let cover = smoothstep(-.025,.018,edge);
        if cover<.01 {continue;}
        order = depth;
        let face = .4+.6*tb_uniform(k+7u);
        let lift = clamp((.35+.65*v)*(.58+.42*u),0.,1.);
        let lip = .75*smoothstep(.0,.059,edge)+.25*lift;
        top=vec4f(cover,face,lift,lip);
    }}
    return top;
}
fn cedar(uv: vec2f, h: Habitat) -> Surface {
    let bend = .11*(tb_noise(uv,vec2i(4,3),33u)-.5)
             + .025*(tb_noise(uv,vec2i(8,6),31u)-.5);
    let snags = .021*(tb_noise(uv,vec2i(18,13),608u)-.5)+.007*(tb_noise(uv,vec2i(42,30),73u)-.5);
    let p = uv + vec2f(bend+snags,0.);
    let split = periodic_gabor(p,vec2i(9,3),.035,1.42,1.32,163u);
    let strap = smoothstep(-1.25,.95,split);
    let torn = tb_noise(p,vec2i(20,6),110u);
    let damage = h.growth.w*smoothstep(.32,.82,h.geo.w);
    let cleft = max(smoothstep(.35,1.65,-split),damage*.90);
    let fibrils = periodic_gabor(p+.014*vec2f(torn,0),vec2i(31,5),-.11,1.48,2.12,83u);
    let tow = smoothstep(-.15,1.4,fibrils);
    let curl = strap*smoothstep(.29,.81,torn)*(1.-cleft);
    let weather = smoothstep(.43,.84,tb_noise(p,vec2i(12,3),89u))*(1.-cleft);
    let bast = mix(vec3f(.073,.026,.013),vec3f(.34,.126,.053),.25+.75*strap);
    var color = mix(bast,vec3f(.26,.215,.159),weather*.79);
    color *= (.67+.40*tow+.18*curl)*(1.-.69*cleft);
    let strip = bark_splinters(p);
    let tow_grain = periodic_gabor(p,vec2i(98,23),.18,1.45,1.12,192u);
    let pores = tb_noise(p,vec2i(187,76),42u);
    let scuff = smoothstep(-.55,1.1,tow_grain)*(.5+.5*pores);
    color *= .66+.52*scuff+.17*pores;
    color = mix(color,vec3f(.40,.238,.135)*(.58+.50*pores),strip.x*(.34+.50*strip.z));
    let plate = peeling_bark(p,tow_grain);
    let bark_face = mix(vec3f(.12,.049,.027),vec3f(.37,.266,.182),plate.y*plate.y);
    let grain = .57+.40*scuff+.30*pores+.17*tow;
    color = mix(color,bark_face*grain*(.40+.60*plate.w),.88*plate.x);
    let hair = .00071*tow_grain + .00083*clamp(fibrils,-2.,2.)*(.4+.6*strap);
    let base_height = .006*strap+.004*curl-.008*cleft;
    let z = base_height*(1.-.58*plate.x)+plate.x*(.003+.009*plate.z)*plate.w
            +hair+.0036*strip.y+.0006*strip.z;
    return Surface(color,.96-.61*cleft,z,.68+.24*cleft-.16*curl,.31+.43*strap-.24*curl-.11*strip.y);
}
fn granite(uv: vec2f,h: Habitat,texel: f32) -> Surface {
    let stone = h.geo.x;
    let fine = tb_noise(uv,vec2i(96,91),11u);
    let grit = microflakes(uv,68,1801u,texel,MineralGrade);
    let slabs = microflakes(uv,24,515u,texel,MineralGrade);
    let fold = vec2f(uv.x+uv.y,uv.y)+vec2f(.18,.14)*(stone-.5);
    let vein_field = .58*tb_noise(fold,vec2i(4,8),75u)+.27*tb_noise(fold,vec2i(11,13),45u)+.15*fine;
    let quartz = 1.-smoothstep(.014,.085,abs(vein_field-.52));
    let grain_uv = vec2f(uv.x+uv.y,uv.y-uv.x) + .018*vec2f(fine,stone);
    let chip = .58*tb_noise(grain_uv,vec2i(68,89),493u)+.42*tb_noise(uv,vec2i(157,149),181u);
    let inclusion = smoothstep(.23,.62,chip);
    let host = mix(vec3f(.016,.022,.023),vec3f(.23,.237,.230),inclusion*(.59+.41*stone))
               +vec3f(.089,.083,.077)*quartz;
    let grains = mix(vec3f(.011,.014,.014),vec3f(.43,.42,.39),smoothstep(.102,.593,grit.grade));
    var pigment = mix(host*(.66+.59*fine),grains,grit.cover*.82);
    let feldspar = (.69+.28*inclusion+.18*slabs.facet)*mix(vec3f(.036,.044,.041),vec3f(.47,.384,.315),smoothstep(.09,.436,slabs.grade));
    pigment = mix(pigment,feldspar,slabs.cover*.63);
    let film = smoothstep(.24,1.32,h.growth.z);
    let moss = smoothstep(.50,.68,h.geo.z+.14*film+.11*(fine-.5))*smoothstep(.26,.57,h.growth.y);
    pigment = mix(pigment*(1.-.51*film),vec3f(.063,.101,.033)*(.66+.66*fine),moss*.77);
    let crystal = max(grit.cover,slabs.cover);
    let z = .031*(stone-.5) + .0013*quartz+.0012*(chip-.5) - .006*film + .002*moss + .0011*(fine-.5)
            + mix(grit.plane*grit.cover,slabs.plane,slabs.cover);
    return Surface(pigment,.72+.22*stone-.08*film,z,
        mix(mix(.48,.20,crystal)-.105*film,.73,moss),.79+.16*stone-.40*grit.cover*sqrt(grit.grade));
}
// Stochastic shoots, each with a spiral of lanceolate phyllids. Two jitters
// per occupied site allow neighbouring crowns to overlap and disappear.
fn moss_sprays(uv: vec2f, texel: f32) -> vec3f {
    let period = vec2i(52,47);
    let p = fract(uv)*vec2f(period);
    let cell = vec2i(floor(p));
    let aa = max(.027,texel*48.*.49);
    var best = vec3f(0);
    for (var j=-1;j<=1;j++) { for (var i=-1;i<=1;i++) {
        let step = vec2i(i,j);
        let seed = tb_cell(cell+step,period,3881u);
        for (var shoot=0u;shoot<2u;shoot++) {
            let k = seed+shoot*31u;
            if tb_uniform(k+9u)>.74 {continue;}
            let d = fract(p)-vec2f(step)-vec2f(tb_uniform(k+1u),tb_uniform(k+2u));
            if dot(d,d)>.55 {continue;}
            let count = 5.+floor(3.*tb_uniform(k+3u));
            let spiral = 6.2831853*tb_uniform(k+4u);
            let angle = atan2(d.y,d.x)-spiral;
            let leaf = round(angle*count/6.2831853);
            let theta = spiral+6.2831853*leaf/count;
            let axis = vec2f(cos(theta),sin(theta));
            // atan2 cuts through one crown. Both sides must select the same leaf.
            let leaf_id = (i32(leaf)%i32(count)+i32(count))%i32(count);
            let len = .22+.45*tb_uniform(k+u32(leaf_id)*7u);
            let t = dot(d,axis)/len;
            if t<=0. || t>=1. {continue;}
            let ac = abs(dot(d,vec2f(-axis.y,axis.x))-.073*t*t);
            let width = (.044+.046*tb_uniform(k+5u))*sin(3.14159*pow(t,.74));
            let cover = 1.-smoothstep(width*.55,width+aa,ac);
            let shoot_tip = cover*(.24+.76*t);
            if shoot_tip>best.x {best=vec3f(shoot_tip,cover*(1.-t)*sin(3.14159*t),tb_uniform(k+6u));}
        }
    }}
    return best;
}
fn moss_cushion(uv: vec2f,h: Habitat,texel: f32) -> Surface {
    let ag = h.growth.y;
    let w = vec2f(tb_noise(uv,vec2i(7,8),444u),tb_noise(uv,vec2i(9,7),713u))-.5;
    let p = uv + .038*w;
    let bed = .53*h.geo.z + .27*tb_noise(p,vec2i(13,11),270u) + .20*tb_noise(p,vec2i(31,27),64u);
    let living = smoothstep(.19,.60,bed+.13*(ag-.30));
    let nap = periodic_gabor(p,vec2i(45,46),2.3+5.*w.x,1.50,1.48,35u);
    let spray = moss_sprays(p,texel);
    let shoots = .31*smoothstep(.12,1.92,nap)+.69*spray.x;
    let pad = living*(.58+.42*smoothstep(.10,.47,ag));
    let detritus = tb_noise(p,vec2i(138,117),138u);
    let peat = mix(vec3f(.025,.017,.010),vec3f(.096,.055,.027),detritus)
               *(.72+.48*tb_noise(p,vec2i(64,49),131u));
    let emerald = mix(vec3f(.024,.063,.025),vec3f(.132,.205,.037),pad);
    let tips = vec3f(.32,.365,.080)*(.84+.20*w.y);
    let nap_shadow = .69+.31*tb_noise(p,vec2i(95,91),124u);
    let green = mix(emerald*nap_shadow,tips,shoots*(.48+.52*pad)*(.81+.32*spray.z));
    let z = .025*pad+.013*(bed-.45)+.0011*(1.-living)*detritus+living*(.00047*clamp(nap,-1.,2.)+.0021*spray.x+.0006*spray.y);
    return Surface(mix(peat,green,living),.51+.45*pad,z,.83+.11*living-.12*shoots,.21+.61*pad-.13*shoots*living);
}

// A sword fern frond laid on a transmission plate. In the plane of a pinna,
// the basal auricle, upward sweep, saw teeth and forked lateral veins all
// share its attachment coordinate. Clear sheet has exactly zero thickness.
fn sword_fern(uv: vec2f, texel: f32) -> Surface {
    let root = vec2f(.092,.895);
    let axis = normalize(vec2f(.81,-.82));
    let side_axis = vec2f(-axis.y,axis.x);
    let d = fract(uv)-root;
    let t = dot(d,axis);
    let span = 1.105;
    let along = clamp(t/span,0.,1.);
    let curve = .075*sin(3.14159265*along)-.027*sin(6.2831853*along);
    let lateral = dot(d,side_axis)-curve;
    let rachis = (1.-smoothstep(.001,.001+texel*1.05,abs(lateral)-.0033*(1.-along)))
                  * smoothstep(-.004,0.,t)*(1.-smoothstep(span,span+.002,t));
    let flank = select(-1.,1.,lateral>0.);
    var coverage = 0.;
    var vein = 0.;
    var rib = 0.;
    var lamina = 0.;
    var patina = 0.;
    let count = 17;
    for (var k=0; k<count; k++) {
        let key = u32(k)*11u+select(100u,801u,flank>0.);
        let a = (f32(k)+.5)/f32(count);
        let base = .086+.943*a+flank*.006+(.009*tb_uniform(key));
        let length_pinna = (.201*pow(1.-a,.60)+.041*sin(3.14159*a))*(.86+.22*tb_uniform(key+1u));
        let s = abs(lateral)/length_pinna;
        if s>1.02 { continue; }
        let f = clamp(s,0.,1.);
        let sweep = (.039+.29*length_pinna)*f + .030*f*f;
        let center = base+sweep+.005*sin(6.*f+f32(k));
        let envelope = pow(max(.0,sin(3.14159*pow(f,.77))),.75);
        let half_width = (.027-.012*a)*(.15*(1.-f)+envelope);
        let saw = fract(11.*f+.5*flank+.4*f32(k));
        let tooth = .0037*(1.-a)*saw*envelope;
        let auricle = .016*max(0.,1.-abs(f-.15)/.11)*(1.-a);
        let offset = t-center;
        let edge = half_width+tooth+select(0.,auricle,offset>0.)-abs(offset);
        let mask = smoothstep(-.62*texel,.62*texel,edge)*(1.-smoothstep(.991,1.007,s));
        if mask <= coverage { continue; }
        coverage = mask;
        let across = offset/max(half_width,.0016);
        let phase = 10.3*f-1.28*abs(across)-.19*across*across;
        let fork = phase-.81*max(0.,abs(across)-.41);
        let secondary = min(abs(fract(phase+.5)-.5),abs(fract(fork+.5)-.5));
        vein = (1.-smoothstep(.025,.12+1.7*texel,secondary))*envelope;
        rib = 1.-smoothstep(.0006,.0023+texel*.35,abs(offset));
        lamina = (1.-.37*abs(clamp(across,-1.,1.)))*envelope;
        patina = .50+.20*flank*across+.20*tb_uniform(key+2u)+.10*f;
    }
    let mask = max(rachis,coverage);
    let green = mix(vec3f(.039,.114,.030),vec3f(.172,.248,.065),patina);
    let fiber = max(rachis,max(.70*rib,.30*vein)*coverage);
    let cuticle = tb_noise(uv,vec2i(104,96),911u);
    let color = mix(green*(.84+.25*cuticle),vec3f(.218,.250,.092),fiber*.82);
    let thick = coverage*(.19+.17*lamina+.16*vein+.27*rib);
    return Surface(color*mask,1.-.10*fiber,mask*(.001+.005*lamina+.0018*vein)+.003*rachis,
                    mix(.92,.41+.16*(1.-lamina),mask),max(thick,.88*rachis));
}
fn recipe_at(chart: u32,uv: vec2f,texel: f32) -> Surface {
    switch chart {
        case 0u: { return cedar(uv,habitat(uv)); }
        case 1u: { return granite(uv,habitat(uv),texel); }
        case 2u: { return moss_cushion(uv,habitat(uv),texel); }
        default: { return sword_fern(uv,texel); }
    }
}
fn tile_side(side: u32) -> u32 { return select(side,side/2u,RECIPE==4u); }
@compute @workgroup_size(8,8)
fn deposit(@builtin(global_invocation_id) gid: vec3u) {
    if AtlasReady[0]!=0u { return; }
    let side = textureDimensions(AtlasAlbedoAO).x;
    let n = tile_side(side);
    let dx = 1./f32(n);
    for (var y=gid.y; y<side; y+=128u) { for (var x=gid.x; x<side; x+=128u) {
        let p = vec2u(x,y);
        let chart = select(RECIPE,x/n+2u*(y/n),RECIPE==4u);
        let s = recipe_at(chart,(vec2f(p%vec2u(n))+.5)*dx,dx);
        textureStore(AtlasAlbedoAO,p,vec4f(s.pigment,s.ao));
        textureStore({{RELIEF_OUT}},p,vec4f(s.height,s.rough,s.thickness,0.));
    }}
}
var<workgroup> retained: u32;
@compute @workgroup_size(8,8)
fn pack_surface(@builtin(workgroup_id) group: vec3u,@builtin(global_invocation_id) gid: vec3u,
                @builtin(local_invocation_index) lane: u32) {
    let slot = group.x+16u*group.y;
    if lane==0u { retained=AtlasReady[slot]; }
    if workgroupUniformLoad(&retained)!=0u { return; }
    let side = textureDimensions({{RELIEF_IN}}).x;
    let n = tile_side(side);
    for (var y=gid.y; y<side; y+=128u) { for (var x=gid.x; x<side; x+=128u) {
        let p = vec2u(x,y);
        let local = p%vec2u(n);
        let origin = p-local;
        // Wrap inside this material even at the four-way atlas junction.
        let L = textureLoad({{RELIEF_IN}},origin+(local+vec2u(n-1u,0))%vec2u(n),0).x;
        let R = textureLoad({{RELIEF_IN}},origin+(local+vec2u(1,0))%vec2u(n),0).x;
        let U = textureLoad({{RELIEF_IN}},origin+(local+vec2u(0,n-1u))%vec2u(n),0).x;
        let D = textureLoad({{RELIEF_IN}},origin+(local+vec2u(0,1))%vec2u(n),0).x;
        let normal = normalize(vec3f((L-R)*.5*f32(n),(U-D)*.5*f32(n),1.));
        let surface = textureLoad({{RELIEF_IN}},p,0);
        textureStore(AtlasNormalRT,p,vec4f(.5+.5*normal.xy,surface.yz));
    }}
    // Each group owns one flag. All lanes have already observed its old value.
    // The next frame is ordered after completion of the entire dispatch.
    if lane==0u { AtlasReady[slot]=1u; }
}
