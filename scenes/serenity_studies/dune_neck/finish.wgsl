// Dune Monolithic Neck study finish shader.
// Extends ../ship_look/finish.wgsl with isolated Dune Satin-Titanium / Matte-Ceramic
// PBR controls via Lens[18]:
//   Lens[15].xyz = (clutter_scale, brush_scale, rough_bias)
//   Lens[18].x   = dune_material (0 = stock Serenity, 1 = Dune satin-titanium / matte-ceramic)
//   Lens[18].w   = macro_panel_variation (e.g. 0.08 for +-8% slab-to-slab tonal variation)
struct Finish { metal:Alloy, glaze:bool, strip:bool }

fn duneSlabHash(rest:vec3f,color:vec3f)->vec4f {
    // Coarse architectural slab coordinates aligned to neck monolith bays (0.46, 0.835, 1.225, 1.58)
    // and coarse hull panels so variation is slab-scale, never noisy micro-clutter.
    let bayZ=select(floor(rest.z*2.3),select(10.,select(11.,12.,rest.z>1.225),rest.z>.835),rest.z>.44 && rest.z<1.60);
    let sideBin=select(0.,1.,rest.x>=0.)+select(0.,2.,abs(rest.x)>.12)+select(0.,4.,rest.y<.24);
    let colBin=floor(dot(color,vec3f(7.,11.,5.)));
    let cell=vec3i(i32(sideBin+floor(rest.x*2.1)),i32(floor(rest.y*2.6)+colBin),i32(bayZ));
    let seed=u32(cell.x*73856093)^u32(cell.y*19349663)^u32(cell.z*83492791);
    return lsHash(seed+vec4u(17u,131u,523u,997u));
}

fn paintFitting(rest:vec3f,restNormal:vec3f,hinge:vec2f,chart:vec2f,paint:vec3f,
                code:f32,kind:f32,access:f32,foot:AlloyFootprint)->Finish {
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
    let stockPoint=rest+vec3f(hinge,.41*hinge.x-.62*hinge.y);
    let formed=code>=160. && code<=163.;
    let shell = code>=152. && code<=156. && code!=155.;
    var a = formedAlloyAt(stockPoint,restNormal,color,finish,chart,polished,access,formed || shell,foot);
    if(code==157.){
        a.normal=restNormal;
        let axis = select(vec3f(0.,0.,1.),vec3f(1.,0.,0.),abs(restNormal.z)>.99999);
        a.tangent=normalize(axis-restNormal*dot(axis,restNormal));
        a.rough=.38;
        a.occlusion=access;
    }
    let exterior = code==56. || code==59. || code==34. || code==36. || code==115. || code==131.;
    if(code==115. && finish==MACHINED){
        let iron=(1.-smoothstep(.34,.57,color.g))*(1.-polished);
        a.base*=mix(vec3f(.85),vec3f(.31,.35,.37),iron);
        a.rough+=.078*iron;
    }
    if formed {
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
    if(code==150.){
        a.normal=normalize(mix(restNormal,a.normal,.13));
        a.tangent=normalize(a.tangent-dot(a.tangent,a.normal)*a.normal);
        a.base=mix(pow(color,vec3f(2.2)),a.base,.19);
        a.rough=.32+.19*a.rough;
    }else if(code==151.){
        a.base=mix(pow(color,vec3f(2.2)),a.base,.35);
        a.metal*=.64;
        a.rough=.19+.57*a.rough;
    }
    if(code==123.){
        a.normal=normalize(mix(restNormal,a.normal,.32));
        a.tangent=normalize(a.tangent-dot(a.tangent,a.normal)*a.normal);
        a.base*=mix(vec3f(.428,.442,.434),vec3f(.94),polished);
        a.rough=mix(.245,.15,polished)+.42*(a.rough-.25);
        a.aniso=.22;
    }
    let soft = finish==RUBBER || finish==LEATHER;
    let clutterScale = Lens[15].x;
    let brushScale = Lens[15].y;
    let roughBias = Lens[15].z;
    let duneMat = Lens[18].x;
    let panelVar = Lens[18].w;

    var scored: f32 = select(1.,0.,finish==MATTE || finish==GLAZE || soft);
    if(finish==BLACKENED || finish==NICKEL) { scored*=.56; }
    var damage: f32 = select(0.,.36,exterior);
    if(shell) { damage=.43; }
    let rub=smoothstep(.41,.97,max(abs(chart.x),abs(chart.y)));
    if(formed) {
        damage=select(.36,.57,code==161. || code==162.)*(.68+.32*rub);
        scored*=.36+.30*rub;
    }
    if(code==56.) { damage=.66; }
    if(code==59.) { damage=.83; }
    if(code==156.) { damage=.49+.29*rub; }
    a=miniatureFinish(a,rest,restNormal,color,chart,code,foot);
    a=wearCoatAt(a,stockPoint,restNormal,chart,damage*clutterScale*(1.-.83*polished),foot);
    let cladding=formed || code==56. || code==59. || code==156. || code==152. || code==34.;
    let work=select(select(0.,select(.72,.91,code==59.),cladding),.39+.23*rub,formed);
    a=scourAlloyAt(a,stockPoint,restNormal,chart,color,work*clutterScale*(1.-.88*polished),foot);
    a=scoreAlloyAt(a,stockPoint,restNormal,color,chart,scored*clutterScale,polished,foot);
    if formed && (code==160. || code==161.) {
        let bare=code==160.;
        let axis=vec3f(0.,0.,1.);
        let phase=stockPoint+color.yzx*.063;
        let gain=select(.22,.46,bare)*(.76+.24*rub)*(1.-.79*polished)*brushScale;
        a=brushAlloyAt(a,phase,restNormal,axis,.257,8.2,gain,foot);
    }
    if (formed || cladding) && roughBias!=0. {
        a.rough=clamp(a.rough+roughBias*(1.-polished),.12,.78);
    }

    // Dune Satin-Titanium / Matte-Ceramic PBR parameter (zeroed when duneMat == 0).
    if duneMat>0. {
        let isAccent = code==157. || code==154. || code==119. || code==148. || code==155. || finish==COPPER || finish==BRASS;
        let isSeam = code==124. || code==36. || code==93. || code==12. || code==22.;
        let isArmor = (formed || cladding || code==152. || code==153. || code==123. || code==115.) && !isAccent;
        if isSeam {
            // Deep matte obsidian/basalt shadow channels between monumental armor slabs.
            a.normal=normalize(mix(a.normal,restNormal,.75*duneMat));
            a.tangent=raTangent(a.normal,a.tangent);
            a.base=mix(a.base,vec3f(.016,.018,.021),duneMat*.85);
            a.metal=mix(a.metal,.14,duneMat);
            a.rough=mix(a.rough,.54,duneMat);
            a.aniso*=1.-.8*duneMat;
        } else if isArmor {
            // Calm architectural planes: damp fine micro-normal rattle so slabs read monumental.
            a.normal=normalize(mix(a.normal,restNormal,.74*duneMat));
            a.tangent=raTangent(a.normal,a.tangent);

            // Warm-gunmetal / basalt-titanium palette with subtle +-8% macro slab variation.
            let y=dot(a.base,vec3f(.2126,.7152,.0722));
            let desat=mix(a.base,vec3f(y),.72);
            let isCeramic = code==161. || code==59. || code==156. || code==162. || code==34.;
            let palette=select(
                mix(vec3f(.86,.88,.91),vec3f(1.04,.99,.92),smoothstep(.04,.24,y)),
                mix(vec3f(.96,.94,.89),vec3f(1.07,1.01,.91),smoothstep(.06,.30,y)),
                isCeramic
            );
            let slab=duneSlabHash(rest,color);
            let tonalVar=1.+panelVar*(2.*slab.x-1.);
            let roughVar=.022*(2.*slab.y-1.);
            // Calibrated basalt-titanium / warm-gunmetal linear reflectance.
            let targetBase=clamp(desat*palette*select(.94,.84,isCeramic)*tonalVar,vec3f(.032),vec3f(.34));
            a.base=mix(a.base,targetBase,duneMat);

            // Broad satin roughness band: 0.26..0.35 satin titanium, 0.34..0.44 matte ceramic.
            let rNorm=saturate((a.rough-.14)/.52);
            let satinRough=select(mix(.26,.35,rNorm),mix(.34,.44,rNorm),isCeramic)+roughVar;
            a.rough=mix(a.rough,clamp(satinRough,.26,.44),duneMat);
            let targetMetal=select(clamp(a.metal,.74,.88),mix(.16,.30,slab.z),isCeramic);
            a.metal=mix(a.metal,targetMetal,duneMat);
            a.aniso=mix(a.aniso,select(.16,.05,isCeramic),duneMat);

            // Crisp macro chamfer edge glints along architectural slab bevels.
            let edgeProx=smoothstep(.78,.97,max(abs(chart.x),abs(chart.y)));
            if edgeProx>0. {
                let g=edgeProx*duneMat;
                a.rough=mix(a.rough,.175,g*.82);
                a.metal=mix(a.metal,.92,g*.68);
                a.base*=1.+.16*g;
            }
        }
    }

    let aft=1.-smoothstep(-.375,-.105,rest.z);
    if abs(rest.x)>.86 && (cladding || code==123. || code==115.) {
        let land=1.-smoothstep(.69,.95,max(abs(chart.x),abs(chart.y)));
        let temper=aft*land*(1.-polished);
        a.base*=mix(vec3f(1.),vec3f(.79,.65,.52),temper);
        a.rough+=.039*temper;
    }
    a.normal=direction(a.normal,hinge,rest.z);
    if dot(hinge,hinge)>=.5 {
        let axis = a.tangent+vec3f(a.tangent.z*bend(rest.z).y,0.,0.);
        a.tangent=raTangent(a.normal,swivel(axis,hinge));
    }
    return Finish(a,finish==GLAZE,shell || exterior || formed);
}
