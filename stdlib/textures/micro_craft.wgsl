// Physical calculations below use millimetres to keep the coefficients legible.
struct CraftSurface {
    base_color: vec3f, emission: vec3f, normal: vec3f, height_m: f32,
    roughness: f32, wetness: f32, quartz: f32
}
alias loft_type_CraftSurface = CraftSurface;

fn mc_pitch(q: vec2f) -> f32 { return max(length(dpdx(q)),length(dpdy(q))); }
fn mc_noise(q: vec2f, scale: f32) -> f32 {
    return (2.*noised2(q).x-1.)*bandlimit_weight(1.,scale*mc_pitch(q));
}
fn mc_edge(x: f32, bevel: f32, scale: f32) -> f32 {
    let w = max(bevel,.5*scale*fwidth(x));
    return smoothstep(-w,w,x);
}
fn mc_grain(q: vec2f, scale: f32) -> f32 {
    return .54*mc_noise(q,scale)+.29*mc_noise(2.13*NOISE_ROT*q+15.3,scale)
          +.17*mc_noise(4.77*transpose(NOISE_ROT)*q-11.2,scale);
}
// Overlapping 1.97x bands. Return height in mm, its *analytic* screen
// differentials and rejected slope variance. Rotation is applied to both
// Jacobian columns. Holding LOD constant avoids differentiating a quad's LOD.
fn mc_microrelief(chart: vec2f, point_mm: vec3f, strength: f32, scale: f32) -> vec4f {
    var q = chart;
    var dx = dpdx(q);
    var dy = dpdy(q);
    var amplitude = strength;
    var envelope_grad = vec2f(dpdx(strength),dpdy(strength));
    let ex = dpdx(point_mm);
    let ey = dpdy(point_mm);
    let area = cross(ex,ey);
    // Trace of J J^T in the surface metric. A unit-amplitude signed
    // quintic value field has expected variance 3620/4851 on each slope axis.
    var metric = max(0.,(dot(ey,ey)*dot(dx,dx)+dot(ex,ex)*dot(dy,dy)
                         -2.*dot(ex,ey)*dot(dx,dy))/max(dot(area,area),1e-16));
    var sum = vec4f(0);
    for(var i=0;i<4;i++) {
        let keep = bandlimit_weight(1.,max(length(dx),length(dy))*scale);
        let jet = noised2(q);
        let height = 2.*jet.x-1.;
        let grad = 2.*jet.yz;
        let differential = amplitude*vec2f(dot(grad,dx),dot(grad,dy))+height*envelope_grad;
        let variance = (1810./4851.)*amplitude*amplitude*metric;
        sum += vec4f(keep*amplitude*height,keep*differential,variance*(1.-keep*keep));
        q = 1.97*NOISE_ROT*q+vec2f(13.73,2.91);
        dx = 1.97*NOISE_ROT*dx;
        dy = 1.97*NOISE_ROT*dy;
        metric *= 1.97*1.97;
        envelope_grad *= .48;
        amplitude *= .48;
    }
    return sum;
}
struct McLayer {
    base: vec3f, emission: vec3f, h: f32, micro: vec4f, rough: f32, wet: f32, quartz: f32
}
fn mc_layer(base: vec3f, emission: vec3f, h: f32, micro: vec4f, rough: f32,
            variance: f32, wet: f32, quartz: f32) -> McLayer {
    // GGX alpha = roughness². Match a finite-band slope width in quadrature.
    let r = min(1.,sqrt(sqrt(rough*rough*rough*rough+variance+micro.w)));
    return McLayer(base,emission,h,micro,r,wet,quartz);
}
fn mc_surface(m: McLayer, p: vec3f, n: vec3f, dh: vec2f) -> CraftSurface {
    // Do not differentiate a threshold that already depends on fwidth with
    // another quad derivative. Symmetric coarse samples remove the alternating
    // dark dashes on sloped fibres. The residual supplies its analytic jet.
    let rx = cross(dpdy(p),n);
    let ry = cross(n,dpdx(p));
    let det = dot(dpdx(p),rx);
    let derivative = dh+m.micro.yz;
    let slope = (rx*derivative.x+ry*derivative.y)*sign(det)/max(abs(det),1e-16);
    return CraftSurface(m.base,m.emission,normalize(n-slope),(m.h+m.micro.x)*.001,m.rough,m.wet,m.quartz);
}

// A localised, randomly phased carrier on the fibre chart. A finite packet
// yields split-ended striations where a global sinusoid would run edge to edge.
fn mc_packet(q: vec2f, scale: f32) -> vec2f {
    let dist = mc_pitch(q)*scale;
    let keep = bandlimit_weight(1.55,dist);
    let cell = vec2i(floor(q));
    var amp = 0.;
    for (var j=-1; j<=1; j++) {
        for (var i=-1; i<=1; i++) {
            let k = cell+vec2i(i,j);
            let d = vec2f(vec2i(i,j))+vec2f(lattice(vec3i(k,5)),lattice(vec3i(k,9)))-fract(q);
            let envelope = 1.-smoothstep(.76,.99,length(d));
            amp += envelope*(2.*lattice(vec3i(k,13))-1.)*{{GABOR_ATOM}}(d,1.5707963,1.36,1.15);
        }
    }
    return vec2f(amp*keep,1.-keep*keep);
}

// Piecewise planar fracture displacement on triangular strata. Adjacent
// triangles interpolate their shared edge. The cusp reflects a different
// piece of sky on each side, even with identical glass pigment.
fn mc_cleavage(q: vec2f, scale: f32) -> f32 {
    let skew = vec2f(q.x+.45*q.y,.91*q.y);
    let cell = vec2i(floor(skew));
    let t = fract(skew);
    let corner = select(vec2i(0,1),vec2i(1,0),t.x>t.y);
    let a = lattice(vec3i(cell,149));
    let b = lattice(vec3i(cell+corner,149));
    let c = lattice(vec3i(cell+1,149));
    let folded = a*(1.-max(t.x,t.y))+b*abs(t.x-t.y)+c*min(t.x,t.y);
    return (folded-.5)*bandlimit_weight(1.,mc_pitch(skew)*scale);
}

fn mc_flow_chart(mm: vec2f, vel: vec2f, strain: vec2f, scale: f32) -> vec2f {
    let axis = select(vec2f(1,0),vel/max(length(vel),1e-8),length(vel)>1e-8);
    let across = vec2f(-axis.y,axis.x);
    var q = vec2f(dot(mm,axis),dot(mm,across));
    let stretch = 1.+.16*clamp(length(vel),0.,3.)+.19*clamp(dot(strain,across),-.8,1.8);
    q = vec2f(q.x/stretch,stretch*q.y+.29*clamp(dot(strain,axis),-2.,2.)*q.x);
    // Pull a transverse material line around a buckling centre. Strength goes
    // to zero inside the cell boundary, so adjacent charts join continuously.
    let size = vec2f(75.,49.);
    let box = q/size+vec2f(.34,.56);
    let k = vec2i(floor(box));
    let r = 2.*(fract(box)-.5);
    let twist = (1.-smoothstep(.05,.98,length(r)))*(.61+.70*lattice(vec3i(k,7)))
                *select(-1.,1.,lattice(vec3i(k,3))>.48);
    let rot = mat2x2f(cos(twist),sin(twist),-sin(twist),cos(twist));
    q += .5*size*(rot*r-r);
    q.y += 7.3*mc_noise(q/vec2f(32.,18.)+5.2,scale)
          +2.6*mc_noise(q/vec2f(20.,8.4)-7.3,scale)
          +.62*mc_noise(q/vec2f(8.3,2.4)+2.,scale);
    q.x += 1.8*mc_noise(q/vec2f(13.,7.2)+9.8,scale);
    return q;
}
fn mc_glass(p: vec2f, flow_vel: vec2f, stress_grad: vec2f, fp: f32) -> McLayer {
    let mm = p*1000.;
    let sc = max(1.,fp/max(mc_pitch(p),1e-9));
    let draw = mc_flow_chart(mm,flow_vel,stress_grad,sc);
    let shear = mc_grain(draw/vec2f(14.,5.9)+11.7,sc);
    let fault = mc_edge(shear-.12,.11,sc);
    let q = draw+vec2f(2.1,-.72)*fault;
    let broad = mc_noise(q/vec2f(21.,6.8)+3.71,sc);
    let flake = mc_noise(q/vec2f(10.3,2.35)+1.48,sc);
    let sliver = mc_noise(q/vec2f(4.3,.82)-2.54,sc);
    let hair = mc_noise(q/vec2f(1.45,.34)+7.9,sc);
    let packet = mc_packet(q/vec2f(2.1,.24),sc);
    let grit = mc_grain(mm/1.1+4.9,sc);
    // A weak interface between successive sheets opens through tension. Pores
    // are excursions of this same transverse stress field within the outer lip.
    let phase = q.y/79.+.030*mc_noise(q/26.,sc);
    let opening = (abs(fract(phase+.5)-.5)*79.-9.3)
                  +4.2*broad+1.8*flake+.65*sliver+.15*hair;
    let slit = 1.07-abs(.70*broad+.55*flake+.32*sliver)*2.6;
    let vesicle = mc_edge(slit-.80-.15*hair,.13,sc)*mc_edge(7.-abs(opening-2.7),1.8,sc);
    let bank = mc_edge(opening-2.4*vesicle,.28,sc);
    let lamina = .58*broad+.43*flake+.27*sliver+.15*hair+.16*shear;
    let raft = mc_edge(lamina-.33-.018*max(0.,-opening),.047,sc);
    let peel = mc_edge(.09-abs(lamina+.19),.048,sc)*mc_edge(.53*broad-.30*shear+.14,.16,sc);
    let lid = max(bank*(1.-.94*peel),raft);
    let lip = exp(-.19*abs(opening-1.6));
    let dust = mc_edge(.66*flake+.34*sliver+.19*grit+.21*lip-.38,.065,sc)*lid;
    let ripple = mc_noise(vec2f(q.x/10.,q.y/1.5+1.18*flake)+5.,sc);
    let glass = mix(vec3f(.016,.012,.022),vec3f(.060,.044,.063),.5+.45*broad);
    let basalt = vec3f(.087,.058,.059)*(.86+.45*grit);
    let crushed = mc_grain((mm+1.6*vec2f(flake,shear))/.91,sc);
    let split_skin = mc_edge(.45*flake+.26*sliver+.27*crushed+.17*grit-.18,.10,sc);
    let frost = split_skin*lid;
    let facet_chart = q/vec2f(3.9,1.75)+vec2f(.41*sliver,.27*hair);
    let chip = mc_cleavage(facet_chart,sc)+.47*mc_cleavage(facet_chart*2.22+5.3,sc);
    let powder = mc_edge(crushed+.24*sliver-.11,.14,sc);
    let rock = mix(glass*vec3f(.60,.72,1.12),basalt*(.54+1.65*powder),dust)
               *mix(.08,1.,lid)*(.83+.36*crushed+.29*chip);
    let h = .82*broad+.32*flake+lid*(2.55+1.5*broad+.69*ripple+.31*sliver)
            +1.68*lip-.52*vesicle+.11*hair+.039*packet.x+.21*dust*grit+.12*lid*crushed+.40*fault+.26*frost+(.29+.38*frost)*chip*lid;
    // Keep this chart independent of dust coverage. Scaling absolute coordinates
    // by a varying mask drags the grain sideways at every glass/dust boundary.
    let micro = mc_microrelief((q+vec2f(shear,.21*sliver))/vec2f(2.8,1.62),
                  vec3f(mm,0),mix(.035,.24,lid)*(.51+.49*max(dust,frost)),sc);
    let stream = q.y+1.8*flake+.66*ripple+.22*sliver;
    let silk = mc_noise(vec2f(q.x/7.3,stream/.72)+8.2,sc);
    let lace = mc_edge(.62*flake+.34*sliver+.22*ripple+.19*silk-.22,.13,sc);
    // Entrained cooler skins wrap back into the hot stream. Take a thin
    // transverse contour in the folded chart, and arrest it before it can
    // make a continuous hatch from bank to bank.
    let convect = q+vec2f(3.7*ripple,1.62*flake+.75*ripple);
    let thread = mc_noise(convect/vec2f(4.9,1.38)+19.4,sc)+.29*silk;
    let filament = (1.-mc_edge(abs(thread)-.105,.075,sc))*mc_edge(.51*flake+.34*ripple+.15,.19,sc);
    let advected = mc_grain(vec2f(q.x/1.4,(stream+.21*silk)/.56),sc);
    let heat = saturate(.62+.26*broad+.15*ripple+.12*sliver-.39*lace+.075*hair+.13*silk-.32*filament+.13*advected);
    let open_light = vec3f(1.03+.27*heat,.011+.91*pow(heat,2.0),.0007+.004*heat*heat*heat);
    let taper = mc_edge(.29*flake+.35*ripple+.34*broad+.16,.19,sc);
    let trace = mc_edge(.11-abs(.71*silk+.26*sliver+.23*hair),.059,sc)*taper*(1.-lid);
    let edge_light = vec3f(.68,.018,.001)*exp(-.65*abs(opening-1.4));
    let emission = (1.-lid)*open_light*mix(vec3f(1),vec3f(.93,.47,.14),trace)*mix(vec3f(1),vec3f(.59,.17,.08),bank)+edge_light+.05*lip*vec3f(.8,.016,.002);
    let rough = mix(.08+.14*(.5+.5*sliver),.78+.14*(.5+.5*grit),dust);
    return mc_layer(rock,emission,h,micro,rough,
                      .00018*packet.y+.004*dust*(1.-bandlimit_weight(4.,fp*1000.)),0.,0.);
}

// The first two cells share the same anisotropic metric. Retain both sides'
// planes and chemistry to antialias a boundary without outlining each grain.
struct McMineral { key: vec3i, delta: vec3f, distance2: f32 }
fn mc_mineral(cell: McMineral, folia: f32, sc: f32) -> vec4f {
    let id = cell.key;
    let grade = lattice(id+vec3i(31,14,-9))+.24*folia;
    let mica = 1.-smoothstep(.24,.35,grade);
    let quartz = smoothstep(.65,.73,grade);
    let tilt = vec2f(lattice(id+13),lattice(id+53))-.5;
    let plane = dot(cell.delta.xy,tilt)*.64+.31*(lattice(id+71)-.5);
    // A twin cleavage step cuts across the feldspar face, with an independent
    // plane orientation and phase for every crystal.
    let twins = mc_edge(dot(cell.delta.xy,vec2f(.75,1.))+tilt.x,.06,sc);
    return vec4f(mica,quartz,plane+.085*twins*(1.-mica),lattice(id+37));
}
fn mc_rock(p: vec3f, n: vec3f, runoff: f32, fp: f32) -> McLayer {
    let mm = p*1000.;
    let chart = mm.xy+mm.z*vec2f(.43,-.61);
    let sc = max(1.,fp*1000./max(max(length(dpdx(mm)),length(dpdy(mm))),1e-6));
    let bed = vec2f(.91*chart.x-.42*chart.y,.42*chart.x+.91*chart.y);
    let shoulder = mc_noise(chart/33.+4.17,sc);
    let s = bed.y+6.1*shoulder+2.9*mc_noise(bed/vec2f(18.,9.)-2.4,sc);
    let folia = mc_grain(vec2f(bed.x/27.,s/5.4)+7.1,sc);
    let tooth = mc_grain(chart/2.25+1.1,sc);
    let q = vec3f(bed.x/2.9,s/1.58,mm.z/2.6+.30*shoulder+.18*tooth)
           +vec3f(.30*tooth,.19*mc_noise(bed/2.35+6.2,sc),1.6);
    let k = vec3i(floor(q));
    var a = McMineral(k,vec3f(0),10.);
    var b = a;
    for(var z=-1;z<=1;z++) {
        for(var y=-1;y<=1;y++) {
            for(var x=-1;x<=1;x++) {
                let step = vec3i(x,y,z);
                let id = k+step;
                let site = vec3f(lattice(id+113),lattice(id+59),lattice(id+97));
                let d = vec3f(step)+.23+.54*site-fract(q);
                let grain = McMineral(id,d,dot(d,d));
                if grain.distance2<a.distance2 { b=a; a=grain; }
                else if grain.distance2<b.distance2 { b=grain; }
            }
        }
    }
    let cell_pitch = sc*max(length(dpdx(q)),length(dpdy(q)));
    let width = max(.048,cell_pitch);
    let boundary = (b.distance2-a.distance2)/max(.01,2.*length(b.delta-a.delta));
    let g = mix(mc_mineral(b,folia,sc),mc_mineral(a,folia,sc),
                .5+.5*smoothstep(0.,width,boundary));
    let grain = mix(vec4f(.30,.31,0.,.50),g,bandlimit_weight(1.,cell_pitch));
    let fines = mc_grain(chart/.96-3.2,sc);
    let rivulet = mc_noise(vec2f(chart.x*.20+.31*shoulder,mm.y/22.)+3.8,sc);
    let film = saturate(runoff*(.62+.33*rivulet-.23*folia-.15*shoulder));
    let rust = mc_edge(.63*folia+.27*rivulet+.22*tooth-.36,.17,sc);
    let colony = .58*mc_noise(chart/24.+8.3,sc)+.34*mc_noise(chart/9.3-2.1,sc)
                 +.24*tooth+.18*fines+1.16*n.y-.19*film;
    let lichen = mc_edge(colony-.24,.083,sc);
    let pit = mc_edge(.60*tooth+.55*fines+.21*grain.x-.52,.14,sc);
    let stone = mix(mix(vec3f(.175,.145,.108),vec3f(.034,.033,.028),grain.x),
                    vec3f(.33,.345,.306),grain.y)*(.71+.56*grain.w+.20*fines);
    let stain = mix(stone,stone*vec3f(.93,.54,.29),rust*.77);
    let biofilm = stain*mix(vec3f(1),vec3f(.14,.19,.13),film);
    let tips = saturate(.48+.61*fines+.41*tooth+.72*n.y+.27*shoulder);
    let sage = mix(vec3f(.031,.052,.009),vec3f(.36,.36,.088),tips*tips);
    let chips = mc_grain((chart+vec2f(tooth,folia))/.76+21.3,sc);
    let fractured = mc_edge(chips+.31*tooth-.12,.16,sc);
    let base = mix(biofilm*(.78+.59*fractured),sage*(.54+1.08*fractured),lichen)*(.98-.27*pit);
    let crust = mc_grain(chart/vec2f(1.6,1.9)+vec2f(tooth,folia),sc);
    let islands = mc_edge(.64*crust+.24*fines-.09,.20,sc);
    let micro = mc_microrelief((chart+vec2f(.32*fines,.54*tooth))/1.72,
                      mm,mix(.155,.30,lichen)*(.68+.32*islands),sc);
    let h = 3.7*shoulder+2.1*folia+.67*tooth+grain.z-.39*pit
            +lichen*(.37+.22*fines)+.13*fines+.095*chips+lichen*.32*islands;
    let rough = mix(mix(.49,.18,grain.x+.65*grain.y),.82,lichen);
    return mc_layer(base,vec3f(0),h,micro,rough,.013*(1.-bandlimit_weight(3.2,fp*1000.)),
                      film*(1.-.93*lichen),grain.y*(1.-lichen));
}

// One attached secondary fibre per irregularly phased lane segment. Height
// rises towards the free tip. The support vanishes before its hash key changes.
fn mc_loose_fibre(chart: vec2f, sc: f32) -> vec2f {
    let u = chart.x/.91;
    let lane = i32(floor(u));
    let repeat_mm = 4.8+5.*lattice(vec3i(lane,7,3));
    let v = chart.y/repeat_mm+lattice(vec3i(lane,5,21));
    let key = vec3i(lane,i32(floor(v)),31);
    let t = fract(v);
    let reach = .35+.56*lattice(key+38);
    let axial = mc_edge(t-.045,.035,sc)*mc_edge(reach-t,.050,sc);
    let spine = .21+.49*lattice(key+17)+(.26*lattice(key+51)-.13)*t*t;
    let width = (.07+.11*lattice(key+22))*(1.-.78*smoothstep(.16,reach,t));
    let d = abs(fract(u)-spine);
    let fibre = axial*mc_edge(width-d,.034,sc)*bandlimit_weight(1.4,sc*mc_pitch(chart/.91));
    return vec2f(fibre,fibre*t);
}
fn mc_bark(uv: vec2f, p: vec3f, moisture: f32, fp: f32) -> McLayer {
    let mm = uv*1000.;
    let sc = max(1.,fp/max(mc_pitch(uv),1e-9));
    let weather = mc_grain((p.xy+p.z*vec2f(.73,.31))*37.+4.5,sc);
    let drift = 4.5*mc_noise(mm/vec2f(28.,42.)-4.6,sc)+1.85*mc_noise(mm/vec2f(13.,19.)+7.3,sc);
    let s = mm.x+drift+.50*mc_noise(mm/vec2f(4.,8.)+6.6,sc);
    let q = vec2f(s,mm.y);
    let bundle = mc_noise(q/vec2f(4.7,29.)+7.42,sc);
    let fray = mc_noise(q/vec2f(1.4,10.)+17.1,sc);
    let strand = mc_noise(q/vec2f(.57,4.7)+3.1,sc);
    let lint = mc_packet(q.yx/vec2f(2.2,.25),sc);
    // Strain opens cracks along level sets in the cambium. Each younger
    // fibre bundle bends with its parent and has its own finite tear length.
    let parent = mc_noise(q/vec2f(12.3,49.)-6.7,sc);
    let twist = mc_noise(q/vec2f(5.2,16.)+2.51,sc);
    let r = q+vec2f(1.95*parent+.82*bundle+.27*fray,3.8*twist);
    let fibre = mc_noise(r/vec2f(.81,5.1)+21.7,sc);
    let hair = mc_noise(r/vec2f(.29,2.6)-2.71,sc);
    let splinter = mc_noise(r/vec2f(1.85,16.4)-3.81,sc);
    let seam_coord = (s+3.6*parent+1.4*twist+.45*fibre)/53.+.28;
    let seam = (fract(seam_coord+.5)-.5)*53.;
    let slot = exp(-abs(seam)/2.50);
    let shoulder = exp(-abs(seam-4.4)/3.60);
    let lip = exp(-abs(seam-2.1-.70*fray-.30*fibre)/.69);
    let rind_face = smoothstep(-1.0,4.4,seam)*(1.-smoothstep(5.,16.,seam+1.8*parent));
    let split = .71*parent+.44*bundle+.25*fray+.11*strand;
    let cleft = 1.-mc_edge(abs(split+.07)-.115,.090,sc);
    let cambium = .46*bundle+.46*splinter+.23*fibre+.14*hair+.22*parent;
    let rind = mc_edge(cambium+.11,.115,sc);
    // A cross-break removes a wedge of weathered rind. Its tip retreats
    // farther along weak fibres, giving the cut a broom-like end.
    let tear = mc_noise(r/vec2f(9.7,8.2)+7.85,sc)+.47*twist+.34*splinter+.18*fibre;
    let intact = mc_edge(tear+.39,.10,sc);
    let shell = rind*intact*(1.-.85*cleft)*(1.-.82*slot);
    let lifted = shell*(.62+.38*mc_edge(tear,.55,sc));
    let shreds = mc_edge(fibre*.63+strand*.35+hair*.22-.32,.105,sc);
    let exposed = saturate((1.-shell)*(.66+.40*bundle)-.42*cleft);
    let broken_fibre = mc_edge(.093-abs(.56*fibre+.36*strand+.22*hair+.13*splinter),.095,sc)
                       *mc_edge(.52*splinter+.32*fray+.14*parent+.06,.18,sc);
    let silver = saturate(.016+.25*parent+.31*weather+.20*shell+.12*shreds+
                          .60*rind_face+.36*shoulder+.33*lip);
    let dry = mc_edge(.52*shell+.55*weather+.26*hair-.82,.11,sc);
    let damp = saturate(moisture*(.27+.44*cleft+.40*exposed-.20*weather));
    let rind_color = mix(vec3f(.069,.026,.013),vec3f(.40,.343,.265),silver*silver);
    let bast = mix(vec3f(.081,.023,.009),vec3f(.315,.103,.037),saturate(.49+.37*fray+.31*fibre));
    let grit = mc_grain((mm+vec2f(fray,bundle))/.88,sc);
    var base = mix(rind_color,bast,saturate(exposed+.30*(1.-rind_face)*(1.-cleft)))*(.87+.29*fibre+.17*hair+.15*grit)*(1.-.56*damp);
    base = mix(base,vec3f(.33,.228,.133),broken_fibre*(.11+.74*silver)*(.82+.40*grit));
    base = mix(base,vec3f(.32,.33,.20),dry*(.35+.19*grit))*(1.-.58*slot);
    let slub = .21*fibre+.10*hair+.28*fray;
    let filaments = mc_loose_fibre(vec2f(r.x+slub,r.y),sc)
                   *mc_edge(.53*splinter+.25*fray+.31*shell+.20*exposed-.065,.22,sc);
    let fibrous = mc_grain(vec2f((r.x+slub)/.62,r.y/1.73)+5.4,sc);
    base *= .90+.54*fibrous;
    base = mix(base,vec3f(.36,.246,.149)*(.79+.46*silver),.70*filaments.x);
    let micro = mc_microrelief(vec2f((r.x+slub)/1.6,(r.y+.71*twist)/5.2),
                               vec3f(mm,0),.215*(.57+.43*max(shell,shreds)),sc);
    let h = 1.55*parent+.91*bundle+.46*fray+.15*strand+.19*fibre+.059*hair
           +.034*lint.x+.072*grit+1.42*lifted+.42*shreds*shell-1.88*cleft+.66*weather-3.5*slot+1.32*shoulder+.24*broken_fibre+.86*lip+2.2*rind_face+.25*filaments.y;
    return mc_layer(base,vec3f(0),h,micro,
                      .78-.29*damp+.068*fibre,.006*lint.y,.12*damp,0.);
}


// One pixel-wide central difference for the coarse relief. The half-width
// follows the surface projection. Keep the O(0.2 mm) slope analytic.
fn torn_volcanic_glass(p: vec2f, flow_vel: vec2f, stress_grad: vec2f, fp: f32) -> CraftSurface {
    let px=.5*dpdx(p); let py=.5*dpdy(p);
    let vx=.5*dpdx(flow_vel); let vy=.5*dpdy(flow_vel);
    let sx=.5*dpdx(stress_grad); let sy=.5*dpdy(stress_grad);
    let m=mc_glass(p,flow_vel,stress_grad,fp);
    let dx=mc_glass(p+px,flow_vel+vx,stress_grad+sx,fp).h-mc_glass(p-px,flow_vel-vx,stress_grad-sx,fp).h;
    let dy=mc_glass(p+py,flow_vel+vy,stress_grad+sy,fp).h-mc_glass(p-py,flow_vel-vy,stress_grad-sy,fp).h;
    return mc_surface(m,vec3f(1000.*p,0),vec3f(0,0,1),vec2f(dx,dy));
}
fn wet_gneiss_granite(p: vec3f, n: vec3f, runoff: f32, fp: f32) -> CraftSurface {
    let px=.5*dpdx(p); let py=.5*dpdy(p);
    let nx=.5*dpdx(n); let ny=.5*dpdy(n);
    let wx=.5*dpdx(runoff); let wy=.5*dpdy(runoff);
    let m=mc_rock(p,n,runoff,fp);
    let dx=mc_rock(p+px,normalize(n+nx),saturate(runoff+wx),fp).h-mc_rock(p-px,normalize(n-nx),saturate(runoff-wx),fp).h;
    let dy=mc_rock(p+py,normalize(n+ny),saturate(runoff+wy),fp).h-mc_rock(p-py,normalize(n-ny),saturate(runoff-wy),fp).h;
    return mc_surface(m,1000.*p,n,vec2f(dx,dy));
}
fn shredded_cedar_bark(uv: vec2f, p: vec3f, moisture: f32, fp: f32) -> CraftSurface {
    let ux=.5*dpdx(uv); let uy=.5*dpdy(uv);
    let px=.5*dpdx(p); let py=.5*dpdy(p);
    let wx=.5*dpdx(moisture); let wy=.5*dpdy(moisture);
    let m=mc_bark(uv,p,moisture,fp);
    let dx=mc_bark(uv+ux,p+px,saturate(moisture+wx),fp).h-mc_bark(uv-ux,p-px,saturate(moisture-wx),fp).h;
    let dy=mc_bark(uv+uy,p+py,saturate(moisture+wy),fp).h-mc_bark(uv-uy,p-py,saturate(moisture-wy),fp).h;
    return mc_surface(m,vec3f(1000.*uv,0),vec3f(0,0,1),vec2f(dx,dy));
}
