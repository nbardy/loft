fn disk(q:vec3f,r:f32,depth:f32)->f32 {return max(length(q.xy)-r,abs(q.z)-depth);}
fn bell(p:vec3f)->f32 {
    return min(max(length(p.xz)-.038+.34*p.y,abs(p.y)-.052),length(p+vec3f(0,.058,0))-.017);
}
fn standard(p:vec3f,b:vec2f)->vec2f {
    var a=b;
    let q=vec3f(abs(p.x-.105),p.y-3.13,p.z);
    a=put(a,rod(q,vec3f(0),vec3f(.32,.045,0),.019,.01),25.);
    a=put(a,rod(q,vec3f(.282,.04,0),vec3f(.282,-.23,0),.006,.006),24.);
    a=put(a,bell(q+vec3f(-.282,.24,0)),25.);
    let silk=vec3f(p.x-.105+.029*sin(8.*p.y),p.y-2.637+.25*abs(p.x-.105),p.z-.044-.025*sin(22.*p.x+4.*p.y));
    let edge=max(abs(silk.x)-.244,max(silk.y-.503,-silk.y-.49+.043*cos(39.*silk.x)));
    let cord=vec3f(q.x-.282,q.y+.446,q.z);
    a=put(a,rod(cord,vec3f(0,.16,0),vec3f(0,-.218,0),.009,.004),25.);
    a=put(a,rod(cord,vec3f(0,-.218,0),vec3f(.02,-.393,0),.012,.032),24.);
    let wave=sin(31.*silk.y+2.4*sin(19.*silk.x));
    let center=silk.xy-vec2f(0,.104);
    let rayAngle=atan2(center.y,center.x);
    let radius=length(center);
    let sun=radius<.074 || abs(radius-.112)<.009 || (radius<.176 && cos(16.*rayAngle)>.81);
    let motif=sun || (silk.y<-.113 && abs(wave)>.76) || (silk.y>.311 && wave>.57);
    a=put(a,max(edge,abs(silk.z)-.012),select(select(28.,20.,motif),25.,edge>-.018 || radius<.076));
    let halo=p-vec3f(0,3.34,0);
    a=put(a,band(halo.xzy,.117,.018),25.);
    for(var i=0;i<8;i++){
        let u=f32(i)*.785398;
        let ray=vec3f(cos(u),sin(u),0);
        a=put(a,rod(halo,.122*ray,.156*ray,.014,.003),25.);
    }
    return a;
}
fn equipment(p:vec3f,k:i32,b:vec2f)->vec2f {
    var a=b;
    let left=grip(k,-1.);
    let right=grip(k,1.);
    switch k {
        case 1: {
            let q=p-right-vec3f(-.043,0,.085);
            let buck=vec3f(q.xy,q.z+.36*q.x);
            let weave=sin(169.*buck.x)*sin(162.*buck.y);
            let cane=length(buck.xy);
            a=put(a,disk(buck,.189,.026+.004*weave),32.);
            a=put(a,length(vec2f(cane-.133,buck.z-.026))-.009,24.);
            a=put(a,band(buck.xzy,.182,.021),24.);
            a=put(a,length(buck)-.056,25.);
            a=put(a,block(p-vec3f(-.199,.644,.151),vec3f(.089,.105,.05),.036),24.);
            let sling=p-left;
            a=put(a,rod(sling,vec3f(0),vec3f(-.117,-.284,.062),.012,.012),24.);
            a=put(a,rod(sling,vec3f(0),vec3f(-.057,-.309,.062),.012,.012),24.);
            a=put(a,oval(sling-vec3f(-.087,-.3,.062),vec3f(.052,.076,.026)),24.);
        }
        case 2: {
            let q=p-vec3f(-.06,1.177,.349);
            a=put(a,rod(q,vec3f(.338,0,-.224),vec3f(-.325,0,.15),.047,.031),24.);
            let bow=vec3f(q.x+.135,q.y,q.z-.05);
            a=put(a,rod(bow,vec3f(0),vec3f(-.28,.064,-.137),.034,.012),25.);
            a=put(a,rod(bow,vec3f(0),vec3f(.326,.064,.116),.034,.012),25.);
            a=put(a,oval(q-vec3f(-.326,.051,.146),vec3f(.065,.027,.031)),29.);
            let drum=p-vec3f(.319,.79,.123);
            let drumAngle=atan2(drum.y,drum.x);
            let lacing=vec2f(length(drum.xy)-.161,drum.z-.095*asin(sin(10.*drumAngle))*.6366);
            a=put(a,length(lacing)-.008,27.);
            a=put(a,disk(drum,.162,.118),24.);
            a=put(a,disk(drum,.147,.124),27.);
            a=put(a,band(vec3f(drum.xy,abs(drum.z)-.111).xzy,.159,.012),25.);
            let pot=p-vec3f(-.245,.737,.146);
            let neck=vec3f(abs(pot.x)-.065,pot.y-.094,pot.z);
            a=put(a,rod(neck,vec3f(0,-.033,0),vec3f(0,.02,0),.038,.027),32.);
            a=put(a,band(neck,.032,.011),24.);
            a=put(a,rod(neck,vec3f(0,.019,0),vec3f(-.061,.123,-.072),.012,.013),24.);
            a=put(a,oval(vec3f(abs(pot.x)-.065,pot.yz),vec3f(.063,.089,.069)),32.);
        }
        default: {
            let staff=vec3f(p.x-left.x,p.y,p.z-left.z);
            let top=array<f32,5>(2.41,2.99,3.235,2.145,2.331)[k-3];
            a=put(a,rod(staff,vec3f(0,.02,0),vec3f(0,top,0),.021,.019),24.);
            a=put(a,band(staff-vec3f(0,.064,0),.022,.01),25.);
            switch k {
                case 3,4: {
                    let tip=staff-vec3f(0,top,0);
                    a=put(a,rod(tip,vec3f(0,-.333,0),vec3f(0),.039,.003),26.);
                    let hook=tip-vec3f(.102,-.351,0);
                    a=put(a,max(disk(hook,.141,.018),.123-length(hook.xy-vec2f(.08,.059))),26.);
                    if k==3 {
                        let shield=p-vec3f(.301,.874,.351);
                        let q=vec3f(shield.x+.038*shield.y,shield.y,shield.z);
                        let arch=.147*pow(abs(q.x)/.224,2.);
                        let cut=abs(q.y)-.596+arch;
                        let inset=abs(q.x)-.211+.031*smoothstep(.07,.58,-q.y);
                        let z=q.z+1.9*q.x*q.x;
                        let rim=max(max(cut,inset),abs(z)-.042);
                        a=put(a,rim,25.);
                        let face=max(cut,inset)+.026;
                        a=put(a,max(face,abs(z-.028)-.032),28.);
                        let sunAngle=atan2(q.y,q.x);
                        let sun=length(q.xy)-.16;
                        let rays=max(sun-.016-.031*cos(12.*sunAngle),-sun-.022);
                        a=put(a,max(rays,abs(z-.059)-.006),25.);
                        let crest=abs(abs(q.y)-.392+.08*sin(17.*q.x))-.012;
                        a=put(a,max(face,max(crest,abs(z-.059)-.006)),25.);
                        let studs=length(vec3f(inset+.014,q.y-.098*round(q.y/.098),z-.044))-.011;
                        a=put(a,max(studs,cut),25.);
                        a=put(a,band(vec3f(q.xy,z-.061).xzy,.128,.016),25.);
                        a=put(a,length(vec3f(q.xy,z))-.093,25.);
                    }
                }
                case 5: {a=standard(staff,a);}
                case 6: {
                    let crown=staff-vec3f(0,top,0);
                    a=put(a,band(crown.xzy,.081,.016),25.);
                    a=put(a,bell(crown),25.);
                }
                default: {
                    let bowl=staff-vec3f(0,top,0);
                    a=put(a,max(oval(bowl,vec3f(.168,.117,.168)),bowl.y),31.);
                    a=put(a,band(bowl,.161,.014),25.);
                    a=put(a,oval(bowl,vec3f(.14,.043,.14)),29.);
                    for(var j=0;j<5;j++){
                        let f=f32(j)-2.;
                        let root=vec3f(.046*f,0,.033*sin(3.*f));
                        let tip=root+vec3f(.04+.023*cos(f*4.),.243-.032*f*f,.008);
                        a=put(a,cubic_lock(bowl,root,root+vec3f(-.061,.089,0),
                            tip+vec3f(.045,-.082,0),tip,vec3f(.034,.031,.001),7),29.);
                    }
                    a=put(a,band(bowl+vec3f(0,.074,0),.127,.013),25.);
                }
            }
        }
    }
    return a;
}
