struct Finish { pigment:vec3f, normal:vec3f, rough:f32, }
// Grassland's large clay plates and the finer leather beneath them.
// All noise is evaluated on the moving rest chart, in giant-scale metres.
// Return height, cavity visibility, surviving silt and dermis tint together.
fn hideLayer(x:vec3f,fp:f32,response:vec2f)->vec4f {
    let fold=response.x;
    let g=grain3(x*3.09);
    let medium=1.-smoothstep(.012,.039,fp);
    let fine=1.-smoothstep(.0033,.013,fp);
    let grit=mix(.5,grain3(x*59.7),fine);
    let pore=mix(.5,grain3(x*129.3),1.-smoothstep(.0016,.007,fp));
    let drift=vec3f(g,grain3(x*3.73+3.1),grain3(x*4.49-4.6))-.5;
    let bend=grain3(x*15.8)-.5;
    let q=x+.067*drift+.0127*bend+.0047*(grit-.5);
    // Stretch the plates across the ankle. Scaling absolute position
    // would shear the pattern around the leg as the gait changes.
    let nearPad=1.-smoothstep(1.16,1.932,x.y);
    var s=vec3f(0.);
    if nearPad<1. {s=cells((q+.023*drift+.0036*pore)*vec3f(21.4,31.6,23.1));}
    if nearPad>0. {
        let ankleSkin=cells((q+.008*drift+.0029*pore)*vec3f(26.5,42.1,23.1));
        s=mix(s,ankleSkin,nearPad);
    }
    let c=cells((q+.006*grit)*vec3f(7.64,8.82,7.16));
    let leg=1.-smoothstep(1.211,2.53,x.y);
    let ankleMask=1.-smoothstep(.24,.596,abs(x.y-.732));
    let face=1.-smoothstep(-4.83,-3.72,x.x);
    let eye=x.xy-vec2f(-4.74,3.75);
    let orbit=length(eye*vec2f(.78,1.));
    let cheek=(1.-smoothstep(.165,.946,orbit))*smoothstep(.37,.86,abs(x.z));
    let split=mix(.242,1.-smoothstep(.012,.175,s.x),1.-smoothstep(.006,.023,fp));
    let deposit=mudBank(x);
    let dry=.407*grain3(x*1.32)+.238*g+.139*grain3(x*8.6)+.084*grit+.132*c.z;
    let bridge=1.-smoothstep(.27,.911,length(x.xy-vec2f(-5.916,3.79)));
    let high=smoothstep(3.49,4.88,x.y);
    let bias=.074*deposit.y+.039*deposit.x+.093*(grain3(x*.667)-.52)-.059*leg
        +.096*bridge+.043*face*high+.057*face*deposit.y;
    let mud=smoothstep(.622,.706,dry+bias)*(1.-.905*cheek);
    let flake=mud*mudCoverage(1.,c.x,grit,fp/3.);
    let radial=orbit+.07*drift.x+.021*bend+.031*sin(8.1*eye.x+5.4*eye.y);
    let ankle=x.y+.066*sin(5.14*x.x+3.72*x.z)+.069*drift.y;
    let shin=1.-smoothstep(.012,.443,abs(sin(31.*ankle+2.4*g+.73*bend)));
    let orbital=1.-smoothstep(0.,.455,abs(sin(44.7*radial+4.*g)));
    let wrinkle=leg*shin*(.547+.364*fold+.309*grit+.287*ankleMask)+cheek*orbital*(.31+.69*smoothstep(.23,.78,g));
    let grain=grain3(q*vec3f(3.48,18.7,8.66));
    let furrow=(1.-smoothstep(0.,.106,abs(grain-.49)))*(.205+.62*leg+.46*face+.46*fold);
    let fissure=1.-smoothstep(.0,.134,abs(grain3(q*vec3f(12.7,2.34,7.31))-.49));
    let pattern=smoothstep(.229,.737,g+.287*(grit-.5)+.136*bend);
    let crack=split*mix(.227+.709*pattern,.402+.44*pattern+.074*grit,ankleMask)*(1.-.619*cheek);
    let leather=.0091*g+.0098*bend+.0045*grit+.0024*pore-.00413*crack
        -.00462*s.y*medium-.00522*wrinkle-.00426*furrow-.0026*fissure*(leg+.414*face);

    let height=leather*response.y*(1.-.49*cheek)+flake*(.0068+.0058*c.z-.004*c.y);
    let light=1.-.395*crack-.289*medium*wrinkle-.203*medium*furrow-.337*mud*(1.-flake);
    return vec4f(height,clamp(light,.24,1.),flake,mix(.5,s.z,medium));
}

fn hideFinish(p:vec3f,n:vec3f,fp:f32,ao:f32,rich:f32)->Finish {
    let t=skin_tangent(n,vec3f(1,0,0));
    let b=cross(n,t);
    let e=clamp(.71*fp,.00196,.047);
    let x=hideChart(p);
    let xt=hideChart(p+e*t);
    let xb=hideChart(p+e*b);
    let strain=skin_deformation_strain(x,xt,xb,e);
    let leg=1.-smoothstep(.984,2.089,x.y);
    let natural=dermalResponse(strain,.343*leg);
    let response=vec2f(natural.x,mix(natural.y,1.04,.61*leg));
    let layer=hideLayer(x,fp,response);
    let dx=hideLayer(xt,fp,response).x-layer.x;
    let dy=hideLayer(xb,fp,response).x-layer.x;
    let resolve=1.-smoothstep(.017,.071,fp);
    let slope=.605*rich*resolve*(t*dx+b*dy)/e;
    let detail=normalize(n-slope/max(1.,length(slope)/1.29));
    let lay=grain3(1.39*x);
    let broken=grain3(6.11*x);
    let earthGrain=.481*lay+.316*broken
        +.203*mix(.5,grain3(22.7*x),1.-smoothstep(.009,.035,fp));
    let eye=1.-smoothstep(.123,.707,length(x.xy-vec2f(-4.74,3.75)));
    let nose=1.-smoothstep(.24,.828,length(x.xy-vec2f(-6.16,3.036)));
    let lip=1.-smoothstep(.39,1.17,length(x.xy-vec2f(-5.96,3.04)));
    let shin=(1.-smoothstep(2.38,3.17,x.y))*(1.-smoothstep(.94,1.69,min(abs(x.x+1.45),abs(x.x-4.23))));
    let coat={{HIDE_COLOUR}}(vec3f(lay,broken,earthGrain),layer.zw,vec4f(leg,eye,lip,shin),morning());
    var col=coat.rgb;
    var rub=0.;
    if inspectionMode()<3.5 {
        let nearest=harness(p,0.);
        // The banks at the roots of the hooks are part of the skin.
        rub=select(0.,1.-smoothstep(.008,.129,nearest.x),nearest.y>0.);
        if carriesRider && p.x< -3. && p.y>3.8 {
            let skull=headFrame(p,headPitch());
            let side=select(-1.,1.,skull.z>0.);
            let pressure={{WEAR}}(skull,side,wirePull(side));
            let scuff=saturate(pressure*(1.12-.27*earthGrain));
            col=mix(col,col*vec3f(.63,.316,.227),scuff);
            rub=max(rub,scuff);
        }
    }
    // The nostril and eye rim are polished. Silt on the neighbouring
    // cheek keeps its broad dry lobe under the same light.
    let ear=smoothstep(4.934,5.496,x.y)*smoothstep(.962,1.375,abs(x.z))
        *(1.-smoothstep(.154,.756,abs(x.x+3.253)));
    col=mix(col,vec3f(.074,.043,.032)*(.77+.463*earthGrain),ear*.74);
    let wet=saturate(.404*eye+.612*nose+.32*rub);
    let damp=(1.-smoothstep(.061,.47,x.y+.155*(earthGrain-.5)))*leg;
    col*=1.-coat.w*wet-.209*damp;
    col*=clamp(1.-.847*rich*(1.-layer.y),.231,1.);
    let rough=clamp(.708+.119*layer.z+.066*(.5-earthGrain)-.253*wet-.17*damp,.404,.944);
    let variance=.057*(1.-resolve*resolve)+.024*smoothstep(.003,.017,fp);
    return Finish(col,detail,pow(min(1.,rough*rough*rough*rough+variance),.25));
}

// The ray cone cuts an ellipse out of the plain. XZ carries its long
// extension and Y the perpendicular pitch, in metres per camera sample.
// The resulting vector length is pitch / abs(ray.y).
fn soilFootprint(p:vec3f)->vec3f {
    let v=p-localEye();
    let t=max(.001,length(v));
    let pitch=2.*t*length(frame.inv_view_proj[1].xyz)
             /(f32(frame.size.y)*sqrt(f32(clamp(rayCount(),1,4))));
    return pitch*vec3f(v.x,max(.006*t,abs(v.y)),v.z)/max(.006*t,abs(v.y));
}
fn soilGrain(p:vec3f,hz:f32,fp:vec3f)->f32 {
    // Two lattice cells per cycle. Four equal strata along the long
    // axis buy two octaves before the final fade to the mean.
    if fp.y==0. {return grain3(p*hz);}
    let keep={{KEEP}}(.5*hz,length(fp*vec3f(.25,1,.25)));
    if keep<.0001 {return .5;}
    let q=p*hz;
    let axis=fp*vec3f(hz,0,hz);
    if length(axis)<.349 {return mix(.5,grain3(q),keep);}
    let sum=grain3(q-.375*axis)+grain3(q-.125*axis)+grain3(q+.125*axis)+grain3(q+.375*axis);
    return mix(.5,.25*sum,keep);
}
fn earth(local:vec3f,fp:vec3f)->vec3f {
    let p=local+travel();
    let stretch=vec3f(.68,1.,1.72);
    let q=p*stretch;
    let scour=soilGrain(q+1.6154*soilGrain(q,1.41,fp*stretch),.39,fp*stretch);
    let fleck=soilGrain(p,5.7,fp);
    let crust=smoothstep(.36,.65,scour+.29*(fleck-.5));
    let soil=mix(vec3f(.186,.101,.056),vec3f(.294,.195,.112),crust);
    let rust=mix(vec3f(.172,.068,.028),vec3f(.316,.144,.051),crust);
    let grit=soilGrain(p,19.,fp);
    let near=1.-smoothstep(14.,38.,length(local-localEye()));
    let pale=soil*(.81+.38*fleck+near*(grit-.5)*.346)
        +near*smoothstep(.68,.87,grit)*crust*vec3f(.102,.073,.042);
    let warm=rust*(.74+.5*fleck+near*(grit-.5)*.48)
        +near*smoothstep(.68,.87,grit)*crust*vec3f(.17,.092,.033);
    return mix(pale,warm,morning());
}

// Height, cavity and albedo variation of the nail. Direction of growth
// comes from the tilted front wall in Grassland. Do not use world Y here.
fn nailLayer(x:vec3f,fp:f32)->vec3f {
    let g=grain3(x*3.09);
    let grit=grain3(x*61.38);
    let fg=grain3(x*137.13)*(1.-smoothstep(.0017,.008,fp));
    let q=vec3f(x.x+.286*x.y,.077*x.y,x.z);
    let base=grain3(q*34.71);
    let fibre=grain3(q*112.67);
    let axis=x.z+.552*x.x+.0074*(grit-.5)+.02*(g-.5);
    let rib=grain3(vec3f(axis*46.31,1.286*x.y,1.2));
    let split=smoothstep(.707,.834,rib)*smoothstep(.282,.511,grain3(q*7.9));
    let line=grain3(vec3f(axis*137.26,x.y*5.429,11.));
    let bands=keratinBands(x.y,x.z,grit-.5,fp);
    let height=.00462*base+.00446*line-.00841*split+.00296*grit+.00139*fg+bands.x;
    return vec3f(height,1.-.873*split,.235*base+.153*fibre+.376*line+.207*grit+.08*bands.y);
}

fn tackFinish(p:vec3f,n:vec3f,id:u32,fp:f32)->Finish {
    let palette=array(vec3f(.25),vec3f(.611,.488,.323),vec3f(.056,.014,.003),
        vec3f(.18,.135,.093),vec3f(.073,.023,.011),vec3f(.016,.038,.116),
        vec3f(.613,.283,.064),vec3f(.208,.047,.016),vec3f(.403,.219,.101),
        vec3f(.271,.074,.022),vec3f(.73,.451,.18),vec3f(.103,.032,.011),
        vec3f(.483,.255,.102),vec3f(.616,.369,.172),vec3f(.026,.018,.015),
        vec3f(.913,.623,.267),vec3f(.141,.119,.095),vec3f(.038,.388,.325),
        vec3f(.745,.554,.324),vec3f(.546,.068,.029));
    var col=palette[id];
    let band=1.-smoothstep(.007,.03,fp);
    let grain=grain3(8.*p);
    let fine=grain3(33.*p);
    var rough=.68;
    var normal=n;
    switch id {
        case 1u: {
            // Project the grain down the shaft. A varying boundary lets
            // the rough horn boss grow out of the skin without a hard band.
            let horn=headFrame(p,headPitch());
            let front=horn.x < -5.61;
            let root=select(vec3f(-5.04,4.34,0),vec3f(-5.91,3.96,0),front);
            let q=horn-root;
            let h=saturate(q.y/select(1.114,2.221,front));
            let t=(sqrt(.7569+.52*h)-.87)/.26;
            let reach=select(secondHorn(),controls().w,front);
            let dx=q.x+t*(reach+hornBend(reach,select(1.114,2.221,front)).x*(1.-t));
            // Wrap the fibres without an atan discontinuity on the front.
            let around=normalize(vec2f(dx+.000001,q.z))*(1.+.013*(grain-.5));
            let fibre=grain3(vec3f(around*14.16,q.y*2.163));
            let stripe=grain3(vec3f(around*24.71,q.y*1.22));
            let split=smoothstep(.764,.883,stripe)*smoothstep(.313,.623,grain3(q*7.1));
            let stria=grain3(vec3f(around*54.1,q.y*5.02));
            let rootWear=1.-smoothstep(.081,.293,t+.158*(grain-.5)+.045*(fine-.5));
            let tint=mix(vec3f(.241,.196,.153),vec3f(.595,.487,.34),smoothstep(.05,.81,t));
            col=mix(tint,vec3f(.162,.151,.136),rootWear);
            let cut=grain3(q*vec3f(86.,6.03,86.));
            col*=.625+.313*fibre+.229*grain+band*(.372*(stria-.5)+.191*(cut-.5)-.649*split);
            let crossGrain=vec3f(-around.y,0,around.x);
            normal=normalize(n+band*(.316*(stria-.5)+.219*(cut-.5))*crossGrain);
            rough=.448+.189*(1.-fibre)+.113*rootWear;
        }
        case 2u: {
            let ring=length(headFrame(p,headPitch()).xy-vec2f(-4.74,3.75));
            col*=.084+.78*smoothstep(.056,.134,ring);
            rough=.17;
        }
        case 3u: {
            let x=hideChart(p);
            let t=skin_tangent(n,vec3f(0,0,1));
            let b=cross(n,t);
            let e=clamp(.623*fp,.0021,.037);
            let m=nailLayer(x,fp);
            let dx=nailLayer(hideChart(p+e*t),fp).x-m.x;
            let dy=nailLayer(hideChart(p+e*b),fp).x-m.x;
            let earthGrain=.427*grain3(1.39*x)+.284*grain3(6.*x)+.289*grain3(26.*x);
            // The toe rubs against the ground. Only the raised fibres polish.
            // Use the planted chart so the shine stays on the tip in flight.
            let edge=1.-smoothstep(.036,.238,x.y+.094*(earthGrain-.5));
            let polish=(.39+.61*edge)*m.y*m.y*(.768+.318*m.z);
            normal=normalize(n-(.493-.119*polish)*band*(t*dx+b*dy)/e);
            col=vec3f(.086,.073,.062)*(.164+1.061*m.z+.423*earthGrain+.231*grain3(52.*x));
            col*=m.y*(.549+.451*smoothstep(.024,.145,x.y));
            rough=.667+.134*(1.-m.y)+.069*(1.-m.z)-.192*polish;
        }
        case 14u: {
            let tuft=grain3(p*vec3f(63.,4.2,47.)+.71*grain);
            col*=.538+.821*tuft+.331*fine;
            normal=normalize(n+band*.191*vec3f(tuft-.5,0,fine-.5));
            rough=.798;
        }
        case 4u,7u: {
            let fibres=grain3(vec3f(p.x*19.,p.y*3.,p.z*15.));
            col*=.52+.63*fibres+.33*grain;
            rough=.51+.22*grain;
        }
        case 5u: {
            let weave=sin(242.*p.x)*sin(224.*(p.y-p.z));
            col*=.84+.34*grain+.16*weave*band;
            rough=.91;
        }
        case 8u: {col=earth(p,soilFootprint(p))*.46; rough=.94;}
        case 9u,10u,11u: {
            let locks=grain3(vec3f(p.x*57.+6.*sin(p.y*3.),p.y*4.,p.z*48.));
            col*=.42+.31*grain+mix(.43,.92*locks,band);
            normal=normalize(n+vec3f((locks-.5)*.58,0,(fine-.5)*.28)*band);
            rough=.87;
        }
        case 15u,16u: {
            let hammer=grain3(39.*headFrame(p,headPitch()));
            let dark=id==16u;
            let oxide=1.-smoothstep(.21,.43,grain+.16*(hammer-.5));
            col*=.87+.12*grain+.057*fine;
            col=mix(col,vec3f(.067,.103,.076),oxide*select(.69,.15,dark));
            normal=normalize(n+band*vec3f(.066*(fine-.5),.038*(grain-.5),.075*(hammer-.5)));
            rough=select(.246,.416,dark)+.076*oxide+.116*hammer+.054*(1.-band);
        }
        case 17u,18u,19u: {
            col*=.673+.32*grain+.18*fine;
            rough=select(.291,.497,id==18u)+.094*grain;
        }
        default: {col*=.69+.37*grain+.23*fine; rough=.72;}
    }
    return Finish(col,normal,rough);
}

fn gritHeight(x:vec3f,fp:vec3f)->f32 {
    let stretch=vec3f(1.,1.,1.42);
    let q=x*stretch;
    let w=fp*stretch;
    let stone=soilGrain(q,13.4,w);
    return .028*soilGrain(q,2.53,w)+.018*soilGrain(q,8.7,w)+.028*stone*stone*stone+
           .009*soilGrain(q,28.,w)+.004*soilGrain(q,71.22,w);
}

// Grassland's shallow dirt intersection, anchored to the moving camera's
// world plane. The five terms in gritHeight sum to at most 87 mm. Search
// from the eye side, then refine only the first crest that hides the plain.
fn soilPoint(plane:vec3f,ray:vec3f,amount:f32,fp:vec3f)->vec3f {
    let slope=ray.xz/max(.048,-ray.y);
    var top=.056;
    for(var i=1;i<=20;i++){
        let bottom=.056-.087*f32(i)/20.;
        let uv=plane.xz-slope*(amount*bottom);
        if bottom<gritHeight(vec3f(uv.x,0.,uv.y),fp)-.031 {
            var lo=bottom;
            for(var j=0;j<4;j++){
                let h=.5*(lo+top);
                let mid=plane.xz-slope*(amount*h);
                if h<gritHeight(vec3f(mid.x,0.,mid.y),fp)-.031 {lo=h;} else {top=h;}
            }
            let p=plane.xz-slope*(amount*lo);
            return vec3f(p.x,0.,p.y);
        }
        top=bottom;
    }
    return plane;
}

fn grassland(rd:vec3f)->vec3f {
    // The soft, low-frequency background stays put during the orbit.
    let q=rd*10.51+vec3f(.3,3.12,.87);
    let shrub=.58*grain3(q)+.293*grain3(q*3.1)+.127*grain3(q*8.77);
    let green=mix(vec3f(.031,.046,.021),vec3f(.277,.252,.128),smoothstep(.265,.721,shrub));
    let bank=mix(vec3f(.224,.158,.082),vec3f(.578,.428,.219),grain3(q*vec3f(2.,5.,1.)));
    let haze=vec3f(.711,.649,.527);
    let sky=mix(haze,vec3f(.398,.576,.789),smoothstep(.061,.337,rd.y));
    let edge=rd.y-.213*(grain3(q*.39)-.5)-.109*(shrub-.5);
    let far=mix(.956*green+.051*haze,sky,smoothstep(.073,.197,edge));
    return mix(bank,far,smoothstep(-.14,-.054,rd.y+.041*(shrub-.5)));
}

// Marching bounds are conservative step limits, not distances to matter.
// Sampling them as ground occlusion draws a second ring beyond the berm.
fn groundContact(p:vec3f)->vec2f {
    let fore=p.x<1.4;
    let j=legPose(fore,legPhase(p,fore),p.z>0.);
    let d=vec2f(p.x+.101,abs(p.z))-j.heel.xz;
    let foot=length(d*vec2f(.873,1.))-.545;
    var occ=mix(.42,1.,smoothstep(0.,.79,foot+.78*j.lift));
    occ*=rankGroundLight(p);
    // Fold the heel lift into the local gap once per camera ray.
    return vec2f(foot+.73*j.lift,occ);
}

fn soilRadiance(p:vec3f,sun:f32,key:f32,gap:f32,fp:vec3f)->vec3f {
    var occ=1.;
    var ground=vec3f(p.x,0,p.z);
    let distanceToEye=length(p-localEye());
    let fade=1.-smoothstep(3.2,20.5,distanceToEye);
    var base=earth(ground,fp);
    var turn=1.;
    if fade>0. {
        let ray=normalize(ground-localEye());
        let relief=(1.-smoothstep(4.76,9.67,distanceToEye))*smoothstep(.062,.261,-ray.y);
        var pos=ground+travel();
        if relief>0. {
            pos=soilPoint(pos,ray,relief,fp);
            ground=pos-travel();
            base=earth(ground,fp);
        }
        let eps=vec3f(.006+.023*(1.-fade)-.0026*relief,0,0);
        let height=gritHeight(pos,fp);
        let steep=mix(.763,.519,relief);
        let slope=normalize(vec3f(height-gritHeight(pos+eps,fp),eps.x*steep,height-gritHeight(pos+eps.zyx,fp)));
        let l=localDir(normalize(frame.sun.xyz));
        turn=mix(1.,saturate(dot(l,slope))/max(.3,l.y),fade*.795);
        let grit=soilGrain(pos,61.,fp);
        base*=1.+fade*(.61*(grit-.5)+3.7*(height-.031));
        if relief>0. {
            // Let a clod catch light on its leading face and occlude the
            // next one. The penumbra grows with the distance to the blocker.
            let a=height+.027*l.y-gritHeight(pos+.027*vec3f(l.x,0.,l.z),fp);
            let b=height+.062*l.y-gritHeight(pos+.062*vec3f(l.x,0.,l.z),fp);
            let shade=smoothstep(-.009,.013,min(a,.65*b));
            turn*=mix(1.,.09+.91*shade,relief);
            let gravel=cells(pos*vec3f(8.87,1.,8.87)+vec3f(0,.47,0));
            let pebbles=smoothstep(.51,.816,gravel.z)*(1.-smoothstep(.156,.372,gravel.y));
            let dust=.43*soilGrain(pos,.94,fp)+.31*soilGrain(pos,5.28,fp)+.26*soilGrain(pos,27.74,fp);
            let hard=mix(vec3f(.147,.094,.054),vec3f(.417,.303,.187),smoothstep(.177,.742,dust));
            let earthTone=mix(hard,vec3f(.158,.105,.066),pebbles);
            base=mix(base,earthTone*(.629+.748*grit)*(.52+.48*slope.y),.817*relief);
            occ*=mix(1.,.206+.794*smoothstep(-.021,.23,gap),.782*relief);
        }
    }
    if inspectionMode()>4.5 {
        let sand=soilGrain(ground+travel(),3.28,fp);
        let pale=mix(vec3f(.198,.143,.093),vec3f(.383,.314,.217),sand);
        base=mix(base,pale,.317*fade);
        base=mix(base,vec3f(.321,.265,.172),.841*(1.-fade));
    }
    return base*(vec3f(.21,.265,.39)+vec3f(1.63,1.34,1.04)*sun*key*turn)*occ;
}

// Average shaded grains, not heights. A slope can face away from the
// sun while its neighbour catches the light. Filtering the height first
// loses both the glint and its energy. Keep the close relief march on
// its own footprint. Beyond it no additional scene traces are needed.
fn earthLight(p:vec3f,sun:f32,key:f32,uv:vec2f)->vec3f {
    let contact=groundContact(p);
    let v=p-localEye();
    let span=length(v);
    if span<=9.67 || abs(v.y)>.49*span || abs(v.y)<.001 {
        return contact.y*soilRadiance(p,sun,key,contact.x,soilFootprint(p));
    }
    // uv is in screen heights, positive up. The raster pattern is down.
    let size=vec2f(frame.size.xy);
    let raster=uv*vec2f(size.y,-size.y)+.5*size;
    let phase=fract(raster)-.5;
    let rays=u32(clamp(rayCount(),1,4));
    let dx=localDir(frame.inv_view_proj[0].xyz)*(2./size.x);
    let dy=localDir(frame.inv_view_proj[1].xyz)*(-2./size.y);
    let depth=abs(dot(v,normalize(cross(dx,dy))));
    var sum=vec3f(0.);
    for(var i=0u;i<4u;i++) {
        let delta={{SOIL_OFFSET}}(phase.y,rays,i)-phase;
        let shift=depth*(delta.x*dx+delta.y*dy);
        // Intersect the shifted ray with y=0. The denominator accounts
        // for perspective across the pixel at the far edge of the plain.
        let slope=shift.y/v.y;
        let point=p+(shift-slope*v)/max(.2,1.+slope);
        sum+=soilRadiance(point,sun,key,contact.x,vec3f(0.));
    }
    return contact.y*.25*sum;
}
fn rhinoSurface(p:vec3f,rd:vec3f,baseNormal:vec3f,l:vec3f,id:f32,pitch:f32,ao:f32,sun:f32)->vec3f {
    return litRhino(p,rd,baseNormal,l,id,pitch,ao,sun,vec4f(0.));
}
fn litRhino(p:vec3f,rd:vec3f,baseNormal:vec3f,l:vec3f,id:f32,pitch:f32,ao:f32,sun:f32,nearLight:vec4f)->vec3f {
    let mode=inspectionMode();
    if mode>.5 && mode<3.5 {return inspectRelief(p,baseNormal,l,mode);}
    let cfg=lightSettings();
    let fp=pitch/max(.37,abs(dot(baseNormal,rd)));
    var m:Finish;
    if id==0. {m=hideFinish(p,baseNormal,fp,ao,cfg.w);}
    else {m=tackFinish(p,baseNormal,u32(id),fp);}
    if mode>8.5 {
        return vec3f(select(0.,hideLayer(hideChart(p),fp,vec2f(0,1)).z,id==0.));
    }
    if mode>7.5 {return vec3f(m.rough);}
    if mode>6.5 {return m.normal*.5+.5;}
    if mode>5.5 {return m.pigment;}
    let n=m.normal;
    let v=-rd;
    let h=normalize(v+l+vec3f(0,.000001,0));
    let nl=saturate(dot(n,l));
    let nv=saturate(dot(n,v));
    let nh=saturate(dot(n,h));
    let fibreAxis=skin_tangent(baseNormal,vec3f(.18,1.,.07));
    let anisotropy=select(.045,.19,id==4. || (id>=9. && id<=12.));
    let r2=m.rough*m.rough*(1.+anisotropy*(2.*abs(dot(fibreAxis,h))-1.));
    let a2=r2*r2;
    let denom=nh*nh*(a2-1.)+1.;
    let d=a2/(denom*denom+.00001);
    let k=.5*r2;
    let visibility=.25/max(.002,mix(nv,1.,k)*mix(nl,1.,k));
    let fresnel=.035+.965*pow(1.-saturate(dot(v,h)),5.);
    // Keep the damp muzzle and eye glint. Dry ridges scatter into
    // the surrounding hide, particularly under the saddle.
    let scatter=select(0.,nearLight.w*smoothstep(.51,.73,m.rough),id==0.);
    let spec=min(2.8,d*visibility*fresnel)*(1.-.52*scatter);
    let key=mix(vec3f(3.476,2.869,2.288),vec3f(3.94,2.82,1.88),morning())*cfg.x*nl*sun;
    let studio=mix(vec3f(.431,.246,.142),vec3f(.331,.485,.746),.5+.5*n.y);
    let desert=mix(vec3f(.32,.142,.089),vec3f(.212,.412,.818),.5+.5*n.y);
    let ambient=mix(mix(studio,desert,morning())*ao,nearLight.rgb,nearLight.w);
    if id==15. || id==16. {
        // Conductors use tinted normal-incidence reflectance. Integrate
        // a broad sky and soil return so the band catches the horizon
        // even when the direct key falls on the far side of the horn.
        let f0=m.pigment;
        let metal=mix(f0,vec3f(1),pow(1.-saturate(dot(v,h)),5.));
        let r=reflect(rd,n);
        let horizon=smoothstep(-m.rough*.78,m.rough*.78,r.y);
        let dome=mix(vec3f(.152,.066,.022),vec3f(.93,.864,.75),horizon);
        let reflection=mix(f0,vec3f(1.),pow(1.-nv,5.));
        return min(vec3f(7.),d*visibility*metal)*key+dome*ao*reflection*(1.-.45*m.rough);
    }
    let rim=pow(1.-nv,3.)*saturate(dot(n,vec3f(.45,.73,-.31))+.26);
    let sheen=select(mix(.141,.19,morning()),.65,id>=9. && id<=11.);
    var color=m.pigment*(ambient+(1.-fresnel)*key)+spec*key;
    color+=cfg.y*rim*ao*(1.-.74*scatter)*(vec3f(1.32,.99,.61)*sheen+1.13*m.pigment);
    if id==2. {
        // A compact high window in the corneal reflection leaves the pupil dark.
        let skyRay=reflect(rd,n);
        let high=normalize(vec3f(-.46,.57,sign(p.z)*.74));
        let shine=pow(saturate(dot(skyRay,high)),115.);
        color+=vec3f(.69,.83,1.)*(.009+1.84*shine+.13*pow(saturate(skyRay.y),5.));
    }
    // Blend the thin runout into the same lit soil as the surrounding plain.
    if id==8. {
        let shade=mappedSun(vec3f(p.x,0,p.z),vec3f(0,1,0),9.);
        let contact=groundContact(p);
        let ground=contact.y*soilRadiance(p,shade,cfg.x,contact.x,soilFootprint(p));
        color=mix(ground,color,smoothstep(.0,.075,p.y));
    }
    return {{AIR_FN}}(color,localEye(),rd,l,length(localEye()-p),cfg);
}
fn background(ro:vec3f,rd:vec3f,l:vec3f,uv:vec2f)->vec3f {
    let cfg=lightSettings();
    let mode=inspectionMode();
    if (mode>.5 && mode<3.5) || mode>5.5 {return vec3f(.018,.025,.041);}
    if mode>3.5 && mode<4.5 {
        let t=ro.y/max(.0001,-rd.y);
        let floor=1.-smoothstep(16.,31.,t);
        let horizon=vec3f(.103,.127,.163)+.048*rd.y;
        if floor==0. {return horizon;}
        let q=ro+rd*t;
        let shade=mappedSun(q,vec3f(0,1,0),4.);
        return mix(horizon,vec3f(.126,.147,.178)*(.47+.53*shade),floor);
    }
    var air={{SKY_FN}}(rd,l,cfg.z);
    if mode>4.5 {air=grassland(rd);}
    let t=select(80.,min(80.,ro.y/max(.00001,-rd.y)),rd.y<0.);
    var col=air;
    if t<80. {
        let p=ro+rd*t;
        let sun=mappedSun(p,vec3f(0,1,0),9.);
        let fade=select(smoothstep(28.,80.,t),smoothstep(11.,38.,t),mode>4.5);
        col=mix(earthLight(p,sun,cfg.x,uv),air,fade);
    }
    return {{AIR_FN}}(col,ro,rd,l,t,cfg);
}

// Sample the same posed field twice so the hit tolerance cancels. Keep
// tack and infantry in both fields so their edges do not register as relief.
fn inspectRelief(p:vec3f,n:vec3f,l:vec3f,mode:f32)->vec3f {
    let light=.45+.55*saturate(dot(n,l));
    let slate=vec3f(.18,.20,.24);
    let center=dist(p);
    if mode>2.5 {
        let simpleBody=bodyField(p,0.);
        let gear=harness(p,simpleBody.x);
        var base=addPart(simpleBody,gear.x,gear.y);
        if controls().y>.5 {base=marcher(p,base);}
        let delta=(base.x-center)/.045;
        return light*mix(slate,select(vec3f(.024,.64,1.),vec3f(1.4,.49,.036),delta>0.),saturate(abs(delta)));
    }
    // Tangent Hessian of the implicit field divided by its gradient length.
    let a=skin_tangent(n,vec3f(0,1,0));
    let b=cross(n,a);
    let e=.034;
    let grad=max(.001,(dist(p+e*n)-dist(p-e*n))/(2.*e));
    let scale=1./(e*e*grad);
    let aa=(dist(p+e*a)+dist(p-e*a)-2.*center)*scale;
    let bb=(dist(p+e*b)+dist(p-e*b)-2.*center)*scale;
    let ab=(dist(p+e*(a+b))+dist(p-e*(a+b))-2.*center)*.5*scale-.5*(aa+bb);
    let mean=.5*(aa+bb);
    if mode<1.5 {
        return light*mix(slate,select(vec3f(.024,.56,.89),vec3f(1.35,.46,.071),mean>0.),abs(tanh(mean*.26)));
    }
    let diff=.5*(aa-bb);
    let disc=length(vec2f(diff,ab));
    if disc<.0001 {return slate*light;}
    let theta=.5*atan2(ab,diff);
    let d1=worldDir(a*cos(theta)+b*sin(theta));
    return light*mix(slate,.038+abs(d1),smoothstep(.03,.52,disc));
}

{{COAT}}
fn surface(p:vec3f,rd:vec3f,n:vec3f,l:vec3f,id:f32,pitch:f32,ao:f32,sun:f32)->vec3f {
    if inspectionMode()>4.5 {return rhinoSurface(p,rd,n,l,id,pitch,ao,sun);}
    if inspectionMode()>3.5 {
        let fill=mix(vec3f(.091,.075,.069),vec3f(.231,.272,.337),.5+.5*n.y);
        let key=vec3f(.71,.662,.598)*saturate(dot(l,n))*sun;
        let edge=pow(1.-saturate(dot(n,-rd)),3.)*smoothstep(-.24,.64,n.y);
        return (fill*ao+key+.17*edge)*select(1.,.29,id==8.);
    }
    return {{FINISH_FN}}(p,rd,n,l,id,pitch,ao,sun);
}
