// Phosphor on the curved face of the tube. Use a footprint in screen
// coordinates so engraved divisions merge as the camera leaves the cabin.
fn traceWidth(d: f32,width: f32,pixel: f32) -> f32 {
    let k = max(width,pixel);
    return (1.-smoothstep(k-.8*pixel,k+.8*pixel,abs(d)))*width/k;
}
fn instrument(chart: vec2f,pixel: f32,attitude: bool) -> vec3f {
    var q: vec2f = chart*vec2f(1.41,1.);
    q*=1.+.036*dot(chart,chart);
    let r = length(q);
    let edge = abs(q)-vec2f(1.255,.8);
    let mask = 1.-smoothstep(.13,.16+pixel,length(max(edge,vec2f(0.))));
    let pitch = max(.001,pixel);
    let grid = abs((.25*fract((q+.125)*4.))-.125);
    let reticle = traceWidth(min(grid.x,grid.y),.005,pitch);
    var mark: f32 = 0.;
    var warn = 0.;
    var phosphor: vec3f = vec3f(.19,.97,.78);
    if(attitude){
        // Roll about the projected vertical. Both the horizon and the
        // ladder are fixed to the orbital pose, independent of the eye.
        let up = normalize(-planetAxis.xy);
        let p = vec2f(dot(q,vec2f(up.y,-up.x)),dot(q,up));
        let y = p.y+.10;
        let span = abs(p.x);
        let rung = (.25*fract((y+.125)/.25))-.125;
        let len = select(select(.23,.43,abs(y)<.4),.93,abs(y)<.124);
        mark=traceWidth(rung,.012,pitch)*step(span,len)*step(.089,span);
        mark+=traceWidth(span-len,.009,pitch)*step(abs(rung+.031),.032);
        mark+=.075*step(0.,y);
        warn=traceWidth(q.y+.51*max(0.,.15-abs(q.x)),.021,pitch)*step(abs(q.x),.36);
        warn+=traceWidth(r-.051,.013,pitch);
        phosphor=vec3f(.138,.62,1.);
    }else{
        let ring = (.25*fract((r+.125)/.25))-.125;
        let angle = atan2(q.y,q.x+1.e-7);
        let tooth = (.098175*fract((angle+.049087)/.098175))-.049087;
        mark=.36*traceWidth(ring,.011,pitch)*step(r,.77);
        mark+=traceWidth(tooth*r,.01,pitch)*step(.71,r)*step(r,.79);
        mark+=.63*traceWidth(dot(q,vec2f(.48,-.877)),.009,pitch)*step(r,.76);
        let blip = min(length(q-vec2f(.207,.097)),length(q+vec2f(.334,.136)));
        warn=traceWidth(blip,.033,pitch)+.5*traceWidth(blip-.086,.008,pitch);
        mark+=traceWidth(max(abs(q.x),abs(q.y))-.073,.01,pitch);
    }
    let row = (.092*fract((q.y+.046)/.092))-.046;
    let rail = traceWidth(row,.017,pitch)*step(abs(q.y),.732);
    let bar = step(1.078,abs(q.x))*step(abs(q.x),1.255);
    mark+=bar*rail*(.15+.85*step(q.y,select(-.17,.36,q.x<0.)));
    warn+=bar*rail*step(.61,q.y);
    // Suppress lines below Nyquist. The phosphor still has integrated
    // radiance on the far side of the windshield.
    let scan = 1.+.135*cos(218.*q.y)*(1.-smoothstep(.003,.014,pitch));
    return mask*scan*(phosphor*(.042+.132*reticle+.86*mark)+vec3f(2.1,.675,.101)*warn);
}

// Project the lamp disc into the local hemisphere. The BRDF already
// broadens its lobe by the source's angular radius.
fn cabinDisc(a: Alloy,v: vec3f,offset: vec3f,radius: f32,axis: vec3f,radiance: vec3f) -> vec3f {
    let d = max(.00001,length(offset));
    let l = offset/d;
    let w = min(.95,radius/d);
    let falloff = smoothstep(-w,.68,-dot(l,axis));
    return metalLight(a,v,l,radiance*(3.14159*w*w*falloff),w);
}
fn cabinLights(a: Alloy,v: vec3f,p: vec3f) -> vec3f {
    var sum: vec3f = vec3f(0.);
    // Rigid placement of the pilot furniture in the expanded cabin.
    let local = p+vec3f(0.,.032,.038);
    for (var i = 0; i<2; i++){
        let s = select(1.,-1.,i==0);
        let hood = vec3f(.091*s,.458,1.964);
        let display = vec3f(.059*s,.41,2.021);
        let tint = select(vec3f(.09,.52,.97),vec3f(.11,.84,.65),i==0);
        sum+=cabinDisc(a,v,hood-local,.008,vec3f(-s*.34,-.84,.42),vec3f(41.,18.,6.9));
        sum+=cabinDisc(a,v,vec3f(.109*s,.529,1.929)-local,.014,vec3f(-s*.54,-.72,.15),vec3f(13.,5.,1.95));
        sum+=cabinDisc(a,v,display-local,.021,vec3f(0.,.945,-.326),tint*.96);
        sum+=cabinDisc(a,v,vec3f(.106*s,.431,1.975)-local,.009,vec3f(-s,0.,0.),vec3f(6.1,1.57,.38));
    }
    // A lamp over the circular pressure door and a cooler source seen
    // down the short passage. The lip of the hatch masks the latter.
    let brow = vec3f(.05,.553,1.727);
    sum+=cabinDisc(a,v,brow-p,.019,vec3f(0.,-.82,.57),vec3f(12.,8.8,4.4));
    let hatch = vec3f(.05,.484,1.67);
    let crossing = mix(hatch.xy,p.xy,clamp(.045/max(.001,p.z-hatch.z),0.,1.));
    let clear = 1.-smoothstep(.067,.088,length(crossing-vec2f(.05,.444)));
    sum+=clear*cabinDisc(a,v,hatch-p,.018,vec3f(0.,-.3,.95),vec3f(6.,5.8,4.4));
    // The outboard task lamps light the inclined banks of toggles.
    for (var i = 0; i<2; i++){
        let s = select(1.,-1.,i==0);
        sum+=cabinDisc(a,v,vec3f(.143*s,.467,1.948)-p,.013,vec3f(-s*.33,-.94,-.12),vec3f(19.,9.2,3.4));
    }
    // Light from the two small CRTs meets under the central rib.
    // The baffled edges shield the glazing from this diffuse return.
    sum+=vec3f(.021,.029,.034)*a.base*smoothstep(.415,.458,p.y);
    return sum;
}

// Staggered impressions of a rounded punch. The height is a compact
// quartic dome, so its gradient goes to zero before the next stamp.
// Offset each row and vary punch depth without opening a seam.
fn vinylStamp(point: vec2f) -> vec3f {
    var q = point;
    q.x+=.49*(2.*fract(.5*floor(q.y)));
    let cell = floor(q);
    var h: vec3f = fract(cell.xyx*vec3f(.1031,.1030,.0973));
    h+=dot(h,h.yzx+33.33);
    h=fract((h.xxy+h.yzz)*h.zyx);
    let d = fract(q)-.5+.102*(h.xy-.5);
    let cap = max(0.,1.-5.*dot(d,d));
    return (.68+.52*h.z)*vec3f(-1.43*d*cap,cap*cap);
}

// All three figures share the mould frame, fixed to the ledge in both
// viewers. The same stock footprint filters the scale pattern. No screen
// coordinates enter the pattern and no implicit texture reads follow.
fn miniatureFinish(stock: Alloy,p: vec3f,normal: vec3f,tint: vec3f,chart: vec2f,code: f32,foot: AlloyFootprint) -> Alloy {
    var a = stock;
    var n = normal;
    let dx = foot.dx;
    let dy = foot.dy;
    let nx = foot.nx;
    let ny = foot.ny;
    let span = abs(foot.du.x)+abs(foot.dv.x);
    // The intervening codes belong to the airframe and service lamps.
    // In particular, 160 must keep the formed steel's normal and roughness.
    let enamel = code==166.;
    if(code!=158. && code!=159. && !enamel) { return a; }
    let q = (p-vec3f(.052,.390,2.023))/.00055;
    let pixel = sqrt(max(dot(dx,dx),dot(dy,dy)))/.00055;
    var variance: f32 = min(.044,(dot(nx,nx)+dot(ny,ny))/12.);
    var base: vec3f = pow(tint,vec3f(2.2));
    var rough: f32 = .213;
    if(!enamel){
        // The dry brush catches the proud tips. Keep the pressed pattern
        // across the rolled flanks, the underside and the fronts of knees.
        let pitch = select(.64,.91,code==158.);
        let keep = 1.-smoothstep(.18,.51,pixel/pitch);
        var tip: f32 = .19;
        var slope: vec3f = vec3f(0.);
        if(keep>0.){
            var w: vec3f = n*n;
            w*=w;
            w/=w.x+w.y+w.z;
            var r: vec3f = q/pitch;
            r+=.19*sin(r.yzx*1.27)+.31*sin(r.zxy*.84);
            let x = vinylStamp(r.zy);
            let y = vinylStamp(r.xz);
            let z = vinylStamp(r.xy);
            tip=mix(tip,dot(w,vec3f(x.z,y.z,z.z)),keep);
            slope=keep*(w.x*vec3f(0.,x.y,x.x)+w.y*vec3f(y.x,0.,y.y)+w.z*vec3f(z.xy,0.));
        }
        // A parting ridge follows the split of the two mould halves.
        // Only the torso has this split. The limb plugs are separate.
        var rub: f32 = 0.;
        if(code==158.){
            let amber = tint.r>tint.g;
            let blue = tint.b>tint.g;
            let side = abs(chart.x);
            let line = 1.-smoothstep(.05,.19,pixel);
            let seam = q.z/.137;
            let bead = exp(-seam*seam)*line*(1.-smoothstep(.11,.20,side));
            slope.z-=.51*seam*bead;
            // The long neck bends up through the stencil. Give the rex
            // tapered pine-green bars and the other two broken saddles.
            let neck = smoothstep(-39.,-26.,q.x)*(q.y-14.);
            let along = select(select(q.x-.39*q.y,q.x,blue),q.x+.84*neck,amber);
            let phase = along*(select(.212,.197,amber))+.11*sin(.71*along)+.21*side;
            let fade = 1.-smoothstep(.48,1.81,pixel);
            let reach = .47+.082*sin(2.81*floor(phase)+.63);
            let edge = .043+.09*pixel+.36*span;
            let bar = abs(fract(phase)-.5)+side*(select(.39,.22,amber));
            var stripe: f32 = (1.-smoothstep(.20-edge,.20+edge,bar))*
                         (1.-smoothstep(reach-edge,reach+edge,side))*fade;
            var crown: f32 = 1.-smoothstep(.04,.42,side);
            if(amber){
                // Leave the muzzle and the cheek below the eye clean.
                let clear = smoothstep(-23.,-18.,q.x);
                stripe*=1.-clear;
                crown*=1.-clear;
            }
            let wash = select(select(vec3f(.29,.48,.38),vec3f(.31,.57,.68),blue),vec3f(.57,.28,.17),amber);
            rub=.36*crown+.64*stripe;
            base*=mix(vec3f(1.),wash,rub);
            let throat = select(select(vec3f(.46,.49,.133),vec3f(.33,.56,.51),blue),vec3f(.84,.536,.20),amber);
            let margin = .633+.021*cos(along*1.7)*fade+.018*(tip-.19);
            let width = .033+.51*span;
            base=mix(base,throat,smoothstep(margin-width,margin+width,side));
            base+=bead*.043;
        }
        base*=1.+.30*(tip-.19);
        rough=.409-.112*tip-.054*rub;
        // Lost stamp slopes broaden the lobe. Smooth enamel on the pupil
        // retains the reflected lamp disc even beside the pebbled brow.
        variance+=.005*(1.-keep*keep);
        n=normalize(n-slope+n*dot(slope,n));
    }
    a.normal=n;
    let axis = select(vec3f(1.,0.,0.),vec3f(0.,0.,1.),abs(n.z)<.92);
    a.tangent=normalize(axis-n*dot(axis,n));
    a.base=base;
    a.rough=sqrt(sqrt(rough*rough*rough*rough+variance));
    return a;
}
