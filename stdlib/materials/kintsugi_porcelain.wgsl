// Requires noise/value3.wgsl. The caller supplies anatomical charts and a
// ray footprint in the same units, so outlines dissolve before broad washes.
fn brushCurl(p:vec2f,aa:f32)->f32 {
    let r=length(p);
    let a=atan2(p.y,p.x+.000001);
    let phase=fract(r*1.73-a*.159155+.15);
    let line=abs(phase-.5);
    let w=.092+.112*smoothstep(.16,.82,r);
    return (1.-smoothstep(w,w+aa*1.8,line))*(1.-smoothstep(.77,.95+aa,r));
}
fn f_scroll(uv:vec2f,foot:f32)->f32 {
    let aa=clamp(foot*.64,.012,.22);
    let u=uv.x+.08*sin(5.*uv.y);
    let q=vec2f(fract(u+.5)-.5,uv.y-.084*sin(6.283185*u));
    let large=brushCurl((q-vec2f(-.083,.018))/.345,aa/.345);
    let bud=brushCurl((q-vec2f(.258,.142))*vec2f(-5.8,5.8),aa*5.8);
    let wave=abs(q.y+.235+.045*cos(6.283185*u));
    let line=1.-smoothstep(.021,.022+aa,abs(wave-.065));
    let wash=(1.-smoothstep(.009,.07+aa,wave))*.72;
    return max(max(large,bud),max(wash,line));
}

// A single brush mark with an unpainted spiral inside a pool of cobalt.
// Filter both edges of the ivory cut, fading it to its mean when unresolved.
fn cloudHead(p:vec2f,aa:f32)->f32 {
    let r=length(p);
    let angle=atan2(p.y,p.x+.000001);
    let radial=r+.038*sin(3.*angle+.32)+.018*cos(5.*angle);
    let body=1.-smoothstep(.93-aa,.93+aa,radial);
    let scroll=abs(fract(1.66*r-angle*.159155+.34)-.5);
    let cut=(1.-smoothstep(.14-aa,.14+aa,scroll))*(1.-smoothstep(.58,.8,r));
    // A second, broken reserve follows the outside of the wash. Let the
    // porcelain show through before the fine line becomes subpixel.
    let reserve=(1.-smoothstep(.027-aa,.042+aa,abs(radial-.756)))*
        smoothstep(-.46,.24,sin(2.*angle+.4))*(1.-smoothstep(.08,.24,aa));
    let outline=1.-smoothstep(.037-aa,.037+aa,abs(radial-.91));
    return max(outline,body*saturate(.54+.33*r-.75*cut-.68*reserve));
}

// One finite spray. Its axis points to the leading crest. A pair of tapering
// strokes leaves an ivory channel below the curls, with a few detached drops.
fn cloudSpray(uv:vec2f,axis:vec2f,span:f32,foot:f32,flip:f32)->f32 {
    let v=uv/span;
    let q=vec2f(dot(v,axis),flip*dot(v,vec2f(-axis.y,axis.x)));
    if abs(q.y)>.94 || q.x< -1.68 || q.x>1.19 {return 0.;}
    let aa=clamp(.61*foot/span,.009,.115);
    let x=q.x;
    let y=q.y-.124*sin(3.47*x+.53)-.061*x;
    let skew=.085*axis.y;
    let p=vec2f(x,y);
    let main=cloudHead((p-vec2f(.312,.056))*vec2f(1.97,2.32),aa*2.);
    let curl=cloudHead((p-vec2f(-.242,.185+skew))*vec2f(-2.96,3.2),aa*3.);
    let foam=cloudHead((p-vec2f(-.671,.033-skew))*vec2f(4.12,4.8),aa*4.2);
    let t=saturate((x+1.54)/2.31);
    let w=t*(1.-t)*4.;
    let path=y+.31*w-.08*cos(4.6*t);
    let tail=1.-smoothstep(.106*w-aa,.106*w+aa,abs(path));
    let pen=1.-smoothstep(.029*w-aa,.029*w+aa,abs(path+.207*w));
    let wave=max(tail,pen*.85)*smoothstep(0.,.18,w);
    let drop=min(length((p-vec2f(.82,.297))*vec2f(.67,1.))-.066,
                 length(p-vec2f(.94,.44))-.034);
    let mist=1.-smoothstep(-aa,aa,drop);
    let crest=cloudHead((p-vec2f(.05,.474+skew))*vec2f(-5.4,6.1),aa*5.7);
    let veil=cloudHead((p-vec2f(-.94,-.167))*vec2f(-6.2,6.9),aa*6.5);
    let detail=max(crest,veil)*(1.-smoothstep(.046,.098,aa));
    return max(max(max(main,curl),foam),max(max(wave,mist*.92),detail*.92));
}

// Signed distance along a broken join. Triangle waves keep the lacquer
// continuous through sharp turns, with a shorter branch off the main break.
fn lacquer(p:vec3f)->f32 {
    let t=p.y+.28*p.z;
    let kink=abs(fract(t*7.2)-.5)*.078+abs(fract(t*22.)-.5)*.029+
             abs(fract(t*68.)-.5)*.011;
    let line=p.x-.67*(t-1.59)+kink-.035;
    let branch=line+1.63*(t-1.61);
    return select(line,.61*branch,t>1.61 && abs(.61*branch)<abs(line));
}

fn kilnFinish(p:vec3f,normal:vec3f,v:vec3f,l:vec3f,id:f32,fp:f32,paint:f32,
              bend:f32,ao:f32,sun:f32,rig:vec4f)->vec3f {
    // Keep the broader hammer marks. Suppress unresolved stipple on gold.
    let meso=1.-smoothstep(.003,.012,fp);
    let fleck=mix(grain3(p*24.),grain3(p*61.),.42*meso);
    let small=1.-smoothstep(.00065,.0032,fp);
    let grain=mix(.5,grain3(p*316.),small);
    if id==6. {
        // Crust breaks first in recessed joins. Leave raised ash dark.
        let hot=smoothstep(.31,.78,grain3(p*53.)+.23*(grain-.5)-.47*bend+.17*(1.-ao));
        return mix(vec3f(.048,.014,.009),vec3f(4.9,.52,.015),hot)+vec3f(4.,2.,.31)*hot*hot*hot;
    }
    let edge=smoothstep(.045,.32,bend);
    let pocket=smoothstep(.04,.33,-bend);
    let crack=lacquer(p);
    let along=select(0.,smoothstep(1.13,1.29,p.y)*(1.-smoothstep(1.82,1.91,p.y)),id==0.);
    let aa=max(.00042,fp*.6);
    let seam=along*(1.-smoothstep(.0022,.0031+aa,abs(crack)))*min(1.,.005/aa);
    let groove=along*(1.-smoothstep(.004,.005+aa,abs(crack)))*min(1.,.008/aa);
    let relief=sign(crack)*(groove-seam);
    let metal=max(seam,select(0.,1.,id==3. || id==5.));
    let silk=id==2.;
    let ink=saturate(paint*rig.z*(.84+.29*fleck));
    let ivory=vec3f(.887,.847,.776);
    let blue=mix(vec3f(.005,.023,.129),vec3f(.032,.122,.399),grain3(p*31.));
    // A thin pool of underglaze absorbs warm wavelengths first.
    var base=mix(ivory,blue,1.-pow(vec3f(1.-ink),vec3f(1.51,1.34,1.08)));
    if id==8. {base=mix(blue,vec3f(.095,.17,.42),.24*edge+.14);}
    if id==1. {base=mix(ivory,vec3f(.28,.36,.62),.46*pocket);}
    if id==4. {base=vec3f(.033,.016,.022);}
    if silk {
        let weave=1.+.07*small*sin(p.y*2180.)*sin(p.x*1840.);
        base=mix(vec3f(.009,.026,.119),vec3f(.29,.41,.69),ink*.85)*weave;
    }
    let gold=vec3f(.94,.531,.166)*(.745+.18*fleck+.14*edge);
    base=mix(base,select(gold,vec3f(.65,.76,.82),id==5.),metal);
    let stipple=vec3f(grain-.5,grain3(p*73.)-.5,grain3(p*63.)-.5);
    let slope=stipple*(.015+.071*metal)*(.23+.77*meso)+vec3f(.31,-.2,0)*relief;
    let n=normalize(normal+slope-normal*dot(slope,normal));
    let nv=saturate(dot(n,v));
    let nl=saturate(dot(n,l));
    let h=normalize(l+v);
    let r=reflect(-v,n);
    let amb=ao*(1.-.46*pocket)*(1.-.58*(groove-seam));
    let warm=vec3f(1.28,1.094,.89)*rig.x;
    let sky=mix(vec3f(.115,.082,.072),vec3f(.244,.314,.463),.5+.5*n.y);
    let rim=saturate(dot(n,normalize(vec3f(-.86,.38,-.46))));
    let bounce=vec3f(.43,.62,1.)*rig.y*rim*rim;
    let light=(sky+bounce)*amb+warm*sun*nl;
    let grazing=pow(1.-nv,5.);
    if silk {
        let nap=pow(saturate(dot(h,n)),10.)*(.1+.9*abs(n.x));
        return base*light+vec3f(.13,.19,.39)*(.43*nap*sun+.51*grazing*amb);
    }
    // GGX key and two long studio reflection cards. Retain the ivory
    // dielectric F0 over the ink so the brushwork sits below the glaze.
    let alpha=mix(.081,.246,metal)+.038*(grain-.5)+.074*pocket+.75*fp;
    let nh=saturate(dot(n,h));
    // Broaden the specular response along the direction of the gold work.
    let axis=normalize(vec3f(-p.y+2.11,p.x,.035));
    let stretch=metal*.38*pow(abs(dot(h-n*nh,axis)),2.);
    let den=max(alpha*alpha,1.+nh*nh*(alpha*alpha-1.)-stretch);
    let D=alpha*alpha/(3.141593*den*den);
    let fres=mix(vec3f(.04),base,metal);
    let F=mix(fres,vec3f(1),pow(1.-saturate(dot(h,v)),5.));
    let vis=.5/max(.02,nl*mix(nv,1.,alpha)+nv*mix(nl,1.,alpha));
    let key=warm*sun*nl*min(vec3f(2.8),D*vis*F);
    // A grazing ribbon along the shadow side separates curls in silhouette.
    let sideCard=exp(-pow(abs(r.x+.92)*21.,2.)-r.y*r.y*9.);
    let stripe=exp(-pow(abs(r.x+.62)*11.,2.)-r.y*r.y*1.7)*smoothstep(.1,.55,r.z);
    let top=exp(-pow(abs(r.y-.77)*15.,2.))*smoothstep(-.5,.28,r.z);
    let reflected=vec3f(.68,.81,1.)*(stripe+.68*sideCard)*rig.y+vec3f(1.,.89,.71)*top;
    let env=mix(fres,vec3f(1),grazing*(.4+.6*small))*amb*(reflected*mix(7.6,1.47,metal)+.29*sky);
    let body=base*light*(1.-.66*metal)*(1.-.28*grazing);
    return body+rig.w*(key+env)+.075*base*amb*(1.-metal);
}
