fn vestments(p:vec3f,k:i32,h:f32,b:vec2f)->vec2f {
    var a=b;
    let gain=garment().x;
    let q=vec3f(abs(p.x),p.yz);
    if k==4 || k==6 {
        let hat=p-vec3f(0,h-.083,.007);
        let r=length(hat.xz);
        a=put(a,max(abs(hat.y+.47*r-.124)-.018,r-.351),select(24.,31.,k==6));
        a=put(a,band(hat+vec3f(0,.041,0),.349,.014),25.);
        a=put(a,oval(hat-vec3f(0,.127,0),vec3f(.043,.059,.043)),25.);
    }
    if k==2 || k==7 {
        let hood=p-vec3f(0,h-.194,-.035);
        let cowl=max(oval(hood,vec3f(.261,.281,.24)),.17-length(hood-vec3f(0,.013,.192)));
        if k==7 {
            let peak=rod(hood,vec3f(0,.098,-.062),vec3f(.025,.313,-.127),.176,.014);
            a=put(a,join(cowl,peak,.054),31.);
            let border=vec3f(hood.x,hood.y*.81,hood.z+.31*hood.y-.118);
            a=put(a,band(border.xzy,.193,.019),23.);
        }
        // Cross-cut wool wraps rise from the sternum onto each shoulder.
        let collar=hood+vec3f(0,.241,0);
        let angle=atan2(collar.x,collar.z);
        let fall=.064*(1.-cos(angle))+.031*sin(2.*angle);
        let front=smoothstep(.0,.17,collar.z);
        let span=length(vec2f(collar.x*.87,collar.z));
        for(var i=0;i<4;i++){
            let j=f32(i);
            let y=collar.y-fall-.042*(j-1.5)+.018*j*sin(angle+.6*j);
            let radius=.237-.017*j+.036*front+gain*(.008*cos(5.*angle+j)+.006*sin(3.*angle));
            let w=span-radius-.28*y;
            let swath=length(vec2f(w,.56*y))-.029;
            let backing=max(abs(w+.04)-.044,abs(y)-.031);
            a=put(a,backing,select(23.,31.,k==7));
            a=put(a,swath,select(23.,31.,k==7 && i!=1));
            let lip=length(vec2f(w-.021,y+.033))-.006*gain;
            a=put(a,lip,select(23.,25.,i==0 && k==7));
        }
    }
    if k==5 {
        for(var j=0;j<5;j++){
            let f=f32(j);
            a=put(a,rod(q,vec3f(.149,1.654,.044),vec3f(.461-.024*f,1.58-.065*f,.082+.024*f),.075,.008),select(20.,31.,j%2==1));
        }
    }
    if k==4 {
        let tier=clamp(round((p.y-1.116)/.084),0.,4.);
        let y=p.y-1.116-tier*.084;
        let angle=atan2(p.x,p.z);
        // Follow the lateral lean so the upper rows cover the chest.
        let radius=length(vec2f(p.x-.009*tier,1.18*(p.z-.008)))-.267-.009*tier+.12*y;
        let course=angle+.076*tier;
        let tile=.273*asin(sin(11.*course))/11.;
        let lamella=plateFold(radius,abs(tile)-.034);
        let row=max(lamella,abs(y)-.041);
        a=put(a,length(vec3f(radius,y+.019,tile))-.008,25.);
        a=put(a,row,select(24.,25.,y<-.024 || abs(tile)>.035));
    }
    if k>=3 {
        let hem=array<f32,5>(.39,.574,.302,.162,.078)[k-3];
        let drop=saturate((1.-p.y)/(1.-hem));
        let phi=atan2(p.x,p.z+.024);
        let stepSide=select(1.,-1.,k==6);
        let load=anatomySettings().x*stepSide;
        let bulge=1.-smoothstep(.03,.41,length(vec2f(p.x-.156*load,p.y-.553)));
        let phase=phi+.065*sin(3.*phi+2.*drop)+.16*drop;
        let gather=1.32*gain*(.022*cos(13.*phase)+.012*sin(7.*phi-4.*drop)+.006*cos(26.*phase+.4));
        let drape=select(0.,.099*bulge+.031*drop,k>=5);
        let r=length(vec2f(p.x,1.25*(p.z+.024-drape)))-.221-drop*(.115+gather);
        let cloth=array<f32,5>(23,24,23,27,31)[k-3];
        let edge=p.y-hem-.039*cos(5.*phi)-.018*sin(9.*phase);
        if k>=5 {
            // A free outer layer cuts away diagonally over the leading knee.
            let opening=.76*p.x*stepSide+.065+drop*.14;
            let overlap=edge-.105-opening*.53+.045*sin(3.*phi);
            let shell=r-.026-.012*sin(7.*phase);
            let lip=pleat(shell,overlap-.022,.012*gain);
            a=put(a,max(max(lip,-overlap),p.y-.975),select(cloth,25.,overlap<.018));
            a=put(a,max(length(vec2f(lip,overlap-.031))-.005,p.y-.973),23.);
        }
        a=put(a,max(r,max(-edge,p.y-.969)),select(cloth,25.,edge<.024));
        let skew=array<f32,5>(.034,-.118,.128,-.082,.163)[k-3];
        let foldX=p.x+skew*drop+.024*sin(4.*drop);
        let halfWidth=array<f32,5>(.137,.073,.092,.124,.076)[k-3];
        let tuck=smoothstep(.068,.224,drop);
        let apron=.154+.049*tuck+.135*drop+drape+.017*gain*sin(43.*foldX+3.*drop)*tuck;
        let tab=vec3f(foldX,p.y,p.z-apron+.44*foldX*foldX);
        let selvage=length(vec2f(abs(tab.x)-halfWidth+.014,tab.z-.016))-.005;
        a=put(a,max(selvage,max(hem+.058-p.y,p.y-.931)),25.);
        let border=abs(tab.x)-halfWidth;
        let base=max(hem+.58*abs(tab.x)-p.y,p.y-.943);
        let field=array<f32,5>(23,24,27,27,31)[k-3];
        let thread=abs(abs(tab.x)-.031-.018*sin(40.*tab.y))<.004;
        let pattern=k>=5 && (thread || (base>-.081 && base<-.064));
        let silk=select(field,select(28.,25.,k==7),pattern);
        a=put(a,max(abs(tab.z)-.016,max(border,base)),select(silk,25.,border>-.012));
    }
    if k==6 || k==7 {
        // A stole crosses the elder's chest. The mystic's mantle hangs
        // outside the shoulders and opens over the hands.
        let angle=atan2(p.x,p.z);
        let drop=saturate((1.57-p.y)/1.5);
        let wave=.033*sin(14.*angle+3.*drop);
        let span=.327+.116*drop+wave-.63*max(0.,p.y-1.54);
        let radius=length(vec2f(p.x,1.14*(p.z+.052)));
        let edge=abs(angle)-1.17-.81*drop;
        let cut=max(p.y-1.67,.096+.053*sin(8.*angle)-p.y);
        let cloak=max(abs(radius-span)-.017,max(-.24*edge,cut));
        a=put(a,cloak,select(select(23.,31.,k==7),25.,edge<.051 || cut>-.02));
        let u=p.x-.495*(p.y-1.265);
        let lapel=p.z-.256+.97*p.x*p.x-.012*sin(22.*p.y);
        let panel=max(abs(lapel)-.018,max(abs(u)-.083,abs(p.y-1.302)-.295));
        a=put(a,panel,select(23.,25.,abs(u)>.071));
    }
    if k==7 {
        let palm=p-grip(k,1.);
        a=put(a,length(palm-vec3f(0,.147,0))-.062,29.);
        a=put(a,cubic_lock(palm,vec3f(0,.151,0),vec3f(-.056,.211,0),
            vec3f(.062,.231,0),vec3f(.024,.293,0),vec3f(.041,.027,.001),6),29.);
    }
    if k==6 {
        let urn=p-vec3f(.268,1.144,.34);
        a=put(a,oval(urn,vec3f(.139,.167,.139)),30.);
        a=put(a,rod(urn,vec3f(0,.088,0),vec3f(0,.221,0),.083,.057),30.);
        a=put(a,band(urn-vec3f(0,.211,0),.062,.012),28.);
        a=put(a,band(urn,.138,.009),28.);
    }
    return a;
}
struct RankFrame { p:vec3f, k:i32, h:f32, zoom:f32, guard:f32 }
fn rankFrame(w:vec3f)->RankFrame {
    let settings=castSettings();
    let solo=i32(round(settings.x));
    let angle=settings.y*.5235987756;
    let axis=vec3f(cos(angle),0,-sin(angle));
    let x=dot(w,axis);
    let slot=clamp(round(x/1.18),-3.,3.);
    let k=select(i32(slot)+4,solo,solo>0);
    let zoom=select(1.,select(1.58,1.,k==5),solo>0);
    let local=(w-select(axis*slot*1.18,vec3f(0),solo>0))/zoom;
    // Pose the whole rank, including props and the material chart, about
    // its planted feet. Keep solo turnarounds on the anatomical axes.
    let yaw=select(array<f32,7>(.25,-.18,-.23,.265,-.135,.26,-.27)[k-1],0.,solo>0);
    let p=vec3f(local.x*cos(yaw)-local.z*sin(yaw),local.y,local.x*sin(yaw)+local.z*cos(yaw));
    let h=array<f32,7>(1.62,1.76,1.92,1.96,1.98,1.94,2.02)[k-1];
    // Include the adjacent cell bound when the closest rank changes across a ray.
    let guard=select(max(.021,.61-abs(x-slot*1.18)),40.,solo>0 || abs(x)>3.54);
    return RankFrame(p,k,h,zoom,guard);
}
fn scene(w:vec3f)->vec2f {return quiltScene(w,garment().y);}
fn quiltScene(w:vec3f,quilt:f32)->vec2f {
    let rank=rankFrame(w);
    let p=rank.p;
    let k=rank.k;
    let h=rank.h;
    let zoom=rank.zoom;
    let guard=rank.guard;
    let extent=max(abs(p.z)-.61,max(abs(p.x)-.58,abs(p.y-1.76)-1.77));
    if extent>.025 {return vec2f(max(extent*zoom,min(guard,.024)),0);}
    var a=living(p,k,h,quilt);
    a=vestments(p,k,h,a);
    a=equipment(p,k,a);
    return vec2f(min(guard,a.x*zoom),a.y);
}
