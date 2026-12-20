// Dust separates three ridgelines from the flat crowns of distant acacias.
fn scrub(v:vec2f)->vec3f {
    let q=vec3f(v,2.);
    var col=mix(vec3f(1.29,.923,.533),vec3f(.276,.495,.792),smoothstep(-.21,1.48,v.y+.18*grain3(q*2.)));
    let fleck=.61*grain3(q*53.)+.39*grain3(q*107.);
    for(var i=0;i<3;i++){
        let j=f32(i);
        let x=vec3f(v.x*.86,3.51*j,1.);
        let h=.143-.155*j+.51*grain3(x)+.146*grain3(x*3.7)+.046*grain3(x*13.)+.032*fleck+.027*grain3(x*32.);
        col=mix(col,mix(vec3f(.63,.544,.441),vec3f(.194,.191,.158),j*.44),1.-smoothstep(h-.017,h+.014,v.y));
    }
    let k=floor(v.x*.54+.5);
    let x=v.x-k/.54;
    let y=v.y+.312;
    let seed=grain3(vec3f(k*7.7,5.,2.));
    let trunk=x-.038*sin(y*7.+k)-.016*(fleck-.5);
    let height=.21+.58*seed;
    let bark=min(abs(trunk),abs(abs(trunk)-max(0.,y-.46*height)*.69));
    let crown=length(vec2f(x*.43,y-height+.078*grain3(q*6.)))+.105*(grain3(q*15.)-.5)+.058*(fleck-.5);
    let leaves=1.-smoothstep(.137,.19,crown);
    let forest=.54*grain3(q*3.)+.25*grain3(q*13.)+.21*fleck;
    let dark=mix(vec3f(.033,.042,.033),vec3f(.214,.186,.084),forest)*(.62+.76*fleck);
    col=mix(col,dark,max(leaves,(1.-smoothstep(.003,.024,bark))*(1.-smoothstep(.77*height,height+.004,y))));
    col=mix(col,dark,1.-smoothstep(.11,.18,y-.44*forest));
    col=mix(col,vec3f(.65,.56,.475),.14+.21*rigLight().y);
    return mix(col,vec3f(.52,.328,.151)*(.27+forest+.33*grain3(q*vec3f(97.,39.,1.))),1.-smoothstep(-.04,.161,y+.23*(forest-.5)));
}
fn pebble(g:vec3f)->f32 {
    let q=vec2f(.87*g.x+.49*g.z,.87*g.z-.49*g.x)*3.35+.19*sin(g.zx*5.);
    let bits=hash_u(bitcast<u32>(i32(floor(q.x))*391+i32(floor(q.y))));
    let seed=rnd(bits);
    let a=fract(q)-.5-.53*(vec2f(rnd(bits+39u),rnd(bits+89u))-.5);
    let radii=vec2f(4.6,5.2)+vec2f(5.6,6.7)*vec2f(rnd(bits+6u),rnd(bits+1u));
    let r=length(a*radii);
    return smoothstep(.62,.94,seed)*max(0.,1.-r*r);
}
fn dirt(g:vec3f)->f32 {
    let q=vec3f(g.x,0,1.42*g.z);
    let footprint=track(g);
    let edge=footprint.x+.017*(grain3(q*19.)-.5);
    let load=footprint.y*(1.-smoothstep(.025,.115,edge));
    let loose=.033*pebble(vec3f(g.x,0,g.z))+.022*grain3(q*4.)+.013*grain3(17.*q)+.021*pow(grain3(q*31.),3.);
    let ridge=footControls().z*footprintBerm(edge+.32,.363,.059)*(.65+.68*grain3(12.*q));
    return mix(loose,.014+.21*loose+ridge,load)+.005*grain3(79.*q)+.002*grain3(196.*q);
}
// Test the same displaced ground against both the sky and low toe hits.
// Heights depend only on XZ so the bracket is independent of ray direction.
fn soilHit(g:vec3f,rd:vec3f)->vec3f {
    let step=rd*(.102/(56.*-rd.y));
    let start=g-rd*(.084/-rd.y);
    for(var i=0;i<=56;i++){
        let u=start+step*f32(i);
        if u.y<dirt(u)-.016 {
            var lo=u-step;
            var hi=u;
            for(var j=0;j<5;j++){
                let mid=.5*(lo+hi);
                if mid.y<dirt(mid)-.016 {hi=mid;} else {lo=mid;}
            }
            return hi;
        }
    }
    return g;
}
fn plain(ro:vec3f,rd:vec3f,l:vec3f,back:vec3f,side:vec3f,uv:vec2f)->vec3f {
    let far=scrub(vec2f(dot(rd,side)*5.8+back.x*2.4,rd.y*5.8+.29));
    if rd.y>=-.012 {return far;}
    var g=ro-rd*(ro.y/rd.y);
    let z=dot(g,back);
    let fade=smoothstep(2.1,6.7,-z);
    if fade>.998 {return far;}
    let jitter=rnd(bitcast<u32>(uv.x+uv.y*.754));
    let blur=smoothstep(.83,4.6,abs(z));
    g+=vec3f(cos(jitter*6.28),0,sin(jitter*6.28))*.016*blur;
    if blur<.94 {g=soilHit(g,rd);}
    return soilColor(g,l,jitter,blur,fade,far);
}
fn soilColor(g:vec3f,l:vec3f,jitter:f32,blur:f32,fade:f32,far:vec3f)->vec3f {
    let a=vec3f(.0023,0,0);
    let h=dirt(g);
    let normal=normalize(vec3f(h-dirt(g+a),.0012,h-dirt(g+a.zyx)));
    let dust=grain3(1.22*g)*.45+.34*grain3(g*8.)+.21*grain3(g*58.);
    let rock=grain3(34.*g);
    let earth=mix(vec3f(.151,.092,.054),vec3f(.493,.32,.183),smoothstep(.22,.78,dust));
    let gravel=cells(g*vec3f(19.,1.,19.)+vec3f(0,.47,0));
    let stone=smoothstep(.54,.81,gravel.z)*(1.-smoothstep(.12,.22,gravel.y));
    let base=mix(earth,vec3f(.098,.069,.047),max(smoothstep(.57,.91,rock),.78*smoothstep(.01,.18,pebble(g))));
    let contact=dist(vec3f(g.x,.05,g.z));
    let ao=saturate((contact+.001)*3.65);
    let sun=rigLight().x*mix(shadow(g,l),mappedSun(g,vec3f(0,1,0),5.8),.67)*(1.-smoothstep(.03,.34,pebble(g+.047*l)-pebble(g)))*smoothstep(-.009,.031,contact)*smoothstep(-.012,.004,h-dirt(g+.012*l));
    let shade=vec3f(.236,.285,.357)*(.54+.46*normal.y)+vec3f(1.56,1.32,.997)*max(0.,dot(normal,l))*sun;
    var col=base*shade*(.093+.907*pow(ao,.63))*(.47+grain3(g*127.)*.74+.32*jitter);
    col=mix(col,earth*vec3f(1.38,1.24,1.05)*(.3+.7*sun),blur*.83);
    col=mix(col,vec3f(.22,.158,.091)*(.12+1.32*sun)*(.42+normal.y),stone*(1.-blur)*ao);
    return mix(col,far,fade);
}
// Project scattered fans of sun-dried grass onto a belt behind the wallow.
fn stems(c:vec3f,back:vec3f,side:vec3f,ro:vec3f,rd:vec3f)->vec3f {
    let q=ro+rd*((-3.8-dot(ro,back))/dot(rd,back));
    let h=q.y+.08*sin(3.*q.x+q.z);
    if h<0. || h>.65 {return c;}
    let x=dot(q,side);
    var col=c;
    for(var i=-2;i<=2;i++){
        let j=floor(7.*x)+f32(i);
        let k=hash_u(bitcast<u32>(i32(j)));
        let height=.047+.56*rnd(k)*rnd(k+4u);
        let offset=(j+rnd(k+5u))*.142857;
        let t=h/height;
        for(var m=0u;m<8u;m++){
            let lean=(rnd(k+m*23u)-.5)*1.7;
            let s=abs(x-offset-h*lean*(.46+.67*t)-.046*sin(6.*h+lean));
            let w=(1.-smoothstep(.0,.014,s))*(1.-smoothstep(.24+.43*rnd(k+2u*m),1.,t));
            let tint=mix(vec3f(.113,.073,.028),vec3f(.843,.569,.203),rnd(k+m*31u));
            col=mix(col,tint,w*.36);
        }
    }
    return col;
}
