// Import noise/bcc_field.wgsl first. Rest chart in metres around and along
// the branch. Give the whole branch one seed, base radius and axial length.
// U winds about axis in the direction cross(axis,n). V runs from foot to tip.
// p.y is height above the damp ground or water plane, Y up.
struct TreeBark { albedo:vec3f, normal:vec3f, cavity:f32, rough:f32, moss:f32 }

// Embed the chart on a cylinder so both the value and the gradient wrap.
// j carries chart gradients in the original tangent frame. Return the field,
// its two resolved slopes and the unresolved slope variance.
fn tb_band(p:vec3f, j:mat2x2f, rate:vec2f, pixel:f32, seed:u32)->vec4f {
    let freq = rate*vec2f(length(j[0]),length(j[1]));
    let keep = 1.-smoothstep(.18,.78,pixel*max(freq.x,freq.y));
    var f = vec3f(0.);
    if keep>0. {
        let a = bcc_noise(p*rate.xxy,seed);
        let tangent = normalize(vec2f(-p.y,p.x));
        f = keep*vec3f(a.x,j*(rate*vec2f(dot(a.yz,tangent),a.w)));
    }
    return vec4f(f,.58471454*dot(freq,freq)*(1.-keep*keep));
}

// Gaussian line at distance x, convolved with the projected footprint.
// The last component is the filtered x² times the original line profile.
fn tb_line(x:f32, w2:f32, variance:f32)->vec3f {
    let inv = 1./(w2+variance);
    let t = w2*inv;
    let value = sqrt(t)*exp(-.5*x*x*inv);
    return value*vec3f(1.,-x*inv,t*(variance+x*x*t));
}

struct tb_Plates { opening:f32, lip:f32, tone:f32, slope:vec2f, lost:f32 }

// Irregular strips end where a neighbour overtakes the parent. The difference
// of squared distances is linear across a split and carries its direction.
fn tb_plates(uv:vec2f, pitch:vec2f, count:i32, j:mat2x2f, depth:f32, pixel:f32, seed:u32)->tb_Plates {
    let fade = smoothstep(.34,1.12,pixel/pitch.x);
    // Integral of the squared derivative of the two profiles below, with
    // one boundary per pitch in each direction as the unresolved limit.
    let rate = vec2f(length(j[0]),length(j[1]))/pitch;
    let far = 11.00744*depth*depth*dot(rate,rate);
    if fade>=1. { return tb_Plates(.28,.29,0.,vec2f(0.),far); }
    let cell = vec2i(floor(uv));
    var first = vec3f(0.,0.,10.);
    var second = first;
    var tone = 0.;
    for (var i=0; i<9; i++) {
        let offset = vec2i(i%3-1,i/3-1);
        let row = cell+offset;
        let column = ((row.x%count)+count)%count;
        var h = u32(column)*0x8da6b343u+bitcast<u32>(row.y)*0xd8163841u+seed;
        h = (h^(h>>16u))*0x7feb352du;
        h = (h^(h>>15u))*0x846ca68bu;
        let salt = unpack4x8unorm(h^(h>>16u))-.5;
        let d = fract(uv)-vec2f(offset)-.5-.6*salt.xy;
        let site = vec3f(d,dot(d,d));
        if site.z<first.z {
            second = first;
            first = site;
            tone = 2.*salt.z;
        } else if site.z<second.z { second = site; }
    }
    let x = .5*(second.z-first.z);
    let gradient = j*((second.xy-first.xy)/pitch);
    let metric = dot(gradient,gradient);
    let variance = metric*pixel*pixel/12.;
    let a = .067*.067;
    let b = .185*.185;
    let groove = tb_line(x,a,variance);
    let shoulder = tb_line(x,b,variance);
    let slope = depth*(.34*shoulder.y-groove.y)*gradient;
    // Square the sum before filtering. The lip and groove have opposing
    // slopes, so the mixed term subtracts energy where they overlap.
    let second_moment = tb_line(x,.5*a,variance).z/(a*a)
        + .34*.34*tb_line(x,.5*b,variance).z/(b*b)
        - .68*tb_line(x,a*b/(a+b),variance).z/(a*b);
    let mean = (1.-fade)*slope;
    let lost = max(0.,mix(depth*depth*metric*second_moment,far,fade)-dot(mean,mean));
    return tb_Plates(mix(groove.x,.28,fade),mix(shoulder.x-groove.x,.29,fade),
                     tone*(1.-fade)*(1.-groove.x),mean,lost);
}

fn tree_bark(p:vec3f, n:vec3f, axis:vec3f, uv:vec2f, radius:f32, length_m:f32,
             pixel:f32, seed:u32)->TreeBark {
    let r = max(.0005,radius);
    let age = smoothstep(.012,.157,r);
    let mature = age*(1.-.43*uv.y*uv.y);
    let arc = 6.28318530718*r;
    let count = max(3,i32(round(arc/mix(.026,.072,age))));
    let pitch = vec2f(arc/f32(count),mix(.086,.281,age));
    let xy = vec2f(fract(uv.x)*arc,uv.y*length_m);
    let theta = xy.x/r;
    let q = vec3f(r*vec2f(cos(theta),sin(theta)),xy.y);
    let identity = mat2x2f(1.,0.,0.,1.);
    let bend = tb_band(q,identity,vec2f(4.4,1.54),pixel,seed+31u);
    let burl = tb_band(q,identity,vec2f(16.1,6.1),pixel,seed+61u);
    let colony = tb_band(q,identity,vec2f(7.2,8.3),pixel,seed+73u);
    // Bend the strip boundaries and their fibres together. Carry the shear
    // into the normals and footprint so twisted grain softens at the same rate.
    let drift = pitch.x*(.46*bend.xyz+.106*burl.xyz);
    let rise = pitch.x*(.34*colony.xyz-.21*burl.xyz);
    let warped = xy+vec2f(drift.x,rise.x);
    let j = identity+mat2x2f(drift.yz,rise.yz);
    let phi = warped.x/r;
    let wood = vec3f(r*vec2f(cos(phi),sin(phi)),warped.y);
    let depth = min(.15*pitch.x,.0012+.0087*mature)*clamp(1.-.34*burl.x,.68,1.28);
    let cut = tb_plates(warped/pitch,pitch,count,j,depth,pixel,seed+193u);
    let fibre = tb_band(wood,j,vec2f(58.,9.2),pixel,seed+89u);
    let shred = tb_band(wood,j,vec2f(214.,37.),pixel,seed+151u);
    let crust = tb_band(q,identity,vec2f(34.,41.),pixel,seed+101u);
    let tips = tb_band(q,identity,vec2f(137.,116.),pixel,seed+397u);

    let wet = saturate(.19+.61*(1.-smoothstep(.19,3.68,p.y))+.16*n.y+.21*bend.x+.17*cut.opening);
    let cork = smoothstep(-.65,.71,.48*cut.tone+.43*bend.x+.72*fibre.x+.31*shred.x);
    let peel = smoothstep(.14,.54,.51*cut.tone-.63*burl.x+.28*fibre.x);
    var body = mix(vec3f(.043,.027,.019),vec3f(.19,.127,.076),cork);
    body = mix(body,vec3f(.234,.154,.082),peel*cut.lip);
    body = mix(body,vec3f(.019,.011,.007),cut.opening);
    body *= (1.-.39*wet)*(1.+.19*shred.x);

    let spread = .26*mature+.12*wet-.58*colony.x+.33*crust.x+.11*tips.x;
    let lichen = smoothstep(.51,.66,spread);
    let rind = 1.-smoothstep(.63,.8,spread);
    body = mix(body,mix(vec3f(.109,.131,.081),vec3f(.222,.218,.141),rind),lichen);
    let hold = .18*mature+.34*wet+.14*n.y+.17*cut.opening+.54*colony.x+.29*crust.x+.15*tips.x;
    let moss = smoothstep(.489,.768,hold)*smoothstep(-.04,.11,p.y);
    let green = smoothstep(-.52,.64,.67*crust.x+.65*tips.x+.22*bend.x);
    body = mix(body,mix(vec3f(.012,.023,.004),vec3f(.107,.139,.023),green),moss);

    let a = vec4f(.0033,.0027,.00064,.0014*lichen)*(.41+.59*mature);
    let bark = cut.slope+a.x*burl.yz+a.y*fibre.yz+a.z*shred.yz+a.w*crust.yz;
    let bark_loss = cut.lost+dot(a*a,vec4f(burl.w,fibre.w,shred.w,crust.w));
    let pad = .0041*crust.yz+.0016*tips.yz;
    let pad_loss = .0041*.0041*crust.w+.0016*.0016*tips.w;
    let lost = mix(bark_loss,pad_loss,moss)+moss*(1.-moss)*dot(pad-bark,pad-bark);
    let g = mix(bark,pad,moss);
    let v = cross(axis,n);
    let across = v*inverseSqrt(max(1e-12,dot(v,v)));
    let normal = normalize(n-g.x*across-g.y*cross(n,across));
    let cavity = mix(1.-.59*cut.opening,.88,moss);
    let rough = mix(.812-.143*wet+.051*cut.opening+.037*lichen,.908,moss);
    return TreeBark(body,normal,cavity,min(1.,sqrt(sqrt(rough*rough*rough*rough+.5*lost))),moss);
}
