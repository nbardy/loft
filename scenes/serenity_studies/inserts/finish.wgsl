// Inserts study fork of ../../orbital_burn/fitted-finish.wgsl: plateFinish() for
// the name plate in the sign shot (Lens[11].x bit 4); nothing else changes.
// One finish for a camera hit, a reflection or a raster fragment.
struct Finish { metal:Alloy, glaze:bool, strip:bool }
// The name plate (../../orbital_burn/registry.js), in its own thousandths:
// px along the word, py up, r from the disc's centre. Round 3 (second try)
// keeps round 2's finishes and adds relief: the strokes of the lettering
// (registry.js, half width 1.57) and the two rings as raised bevelled metal,
// each casting a thin shadow just below it from the lamp above; the disc a
// shallow dome in a worn semi-gloss; the field matte; wear only at the
// plate's rim and round the four fasteners.
const PLATE_STROKES=array<vec4f,37>(
    vec4f(-75.0,12.0,-78.0,16.0),
    vec4f(-78.0,16.0,-88.0,16.0),
    vec4f(-88.0,16.0,-92.0,12.0),
    vec4f(-92.0,12.0,-92.0,5.0),
    vec4f(-92.0,5.0,-88.0,1.0),
    vec4f(-88.0,1.0,-79.0,-1.0),
    vec4f(-79.0,-1.0,-75.0,-5.0),
    vec4f(-75.0,-5.0,-75.0,-12.0),
    vec4f(-75.0,-12.0,-79.0,-16.0),
    vec4f(-79.0,-16.0,-89.0,-16.0),
    vec4f(-89.0,-16.0,-92.0,-13.0),
    vec4f(-51.0,16.0,-67.0,16.0),
    vec4f(-67.0,16.0,-67.0,-16.0),
    vec4f(-67.0,-16.0,-51.0,-16.0),
    vec4f(-67.0,1.0,-54.0,1.0),
    vec4f(-43.0,-16.0,-43.0,16.0),
    vec4f(-43.0,16.0,-31.0,16.0),
    vec4f(-31.0,16.0,-26.0,11.0),
    vec4f(-26.0,11.0,-26.0,6.0),
    vec4f(-26.0,6.0,-31.0,1.0),
    vec4f(-31.0,1.0,-43.0,1.0),
    vec4f(-35.0,1.0,-25.0,-16.0),
    vec4f(-2.0,16.0,-18.0,16.0),
    vec4f(-18.0,16.0,-18.0,-16.0),
    vec4f(-18.0,-16.0,-2.0,-16.0),
    vec4f(-18.0,1.0,-5.0,1.0),
    vec4f(6.0,-16.0,6.0,16.0),
    vec4f(6.0,16.0,23.0,-16.0),
    vec4f(23.0,-16.0,23.0,16.0),
    vec4f(35.0,16.0,35.0,-16.0),
    vec4f(31.0,16.0,39.0,16.0),
    vec4f(31.0,-16.0,39.0,-16.0),
    vec4f(48.0,16.0,66.0,16.0),
    vec4f(57.0,16.0,57.0,-16.0),
    vec4f(73.0,16.0,82.0,1.0),
    vec4f(82.0,1.0,91.0,16.0),
    vec4f(82.0,1.0,82.0,-16.0));

fn strokeDistance(p:vec2f)->vec3f {
    // Distance to the nearest stroke's centre line, and the direction to it.
    var best=1.e9; var dir=vec2f(0.,1.);
    for(var i=0;i<37;i++){
        let s=PLATE_STROKES[i];
        let a=s.xy; let ab=s.zw-s.xy;
        let t=clamp(dot(p-a,ab)/dot(ab,ab),0.,1.);
        let d=p-(a+ab*t); let l=length(d);
        if l<best {best=l; dir=d/max(l,1.e-4);}
    }
    return vec3f(best-1.57,dir);
}
fn ringDistance(r:f32)->f32 {return min(abs(r-49.)-.63,abs(r-59.)-1.);}
fn plateFinish(a0:Alloy,rest:vec3f,restNormal:vec3f,color:vec3f,code:f32)->Alloy {
    var a=a0;
    let side=sign(rest.x);
    let px=-side*(rest.z-1.049)*1000.;
    let py=(rest.y-(.351*(rest.z-.19)/1.46-.07))*1000.;
    let p=vec2f(px,py);
    let r=length(p);
    // The plate's own axes in hull space (registry.js `at`).
    let ex=normalize(vec3f(.097,-side*.2404,-side));
    let ey=vec3f(0.,1.,0.);
    let tilt=(ex-restNormal*dot(ex,restNormal));
    let lift=(ey-restNormal*dot(ey,restNormal));
    let stroke=strokeDistance(p);
    let ring=ringDistance(r);
    // A raised edge one unit above: shadow from the lamp falls 1.4 below it.
    let below=strokeDistance(p+vec2f(0.,1.4)).x;
    let shade=(1.-.55*(1.-smoothstep(-.3,.3,min(below,ringDistance(length(p+vec2f(0.,1.4)))))))
             ;
    if code==157. || code==154. {
        // Three finishes on the plate: the rings and each letter's bevel are
        // bare polished brass (dark body, sharp glints); each letter's face is
        // round 2's yellow-gold paint (bright, semi-matte), worn through to
        // the brass at its edges and in a few chips; the disc stays enamel.
        let onRing=code==154. || ring<stroke.x;
        let d=select(stroke.x,ring,onRing);
        let bevel=smoothstep(-.7,0.,d);
        let out2=select(stroke.yz,p/max(r,1.e-3)*sign(select(r-49.,r-59.,code==154.)),onRing);
        a.normal=normalize(restNormal+bevel*.35*normalize(tilt*out2.x+lift*out2.y+1.e-5));
        let brass=vec3f(.90,.68,.34);
        var bare=1.;
        if !onRing {
            let chip=step(.74,lsNoise(rest*1500.))*smoothstep(.15,.5,bevel);
            bare=clamp(max(smoothstep(.55,.85,bevel),chip),0.,1.);
        }
        a.base=mix(a.base,brass,bare);
        a.metal=mix(.05,1.,bare);
        a.rough=mix(.42,.14,bare);
    }else if code==34. {
        // Round 2's disc on a shallow dome, a touch glossier, with the
        // letters' shadows.
        a.normal=normalize(restNormal+.2*(r/54.)*normalize(tilt*p.x+lift*p.y+1.e-5));
        a.rough=max(.2,a.rough*.85);
        a.base*=shade;
    }else if code==153. {
        // Round 2's field, with the shadows below the raised work and bare
        // steel only at the plate's rim and round the four fasteners.
        let rim=smoothstep(112.,119.,abs(px))+smoothstep(66.,72.,abs(py));
        let bolt=1.-smoothstep(6.,10.,length(abs(p)-vec2f(101.,55.)));
        let worn=clamp(max(rim,bolt),0.,1.)*smoothstep(.4,.7,lsNoise(rest*900.));
        a.base=mix(a.base*shade,vec3f(.42,.42,.4),worn);
        a.metal=mix(a.metal,.9,worn);
        a.rough=mix(a.rough,.3,worn);
    }
    return a;
}

fn paintFitting(rest:vec3f,restNormal:vec3f,hinge:vec2f,chart:vec2f,paint:vec3f,
                code:f32,kind:f32,access:f32,foot:AlloyFootprint)->Finish {
    // The mesh palette belongs here. Other meshes can use the stock
    // without adopting the ship's paint IDs or transfer layout.
    var finish: i32 = MATTE;
    var color: vec3f = paint;
    if(code==59.){
        finish=ENAMEL;
        color*=vec3f(.69,.785,.936);
    }else if(code==56.) { finish=select(ENAMEL,BLUED,paint.r<1.18*paint.b); }
    else if(code==36. || code==93. || code==124.) { finish=BLACKENED; }
    else if(code==125. || code==24. || (code==22. && paint.r>paint.b)) { finish=LEATHER; }
    else if(code==126. || code==12. || code==22.) { finish=RUBBER; }
    else if(code==127.) { finish=NICKEL; }
    else if(code==119.) { finish=BRASS; }
    else if(code==115. && paint.r>1.25*paint.b) { finish=COPPER; }
    else if(code>=90. && code<=131.) { finish=MACHINED; }
    else if(code==34.) { finish=PRIMER; }
    else if(code==149. || code==150.) { finish=RUBBER; }
    else if(code==151. || code==156.) { finish=ENAMEL; }
    else if(code==152.) { finish=MACHINED; }
    else if(code==153.) { finish=BLACKENED; }
    else if(code==154.) { finish=COPPER; }
    else if(code==155.) { finish=GLAZE; }
    else if(code==160.) { finish=BLUED; }
    else if(code==161. || code==163.) { finish=ENAMEL; }
    else if(code==162.) { finish=PRIMER; }
    else if(code==146. || code==147. || code==148. || kind==1.) { finish=GLAZE; }
    // Preserve the manufactured finish across a hinge turn. Only its
    // shading frame follows the posed mesh into the lighting calculation.
    // Hinge meshes reuse the same local coordinates. Offset each blank
    // in material space so matching arms do not inherit identical dents.
    let stockPoint=rest+vec3f(hinge,.41*hinge.x-.62*hinge.y);
    let formed=code>=160. && code<=163.;
    let shell = code>=152. && code<=156. && code!=155.;
    var a = formedAlloyAt(stockPoint,restNormal,color,finish,chart,polished,access,formed || shell,foot);
    // The airframe is cool rolled steel, with a thinner film on the
    // renewed fairings. A tinted substrate survives along a worn bend.
    if(code==157.){
        // Thin raised cream lettering is enamel, not a light source.
        a.normal=restNormal;
        // A cap perpendicular to Z needs a different projection axis.
        let axis = select(vec3f(0.,0.,1.),vec3f(1.,0.,0.),abs(restNormal.z)>.99999);
        a.tangent=normalize(axis-restNormal*dot(axis,restNormal));
        a.rough=.38;
        a.occlusion=access;
    }
    let exterior = code==56. || code==59. || code==34. || code==36. || code==115. || code==131.;
    // A blued iron casting and a milled strap were both falling through
    // to bright stock. Keep the nickel piston and upset heads polished.
    if(code==115. && finish==MACHINED){
        let iron=(1.-smoothstep(.34,.57,color.g))*(1.-polished);
        a.base*=mix(vec3f(.85),vec3f(.31,.35,.37),iron);
        a.rough+=.078*iron;
    }
    if formed {
        // The lighter spares are painted. The darker oil-blued strips
        // retain coloured conductor reflectance between exposed burrs.
        let bare=code==160.;
        let replacement=code==161.;
        let patina=select(vec3f(.84,.79,.71),vec3f(.59,.646,.676),replacement);
        let scale=select(patina,vec3f(.64,.69,.715)*(.41+color.g),bare);
        a.base*=mix(scale,vec3f(1.),polished);
        let metal=select(select(.14,.38,replacement),.91,bare);
        a.metal=mix(a.metal,metal,.76*(1.-polished));
        a.rough=clamp(a.rough-select(.044,.070,bare)*(1.-polished),.138,.71);
    }
    if(shell || exterior){
        let dull = 1.-polished;
        if(code==156. || code==59.){
            a.base*=mix(vec3f(1.),select(vec3f(.65,.718,.756),vec3f(.281,.325,.359),code==156.),dull);
            // Lacquer over dark steel. Preserve the dull body between
            // worn beads instead of plating the entire panel in silver.
            a.metal=mix(a.metal,.68,.43*dull);
            a.rough=max(.17,a.rough-.028*dull);
        }else if(code==152.){
            a.base*=mix(vec3f(1.),vec3f(.45,.49,.51)*(.38+.91*color.g),dull);
            a.aniso=.45;
            a.rough+=.028*dull;
        }else if(code==154.){
            a.base*=vec3f(.66,.68,.61);
        }else if(code==153.){
            a.rough=max(.145,a.rough-.047);
        }
    }
    // At this scale the full gasket relief would corrugate a moulded
    // jaw. Keep the filtered pores, reduce the relief and preserve the
    // painted eye and belly pigments through the polished hull treatment.
    if(code==150.){
        a.normal=normalize(mix(restNormal,a.normal,.13));
        a.tangent=normalize(a.tangent-dot(a.tangent,a.normal)*a.normal);
        a.base=mix(pow(color,vec3f(2.2)),a.base,.19);
        a.rough=.32+.19*a.rough;
    }else if(code==151.){
        // Baked enamel on the desks stays blue on the broad faces.
        // Only the edges that have actually worn through carry nickel.
        a.base=mix(pow(color,vec3f(2.2)),a.base,.35);
        a.metal*=.64;
        a.rough=.19+.57*a.rough;
    }
    // The cheek and nozzle leaves carry their actual rolled profiles.
    // Preserve those slopes underneath the shallow hammer marks.
    if(code==123.){
        a.normal=normalize(mix(restNormal,a.normal,.32));
        a.tangent=normalize(a.tangent-dot(a.tangent,a.normal)*a.normal);
        a.base*=mix(vec3f(.428,.442,.434),vec3f(.94),polished);
        a.rough=mix(.245,.15,polished)+.42*(a.rough-.25);
        a.aniso=.22;
    }
    // Apply scoring to metal and painted stock. A rubber seat or the
    // glass facing the core should never inherit the blade scratches.
    let soft = finish==RUBBER || finish==LEATHER;
    // Only the local projected footprint determines the resolved slopes.
    var scored: f32 = select(1.,0.,finish==MATTE || finish==GLAZE || soft);
    if(finish==BLACKENED || finish==NICKEL) { scored*=.56; }
    var damage: f32 = select(0.,.36,exterior);
    if(shell) { damage=.43; }
    // Repeated handling wears the rim and catches. Keep the protected
    // middle quiet enough to reveal the bend in the reflected light.
    let rub=smoothstep(.41,.97,max(abs(chart.x),abs(chart.y)));
    if(formed) {
        damage=select(.36,.57,code==161. || code==162.)*(.68+.32*rub);
        scored*=.36+.30*rub;
    }
    if(code==56.) { damage=.66; }
    if(code==59.) { damage=.83; }
    if(code==156.) { damage=.49+.29*rub; }
    a=miniatureFinish(a,rest,restNormal,color,chart,code,foot);
    // Invoke the triplanar sampler before any fragment exits. The coating
    // is independent of the higher frequency knife marks and their mips.
    a=wearCoatAt(a,stockPoint,restNormal,chart,damage*(1.-.83*polished),foot);
    let cladding=formed || code==56. || code==59. || code==156. || code==152. || code==34.;
    let work=select(select(0.,select(.72,.91,code==59.),cladding),.39+.23*rub,formed);
    a=scourAlloyAt(a,stockPoint,restNormal,chart,color,work*(1.-.88*polished),foot);
    a=scoreAlloyAt(a,stockPoint,restNormal,color,chart,scored,polished,foot);
    if formed && (code==160. || code==161.) {
        // These sheared blanks came off the same length of stock. The
        // rolling direction stays on the blank when a vane articulates.
        let bare=code==160.;
        let axis=vec3f(0.,0.,1.);
        let phase=stockPoint+color.yzx*.063;
        let gain=select(.22,.46,bare)*(.76+.24*rub)*(1.-.79*polished);
        a=brushAlloyAt(a,phase,restNormal,axis,.257,8.2,gain,foot);
    }
    // Exhaust bakes the oxide on the aft half of each compressor sleeve.
    // The mating lips stay bright where the fit rubs through the deposit.
    let aft=1.-smoothstep(-.375,-.105,rest.z);
    if abs(rest.x)>.86 && (cladding || code==123. || code==115.) {
        let land=1.-smoothstep(.69,.95,max(abs(chart.x),abs(chart.y)));
        let temper=aft*land*(1.-polished);
        a.base*=mix(vec3f(1.),vec3f(.79,.65,.52),temper);
        a.rough+=.039*temper;
    }
    // Inserts study, sign shot only (Lens[11].x bit 4): the name plate's
    // relief and finishes (plateFinish).
    if (u32(Lens[11].x)&4u)!=0u && abs(rest.z-1.049)<.16 && abs(abs(rest.x)-.35)<.09 && rest.y>.03 && rest.y<.26 {
        a=plateFinish(a,rest,restNormal,color,code);
    }
    a.normal=direction(a.normal,hinge,rest.z);
    if dot(hinge,hinge)>=.5 {
        // The hinge shear maps tangent vectors by its Jacobian. Only the
        // normal above uses the inverse transpose of that same shear.
        let axis = a.tangent+vec3f(a.tangent.z*bend(rest.z).y,0.,0.);
        a.tangent=raTangent(a.normal,swivel(axis,hinge));
    }
    return Finish(a,finish==GLAZE,shell || exterior || formed);
}

// Use the same heading, pitch and tangent triangle as sky-cockpit.wgsl.
// In the orbital frame nadir is -Y. x is the fraction of a broad lobe
// below the horizon, y the narrow airglow just above the tangent.
fn watchHorizon(ray:vec3f)->vec2f {
    let sky=Lens[29];
    let downrange=cos(sky.x)*ray.z-sin(sky.x)*ray.x;
    let radius=6371./(6371.+sky.w);
    let h=sin(sky.z)*downrange-cos(sky.z)*ray.y-sqrt(max(0.,1.-radius*radius));
    return vec2f(smoothstep(-.057,.068,h),1.-smoothstep(.004,.048,abs(h+.014)));
}

// Low energy tail of the lens PSF. Only uncovered directions can supply
// planetary light. Accumulate into the opaque frame in linear HDR, before
// the film shoulder, without filtering its normals, paint or lettering.
fn watchVeil(pixel:vec2f)->vec3f {
    var dir=vec2f(1.,0.);
    var energy=vec2f(0.);
    let centre=floor(pixel)+.5;
    for(var j=0;j<20;j++){
        let offset=round(dir*(1.5+4.5*f32(j%5)*.25));
        dir=mat2x2f(.309017,.951057,-.951057,.309017)*dir;
        if j%5==4 {dir=vec2f(-dir.y,dir.x);}
        let tap=clamp(centre+offset,vec2f(.5),dims-.5);
        if textureLoad(SceneDepth,vec2i(tap),0)>=1. {
            energy+=watchHorizon(normalize(boreRay(tap,0.)));
        }
    }
    return (vec3f(.006,.017,.034)*energy.x+vec3f(.006,.023,.014)*energy.y)/20.;
}
