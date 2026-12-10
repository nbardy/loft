@group(3) @binding(0) var KeyDepth: texture_depth_2d;
@group(3) @binding(1) var MoonDepth: texture_depth_2d;

// The IDs 0–18 are the bespoke mesh's Finish enum.
const BASALT = 0u;
const BONE = 1u;
const SOCKET = 2u;
const MOSS = 3u;
const LEAF = 4u;
const FIBRE = 5u;
const IRIS = 6u;
const GLINT = 7u;
const IRON = 8u;
const BOG = 9u;
const HIGHLANDS = 10u;
const SPORE = 11u;
const WOOL = 12u;
const BRASS = 13u;
const WOOD = 14u;
const PLINTH = 15u;
const SICKLE = 16u;
const FLAME = 17u;
const THREAD = 18u;
const PAD = 19u;
const LUMA = vec3f(.22,.70,.08);
const BANDLIMIT_STRENGTH = 1.0;
// Pigment and orientation correlate across clusters of adjacent fine sprigs.
const CROWN_SPRIG_SIZE = .016;

struct Material {
    color: vec3f, normal: vec3f, emission: vec3f,
    roughness: f32, metal: f32, ao: f32, specular: f32,
    transmission: vec3f, coat: f32, fuzz: f32, velvet: f32,
}

fn macro_noise(p: vec3f) -> f32 {
    return .65 * grain3(p) + .35 * grain3(p * 2.11 + vec3f(4, 1, 6));
}

fn sky(d: vec3f) -> vec3f {
    var q = vec3f(d.x * 4.2 + d.z * .7, d.y * 4.7 + 4.3, d.z * 12. + 3.2);
    q.z += grain3(q * .63) * 1.65;
    return sky_color(d, macro_noise(q));
}

fn compare_depth(map: texture_depth_2d, uv: vec2f, depth: f32) -> f32 {
    let size = vec2f(textureDimensions(map));
    let p = uv * size - .5;
    let lo = vec2i(floor(p));
    let a = step(depth, textureLoad(map, lo, 0));
    let b = step(depth, textureLoad(map, lo + vec2i(1, 0), 0));
    let c = step(depth, textureLoad(map, lo + vec2i(0, 1), 0));
    let d = step(depth, textureLoad(map, lo + vec2i(1, 1), 0));
    let f = fract(p);
    return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

const SHADOW_DISK = array(
    vec2f(-.74,-.42), vec2f(.50,-.75), vec2f(.85,.29), vec2f(-.20,.88),
    vec2f(.04,.08), vec2f(-.88,.44), vec2f(.52,.68), vec2f(-.23,-.93),
    vec2f(.19,.44), vec2f(-.45,-.12), vec2f(.45,-.26), vec2f(-.48,.62),
);

fn visibility(map: texture_depth_2d, clip: vec4f, radius: f32) -> f32 {
    let q = clip.xyz / max(.001, clip.w);
    let uv = q.xy * vec2f(.5, -.5) + .5;
    if clip.w <= 0. || q.z > 1. || any(abs(q.xy) > vec2f(.976)) { return 1.; }
    var sum = 0.;
    for (var i = 0u; i < 12u; i++) {
        sum += compare_depth(map, uv + radius * SHADOW_DISK[i], q.z);
    }
    return sum / 12.;
}

fn key_visibility(clip: vec4f, min_radius: f32) -> f32 {
    let q = clip.xyz / max(.001,clip.w);
    if clip.w <= 0. || q.z > 1. || any(abs(q.xy) > vec2f(.94)) { return 1.; }
    let uv = q.xy * vec2f(.5,-.5)+.5;
    let size = vec2f(textureDimensions(KeyDepth));
    var count = 0.;
    var blocker_distance = 0.;
    for (var i = 0u; i < 12u; i++) {
        let depth = textureLoad(KeyDepth,vec2i((uv+.014*SHADOW_DISK[i])*size),0);
        let blocked = select(0.,1.,depth < q.z);
        count += blocked;
        blocker_distance += blocked*(.12*19./(19.-depth*(19.-.12)));
    }
    let blocker = select(clip.w,blocker_distance/max(1.,count),count > 0.);
    // The .50 m dusk emitter subtends a wider penumbra as the receiver
    // separates from its nearest group of blockers. Keep contact shadows tight.
    let penumbra = .50*max(0.,clip.w-blocker)/max(.01,1.90*clip.w*blocker);
    return visibility(KeyDepth,clip,clamp(penumbra,min_radius,.017));
}

fn texture_basis(n: vec3f) -> mat3x3f {
    let t = normalize(cross(select(UP, vec3f(0, 1, 0), abs(n.z) > .97), n));
    return mat3x3f(t, cross(n, t), n);
}

fn stone_chart(p: vec3f, footprint: f32, axis: vec3f, t: vec3f, b: vec3f) -> MicroSurface {
    let scale = 1.47;
    let uv = vec2f(dot(p, t), dot(p, b)) * scale;
    return pbr_pack_surface(uv, footprint * scale, mat3x3f(t, b, axis), true);
}

fn basalt(s: Material, p: vec3f, footprint: f32, plinth: bool, shade: f32) -> Material {
    let n = s.normal;
    let sign_n = select(vec3f(-1), vec3f(1), n >= vec3f(0));
    let w2 = n * n;
    let w4 = w2 * w2;
    let w = w4 / dot(w4, vec3f(1));
    let x = stone_chart(p, footprint, vec3f(sign_n.x,0,0), vec3f(0,1,0), vec3f(0,0,sign_n.x));
    let y = stone_chart(p, footprint, vec3f(0,sign_n.y,0), vec3f(0,0,1), vec3f(sign_n.y,0,0));
    let z = stone_chart(p, footprint, vec3f(0,0,sign_n.z), vec3f(1,0,0), vec3f(0,sign_n.z,0));
    let photo = x.base_color*w.x + y.base_color*w.y + z.base_color*w.z;
    let stone = dot(photo, LUMA);
    let strata = 1. - smoothstep(.016, .087, abs(grain3(p * vec3f(3.1,3.6,14.6) + p.z * 2.4) - .49));
    let ao = dot(w, vec3f(x.micro_ao, y.micro_ao, z.micro_ao));
    let roughness = dot(w, vec3f(x.roughness, y.roughness, z.roughness));
    let mapped = (x.normal-vec3f(sign_n.x,0,0))*w.x + (y.normal-vec3f(0,sign_n.y,0))*w.y
        + (z.normal-vec3f(0,0,sign_n.z))*w.z;
    var out = s;
    out.color = (vec3f(.025,.038,.041) + stone*vec3f(.15,.19,.19) + photo*.055
        + vec3f(.020,.026,.025)*strata*grain3(p*4.8)) * select(.75, .68*shade, plinth);
    out.normal = normalize(n + mapped * .43);
    out.roughness = clamp(.71 + .18 * roughness, .72, .90);
    out.ao = mix(.69, 1., ao);
    out.specular = .37;
    return out;
}

// All three packs share the 256-square mip layout. Rows after basalt use the
// standard pack decoder with a base offset and their own chart coordinates.
fn detail_pack(uv: vec2f, footprint: f32, base: u32) -> PbrPackSample {
    let lod = clamp(log2(max(1., footprint * 256.)), 0., 8.);
    let lo = u32(lod);
    let hi = min(lo + 1u, 8u);
    let full = vec2u(256);
    let a = pbr_pack_bilinear(uv, vec2i(full >> vec2u(lo)), base + pbr_pack_count(full, lo));
    let b = pbr_pack_bilinear(uv, vec2i(full >> vec2u(hi)), base + pbr_pack_count(full, hi));
    return pbr_pack_mix(a, b, fract(lod));
}

// The imported broad blades carry signed distance across the midrib (metres),
// normalized distance along it, normalized edge reach, and reciprocal length.
// Pads carry petiole-centred XY metres, rim reach, and reciprocal radius.
fn blade_chart(b: LeafBlade, offset: vec2f) -> LeafBlade {
    var tap = b;
    tap.uv += offset;
    return tap;
}

fn blade_surface(s: Material, i: Varying, dx: vec3f, dy: vec3f,
                 chart_dx: vec2f, chart_dy: vec2f, top: bool) -> Material {
    let p = i.p;
    let pad = i.finish_id == PAD;
    let underside = !top && !pad;
    let root = i.pigment.rgb;
    let age = i.pigment.a;
    let span = 1000. / max(1.,i.chart.w);
    let size = select(max(1.,span / 112.),1.,pad);
    let chart_metric = select(vec2f(span,1000.),vec2f(1000.),pad);
    let raw = select(i.chart.yx,i.chart.xy,pad) * chart_metric;
    let raw_dx = select(chart_dx.yx,chart_dx,pad) * chart_metric;
    let raw_dy = select(chart_dy.yx,chart_dy,pad) * chart_metric;
    let uv = raw / size;
    let reach = abs(i.chart.z);
    let width = select(span*.25*sqrt(max(.04,sin(3.14159*saturate(i.chart.y)))),span,pad) / size;
    let key = u32(round(i.chart.w * (32767./128.)));
    let seed = rnd(key);
    let dry = smoothstep(1.1,1.65,root.r/max(.015,root.g));
    let maturity = saturate(.68*age+.32*seed);
    let b = LeafBlade(uv,max(0.,1.-reach)*width,span/size,width,seed,0.,maturity,0.,3.,1.);
    let pigment_uv = uv + vec2f(185.7,92.3)*seed;
    let fp = max(.06,max(length(raw_dx),length(raw_dy))/size);
    let kind = select(1u,2u,pad);
    var f = leaf_finish(kind);
    f.dry = select(.40*dry,.18,pad);
    f.dew = 0.;
    f.net = select(1.,.59,pad);
    f.rough = select(.44,.49,pad);
    let leaf = leaf_chart_tissue(pigment_uv,kind,f,fp,b,pad);
    let step_mm = max(.35,.28*fp);
    let offset = vec2f(step_mm,0);
    let hu = leaf_chart_tissue(pigment_uv+offset,kind,f,fp,blade_chart(b,offset),pad).height_m;
    let hv = leaf_chart_tissue(pigment_uv+offset.yx,kind,f,fp,blade_chart(b,offset.yx),pad).height_m;
    let slope = (vec2f(hu,hv)-leaf.height_m) * (.34/step_mm);
    let veins = vec2f(dot(slope,raw_dx),dot(slope,raw_dy));

    // Physical cuticle relief uses the pre-branch screen Jacobian. A covered
    // sample at a leaf boundary never differentiates the neighboring material.
    let cuticle = mc_microrelief_differentials(raw/.73,.016,1.,raw_dx/.73,raw_dy/.73,
        1000.*dx,1000.*dy,vec2f(0));
    let n = mc_normal_from_differentials(s.normal,dx,dy,veins+.001*cuticle.yz);
    var out = s;
    out.normal = normalize(mix(s.normal,n,.57));
    out.color = leaf.base_color * (.82+.38*seed) *
        mix(vec3f(.94,.91,.88),vec3f(1.48,.79,.37),dry);
    let crown = smoothstep(3.24,3.54,p.z);
    out.color *= select(1.05+.25*maturity,.65,underside) * mix(1.,.80,crown);
    out.ao = mix(.59,.89,leaf.micro_ao)*select(1.,.79,underside);
    out.roughness = clamp(mc_fold_roughness(leaf.roughness,cuticle.w),.42,.56);
    out.roughness = select(out.roughness,.64+.07*(1.-age),underside);
    out.specular = select(.44,.24,underside);
    out.coat = select(mix(.16,.24,maturity),.035,underside);
    out.fuzz = select(.025,.15,underside);
    let leaf_path = leaf.thickness_mm / max(.15,leaf.sss_radius_mm);
    out.transmission = .49*leaf.sss_weight*pow(max(vec3f(.001),leaf.sss_color),vec3f(leaf_path));
    if pad {
        let pondweed = smoothstep(.34,.68,macro_noise(p*20. + vec3f(8,4,2)));
        let rim = smoothstep(.64,1.,reach);
        let weather = rim*mix(.17,.78,pondweed);
        let pad_tint = clamp(root.g/.20,.54,1.46);
        out.color = mix(1.06*leaf.base_color,vec3f(.173,.191,.052),weather)*pad_tint;
        out.ao = mix(.95,.69,rim*mix(.31,1.,pondweed));
        out.normal = normalize(mix(out.normal,s.normal,.28));
        out.specular = .32;
        out.coat = .16;
    }
    return out;
}

fn fine_foliage(s: Material, i: Varying, dx: vec3f, dy: vec3f, fp: f32, top: bool) -> Material {
    let p = i.p;
    let root = i.pigment.rgb;
    let age = i.pigment.a;
    let colony_patch = macro_noise(p*5.9 + vec3f(2,7,1));
    let tissue = mix(.5,grain3(p*39.+vec3f(4.7,.92,6.1)),bandlimit_weight(1.,39.*fp));
    let crown = smoothstep(3.24,3.54,p.z);
    let birth = saturate((root.g-.07)*3.4+.37*colony_patch);
    let dry = smoothstep(1.1,1.65,root.r/max(.015,root.g));
    var color = mix(vec3f(.017,.054,.031),vec3f(.059,.136,.062),saturate(.65*colony_patch+.33*birth));
    color = mix(color,vec3f(.026,.024,.012),(1.-smoothstep(.03,.48,age))*(.26+.25*(1.-birth)));
    color = mix(color,vec3f(.110,.202,.068),smoothstep(.35,.95,age)*smoothstep(.26,.83,birth)*.72);
    color = mix(color,vec3f(.157,.091,.034),dry*smoothstep(.40,.89,age)*.66);
    let colony = macro_noise(p*15.3);
    let pigment = mix(vec3f(.015,.047,.025),vec3f(.092,.134,.057),smoothstep(.27,.72,colony*.52+birth*.48));
    color = mix(color,mix(pigment,vec3f(.093,.057,.025),dry*.58),crown*.79);
    let moss = i.finish_id == MOSS;
    var out = s;
    out.color = color * (.86+.29*tissue);
    out.roughness = .81+.10*tissue;
    out.specular = mix(select(.37,.52,top),.10,crown);
    out.fuzz = select(.22,.03,top)*(1.-crown);
    out.velvet = .34*crown;
    let roots = select(smoothstep(.02,.52,i.chart.y),smoothstep(.29,.69,colony_patch),moss);
    out.ao = mix(.47,.79,roots)*mix(1.,.76,crown);
    if moss {
        let grit = .58*grain3(p*48.)+.42*grain3(p*121.);
        let tuft = smoothstep(.33,.69,colony_patch*.56+tissue*.44);
        let bed = mix(vec3f(.012,.013,.008),vec3f(.051,.100,.037),tuft)*(.52+1.11*grit);
        out.color = mix(mix(out.color,root*vec3f(.41,.56,.58),.52),bed,crown);
        if p.z < .85 {
            let moss_turf = moss_canopy_differentials(p,s.normal,fp,dry*.26,dx,dy);
            let dais = 1.-smoothstep(.38,.85,p.z);
            out.color = mix(out.color,moss_turf.base_color*vec3f(.75,.77,.67),dais*.76);
            out.normal = normalize(mix(s.normal,moss_turf.normal,dais*.48));
            out.roughness = mix(out.roughness,moss_turf.roughness,dais);
            out.ao = mix(out.ao,moss_turf.micro_ao*.9,dais);
            out.specular = mix(out.specular,.21,dais);
            out.velvet = mix(out.velvet,.47,dais);
        }
    } else {
        out.transmission = vec3f(.043,.104,.027) * (1.-.68*crown);
    }
    return out;
}

fn crown_normal(p: vec3f) -> vec3f {
    // Ellipsoidal support fitted in metres to the upper back and moss bed.
    let radii = vec3f(1.34,1.38,.92);
    return normalize((p-vec3f(-.05,-.53,3.30))/(radii*radii));
}

fn crown_pigment(p: vec3f) -> vec3f {
    // World-space colony and moisture patches are shared by all sprig charts.
    let colonies = macro_noise(p*5.9 + vec3f(2,7,1));
    let moisture = macro_noise(p*15.3);
    let green = smoothstep(.32,.70,.82*colonies+.18*moisture);
    return mix(vec3f(.021,.039,.017),vec3f(.058,.110,.043),green);
}

fn material(i: Varying, n: vec3f, dx: vec3f, dy: vec3f, footprint: f32,
            chart_dx: vec2f, chart_dy: vec2f, top: bool) -> Material {
    let p = i.p;
    let id = i.finish_id;
    let base = i.pigment.rgb;
    let field = macro_noise(p*2.8);
    var s = Material(base,n,vec3f(0),.83,0.,1.,.65,vec3f(0),0.,0.,0.);
    switch id {
        case BASALT, PLINTH: {
            s = basalt(s,p,footprint,id==PLINTH,clamp(base.g*7.8,.38,1.17));
            if id == BASALT {
                s.ao *= mix(1.,.56,smoothstep(.025,.42,-i.chart.z));
            } else {
                let damp = smoothstep(.34,.69,field)*smoothstep(.15,.82,n.z);
                s.color *= mix(vec3f(1),vec3f(.82,.94,.89),damp);
                s.roughness = mix(s.roughness,.49,damp);
                s.specular = mix(s.specular,.49,damp);
            }
        }
        case BONE: {
            let q = vec3f(.8*p.x+.6*p.y,-.48*p.x+.64*p.y+.60*p.z,.36*p.x-.48*p.y+.80*p.z);
            let grain = (grain3(q*58.)-.5)*(1.-smoothstep(.38,1.,58.*footprint));
            let pore = grain_with_gradient(q*105.+vec3f(1.9,3.8,.43));
            let pore_filter = 1.-smoothstep(.42,1.,105.*footprint);
            let pores = smoothstep(.60,.81,pore.w)*pore_filter;
            let slope = -.30*pore.xyz*pores;
            let micro = vec3f(.80*slope.x-.48*slope.y+.36*slope.z,
                              .60*slope.x+.64*slope.y-.48*slope.z,.60*slope.y+.80*slope.z);
            s.normal = normalize(n+micro-n*dot(n,micro));
            // Squared relative visibility doubles the optical depth in the orbital walls,
            // bill seams and jaw folds while leaving open bone at the same AO.
            let cavity = smoothstep(.018,.28,-i.chart.z);
            s.color = vec3f(.64,.556,.435)*(1.+.09*grain-.23*pores)*mix(1.,.58,cavity);
            s.roughness = .765+.05*grain+.06*pores;
            s.ao = .90*sq(mix(1.,1./3.,cavity));
            s.specular = .30;
            s.transmission = vec3f(.095,.046,.017)*(1.-.72*cavity);
        }
        case SOCKET: { s.color = vec3f(.008,.006,.004)*(.80+.35*field); s.ao = .025; s.specular = .18; }
        case PAD: { return blade_surface(s,i,dx,dy,chart_dx,chart_dy,top); }
        case LEAF: {
            if i.chart.w > 0. { return blade_surface(s,i,dx,dy,chart_dx,chart_dy,top); }
            return fine_foliage(s,i,dx,dy,footprint,top);
        }
        case MOSS, FIBRE: { return fine_foliage(s,i,dx,dy,footprint,top); }
        case IRIS: {
            let amber = smoothstep(.08,.63,base.r);
            s.color = .31*base;
            s.emission = base*vec3f(3.96,3.02,1.41)*(.09+1.06*amber);
            s.roughness = .22;
        }
        case GLINT, SPORE: {
            s.emission = base*select(vec3f(.62,.57,.42),vec3f(4.45,3.74,2.15),id==GLINT);
            s.color = .20*base;
        }
        case BOG: {
            let shoal = macro_noise(p*vec3f(.62,.82,2.1));
            let fine = grain3(p*vec3f(13.,19.,5.));
            let litter = detail_pack(p.xy*.80,footprint*.80,179370u);
            let peat = smoothstep(.34,.66,shoal+.20*(field-.5)+.16*(fine-.5)+.14*(litter.height-.5));
            // The litter retains its channel-to-channel variation through the
            // golden olive regrade. Standing water progressively masks its relief.
            let gold = smoothstep(.39,.72,field*.57+shoal*.43);
            let organic = vec3f(.037,.049,.028)+litter.a.rgb*vec3f(1.00,1.11,.88);
            let shoals = organic*mix(vec3f(.72,.89,.80),vec3f(1.12,1.12,.88),gold);
            let water = vec3f(.020,.039,.049)*(1.+.45*field);
            s.color = mix(water,shoals,peat);
            // This pack projects along world +X/+Y, including at the shoal boundary.
            let slope = vec3f(litter.normal.xy,0);
            s.normal = normalize(n+(.035+.47*peat)*(slope-n*dot(n,slope)));
            let litter_r = sqrt(sqrt(max(0.,litter.roughness4)));
            s.roughness = mix(.29,clamp(.23+.76*litter_r,.51,.96),peat);
            s.specular = mix(.34,.14,peat);
            s.ao = mix(1.,mix(.80,1.,litter.a.a),peat);
        }
        case WOOL, THREAD: {
            let cloth = detail_pack(i.chart.xy*3.2,footprint*3.2,89685u);
            let texture = dot(cloth.a.rgb,LUMA);
            s.color = mix(vec3f(.045,.0035,.010),vec3f(.139,.012,.026),field)*(.74+.63*texture);
            s.normal = normalize(n+texture_basis(n)*vec3f(cloth.normal.xy*.21,0));
            s.roughness = .94;
            s.fuzz = .38;
            if id == THREAD { s.color = mix(s.color,vec3f(.232,.059,.033),.40); }
            s.color = .78*mix(vec3f(dot(s.color,LUMA)),s.color,.70);
            s.ao = .76;
        }
        case IRON, BRASS, SICKLE: {
            let wear = saturate(.12+.62*i.chart.z+.34*field);
            let bright = select(wear,.27+.61*smoothstep(.54,.95,i.chart.x),id==SICKLE);
            s.color = mix(vec3f(.063,.073,.077),vec3f(.44,.49,.50),bright);
            if id == BRASS { s.color = mix(vec3f(.133,.072,.027),vec3f(.65,.411,.145),bright); }
            s.color *= .77+.36*grain3(p*51.);
            s.roughness = .54-.33*bright;
            s.metal = .82;
        }
        case WOOD: {
            s.color = mix(vec3f(.047,.024,.012),vec3f(.157,.084,.036),grain3(p*vec3f(49,43,5)))*(.76+.37*field);
        }
        case FLAME: {
            let h = saturate((p.z-LAMP.z+.120)/.246);
            let heart = exp(-sq((h-.34)/.32));
            s.emission = mix(vec3f(4.8,.88,.064),vec3f(13.6,4.98,.48),heart);
            s.color = .06*base;
        }
        default: {}
    }
    return s;
}

fn fresnel(cosine: f32) -> f32 {
    let x = 1.-saturate(cosine);
    return .038+.962*x*x*x*x*x;
}

fn ggx(roughness: f32, nh: f32, nl: f32, nv: f32) -> f32 {
    let a2 = sq(sq(max(.12,roughness)));
    let d = nh*nh*(a2-1.)+1.;
    let g = .5/max(.00001,nl*sqrt(a2+(1.-a2)*nv*nv)+nv*sqrt(a2+(1.-a2)*nl*nl));
    return a2*g/(3.14159265*d*d);
}

fn light(s: Material, v: vec3f, l: vec3f, leaf: bool) -> vec3f {
    let nl = dot(s.normal,l);
    let nv = max(.04,dot(s.normal,v));
    let fv = fresnel(nv)*s.specular;
    let budget = (1.-fv)*(1.-s.coat*fv);
    // The bone's shallow scatter softens the light terminator on exposed ivory.
    let scatter = select(s.transmission*(.36*(1.-smoothstep(0.,.48,abs(nl)))),vec3f(0),leaf);
    if nl <= 0. {
        if !leaf { return scatter; }
        let forward = saturate(dot(v, -normalize(l+.45*s.normal)));
        let back = .65*(.35-nl)/sq(1.35)+.175*sq(sq(forward));
        return s.transmission*(budget*(1.-fresnel(-nl))*back);
    }
    let h = normalize(v+l);
    let nh = saturate(dot(s.normal,h));
    let vh = saturate(dot(v,h));
    let f = fresnel(vh);
    if leaf {
        // Body, single-scatter tissue, cuticle, fuzz and crown velvet use the
        // same view-facing sheet normal. Transmission enters on the back side.
        let diffuse = budget*max(0.,nl+.25)/sq(1.25);
        let sheen = vec3f(1)*min(f*s.specular,fv)*nl*
            ((1.-s.coat*fv)*ggx(s.roughness,nh,nl,nv)+s.coat*ggx(s.roughness,nh,nl,nv));
        let fuzz = vec3f(.39,.43,.35)*s.fuzz*.16*pow(saturate(1.-nv),3.)*diffuse;
        let velvet = s.color*s.velvet*(.85*sq(1.-nv)+.48*sq(saturate(dot(v,l))))*sqrt(nl);
        return s.color*diffuse+sheen+fuzz+velvet;
    }
    let f0 = mix(vec3f(.038),s.color,s.metal);
    let spec = mix(f0,vec3f(1),saturate((f-.038)/.962))*ggx(s.roughness,nh,nl,nv)*s.specular;
    let nap = s.fuzz*.20*sq(1.-nv)*sqrt(nl);
    return (s.color*(1.-.94*s.metal)+spec)*nl+s.color*nap+scatter;
}

@fragment fn surface_fragment(i: Varying, @builtin(front_facing) top: bool) -> @location(0) vec4f {
    let dx = dpdx(i.p);
    let dy = dpdy(i.p);
    let chart_dx = dpdx(i.chart.xy);
    let chart_dy = dpdy(i.chart.xy);
    let footprint = max(length(dx),length(dy));
    let v = normalize(Lens[0].eye.xyz-i.p);
    let face = normalize(cross(dy,dx));
    let n = normalize(i.n)*select(-1.,1.,dot(i.n,face)>=0.);
    let id = i.finish_id;
    var s = material(i,n,dx,dy,footprint,chart_dx,chart_dy,top);
    // Keep derivatives out of the material dispatch. The 2x footprint still
    // samples the roughness broadening at the final pixel's angular scale.
    let dndx = 2.*dpdx(s.normal);
    let dndy = 2.*dpdy(s.normal);
    let var_n = dot(dndx,dndx)+dot(dndy,dndy);
    let leaf = id == MOSS || id == LEAF || id == FIBRE || id == PAD;
    let p = i.p;
    var canopy_fade = 0.;
    var canopy_n = n;
    let sprig = id == MOSS || id == FIBRE || (id == LEAF && i.chart.w <= 0.);
    if BANDLIMIT_STRENGTH > 0. && sprig && p.z > 3.24 {
        let lens = Lens[0];
        let depth = dot(p-lens.eye.xyz,lens.forward.xyz);
        // All four SSAA samples use the resolved pitch for representation LOD.
        let spread = 2.*max(lens.forward.w,.001)/f32(frame.size.y);
        let w = bl_footprint_width(0.,depth,spread);
        let keep = bl_chart_keep(w,CROWN_SPRIG_SIZE);
        let strength = BANDLIMIT_STRENGTH*smoothstep(3.24,3.54,p.z);
        canopy_fade = saturate(strength)*(1.-keep);
        if canopy_fade > 0. {
            canopy_n = crown_normal(p);
            let retained = 1.-canopy_fade;
            // The original differential boost applies only to the retained
            // normal band. The discarded sprig population has its own fit.
            let roughness = sqrt(clamp(s.roughness*s.roughness+.35*var_n*retained*retained,0.,.96));
            let filtered = bl_canopy_converge(BlCanopySurface(s.normal,s.color,roughness),
                canopy_n,crown_pigment(p),.46,keep,strength);
            s.normal = filtered.normal;
            s.color = filtered.albedo;
            s.roughness = min(1.,filtered.roughness);
            s.velvet = mix(s.velvet,.46,1.-retained*retained);
            s.ao = mix(s.ao,.52,canopy_fade);
        }
    }
    if leaf && canopy_fade == 0. {
        s.roughness = sqrt(clamp(s.roughness*s.roughness+.35*var_n,0.,.96));
    }
    if id == HIGHLANDS {
        let far = smoothstep(18.,85.,length(i.p.xy));
        let color = i.pigment.rgb*(.32+.30*grain3(i.p*.63)+.43*saturate(dot(n,MOON)));
        return vec4f(mix(color*vec3f(.23,.37,.49),sky(-v)*.72,.08+.67*far),0);
    }
    let key_delta = KEY-p;
    let key_distance = dot(key_delta,key_delta);
    let l = normalize(key_delta);
    // Bias follows the entering face for both sides of the thin foliage.
    let receiver = mix(face,canopy_n,canopy_fade);
    let key_p = p + receiver*select(-.003,.003,dot(receiver,l)>=0.) + l*.012;
    let moon_p = p + receiver*select(-.003,.003,dot(receiver,MOON)>=0.) + MOON*.015;
    // At the dome scale, widen the receiver filter on the same caster maps
    // so surrounding solid geometry still casts shadows.
    let key_shadow = key_visibility(key_clip(key_p),mix(.0028,.012,canopy_fade));
    let moon_shadow = visibility(MoonDepth,moon_clip(moon_p),mix(.0029,.009,canopy_fade));
    let key_rig = .15+.85*smoothstep(.83,.978,dot(normalize(KEY_AIM-KEY),-l));
    let key_light = vec3f(3.12,2.59,1.91)*(key_rig*21./(key_distance+1.));
    let moon_light = vec3f(.78,1.33,1.76)*select(vec3f(1),vec3f(1.12,.97,.76),id==BONE);
    let landing = LAMP-p;
    let distance2 = dot(landing,landing);
    let lamp_dir = landing*inverseSqrt(max(.0001,distance2));
    // The hood eclipses the wick above the lantern. The lower cup leaves
    // enough spill to warm the forward hand and the top course of the dais.
    let hood = 1.-.83*smoothstep(.51,.95,-lamp_dir.z)-.33*smoothstep(.70,.98,lamp_dir.z);
    let lamp_bay = (.60+.18*lantern_bays(-lamp_dir))*hood;
    let wick = select(vec3f(1.94,.650,.122),vec3f(5.5,2.1,.43),leaf);
    let lamp_light = wick*lamp_bay/(distance2+.068);
    let dais = id == PAD || id == PLINTH || (id == MOSS && p.z < .55);
    let hearth = exp(-.77*dot(landing.xy,landing.xy)) * smoothstep(-.69,-.03,p.z);
    let dais_bounce = vec3f(.22,.104,.027)*hearth*mix(.34,1.,saturate(.5+.5*n.z));
    // Use the two existing light maps as a canopy exposure proxy for indirect light.
    let shelter = max(key_shadow,moon_shadow);
    let beneath_canopy = id == BASALT || (leaf && id != PAD);
    let ambient = s.ao*select(1.,mix(.48,1.,shelter),beneath_canopy);
    let fill_tint = select(vec3f(.101,.145,.192),vec3f(.139,.142,.137),id==BONE);
    let fill_n = mix(n,canopy_n,canopy_fade);
    let fill = (fill_tint*mix(.37,1.,saturate(.54+.46*fill_n.z))+select(vec3f(0),dais_bounce,dais))*ambient;
    let reflected = reflect(-v,s.normal);
    let rim = fresnel(dot(v,s.normal));
    var env = sky(reflected)+vec3f(.19,.27,.34)*smoothstep(-.08,.20,reflected.z)*(1.-smoothstep(.70,1.,reflected.z));
    if leaf {
        env = mix(env,vec3f(.065,.113,.142),sq(s.roughness)*(1.-s.coat));
    }
    var color = s.color*fill*(1.-.83*s.metal)+s.emission+
        env*mix(vec3f(rim*s.specular),s.color,s.metal)*(1.-.54*s.roughness)*ambient;
    if leaf {
        color += s.transmission*vec3f(.046,.067,.071)*ambient+s.color*fill*s.velvet*.7*sq(1.-saturate(dot(v,fill_n)));
    }
    color += light(s,v,l,leaf)*key_light*key_shadow;
    color += light(s,v,MOON,leaf)*moon_light*moon_shadow;
    if id != FLAME && id != SPORE {
        color += light(s,v,lamp_dir,leaf)*lamp_light*s.ao;
    }
    let emitter = select(0.,dot(s.emission,LUMA),id==IRIS||id==GLINT||id==FLAME);
    return vec4f(color,emitter);
}
