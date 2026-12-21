// Frame-84 watch set. After the original draw range, Extra stores a threaded
// BVH over the posed opaque fittings. Leaves retain indices into the draw.
struct Fitting { p:vec4f, n:vec4f, rgb:vec4f, plate:vec4f }
@group(1) @binding(11) var<storage,read> Extra:array<Fitting>;
struct DeckHit { t:f32, k:u32, uv:vec2f }

fn deckIntersect(o:vec3f,d:vec3f,limit:f32)->DeckHit {
    var h=DeckHit(limit,0u,vec2f(0.));
    let inv=1./select(d,vec3f(1.e-10),abs(d)<vec3f(1.e-10));
    var i=342000u;
    let end=u32(Extra[i].p.w);
    while i<end {
        let node=Extra[i];
        let a=(node.p.xyz-o)*inv;
        let b=(node.n.xyz-o)*inv;
        let near=min(a,b);
        let far=max(a,b);
        if max(max(near.x,near.y),max(near.z,0.))>min(min(far.x,far.y),min(far.z,h.t)) {
            i=u32(node.p.w);
            continue;
        }
        i++;
        for(var j=0u;j<u32(node.n.w);j++){
            let k=u32(node.rgb[j]);
            let p=Extra[k].p.xyz;
            let e=Extra[k+1u].p.xyz-p;
            let f=Extra[k+2u].p.xyz-p;
            let q=cross(d,f);
            let det=dot(e,q);
            if abs(det)<1.e-13 {continue;}
            let rel=o-p;
            let r=cross(rel,e);
            let u=dot(rel,q)/det;
            let v=dot(d,r)/det;
            let t=dot(f,r)/det;
            if u>=0. && v>=0. && u+v<=1. && t>.000035 && t<h.t {h=DeckHit(t,k,vec2f(u,v));}
        }
    }
    return h;
}

fn deckScope(chart:vec2f,amber:bool)->vec3f {
    let q=chart*vec2f(1.35,1.);
    let r=length(q);
    let theta=atan2(q.y,q.x+.00001);
    let div=abs(fract(theta*7.63944+.5)-.5)*r;
    let tab=1.-smoothstep(.012,.032,div);
    let line=1.-smoothstep(.009,.031,abs(r-.8));
    if amber {
        let arrow=vec2f(.8,.6);
        let pin=(1.-smoothstep(.018,.05,abs(dot(q,arrow))))*step(-.72,dot(q,vec2f(.6,-.8)))*step(0.,dot(q,vec2f(.6,-.8)));
        let dial=(tab*step(.63,r)*step(r,.8)+line)*step(-.5,q.y);
        let led=step(1.,abs(q.x))*step(abs(q.x),1.22)*step(abs(q.y),.66)*step(.55,fract(q.y*8.));
        return vec3f(1.,.325,.047)*(.023+.67*dial+pin+.46*led+step(r,.077));
    }
    let grid=abs(fract(q*4.+.5)-.5);
    let pencil=1.-smoothstep(.03,.11,min(grid.x,grid.y));
    let sweep=exp(-6.*fract(.39+.159155*theta));
    let ring=1.-smoothstep(.024,.094,abs(fract(3.75*r+.5)-.5));
    let ping=1.-smoothstep(.017,.05,min(length(q-vec2f(.22,.1)),length(q+vec2f(.36,.22))));
    return vec3f(.071,1.,.79)*(.026+.074*pencil+.43*line+step(r,.8)*(.2*ring+.36*sweep+.91*ping+.47*tab*step(.7,r)));
}

fn deckRand(s:ptr<function,u32>)->f32 {
    *s=(*s)*747796405u+2891336453u;
    let z=(((*s)>>(((*s)>>28u)+4u))^(*s))*277803737u;
    return f32((z>>22u)^z)*2.3283064e-10;
}

fn deckCosine(n:vec3f,s:ptr<function,u32>)->vec3f {
    let u=deckRand(s)*2.-1.;
    let az=deckRand(s)*6.283185;
    let r=sqrt(max(0.,1.-u*u));
    return normalize(n+vec3f(r*cos(az),u,r*sin(az)));
}

// The practical is a hooded line behind the desk lip. Samples across the
// filament give a penumbra on each rib. Secondary rays use the same source.
fn deckPractical(p:vec3f,n:vec3f,u:f32,shadow:bool)->vec3f {
    let toLamp=vec3f(.154+.092*(u-.5),.356,2.103)-p;
    let d=normalize(toLamp);
    let cosine=max(0.,dot(n,d))*max(0.,-d.y);
    if cosine<=0. {return vec3f(0.);}
    if shadow && deckIntersect(p+n*.00016,d,length(toLamp)-.0001).t<length(toLamp)-.00011 {return vec3f(0.);}
    return vec3f(.033,.009,.0015)*cosine/(.002+dot(toLamp,toLamp));
}

fn deckPath(o:vec3f,d:vec3f,s:ptr<function,u32>,depth:u32)->vec3f {
    var p=o;
    var w=d;
    var beta=vec3f(1.);
    var sum=vec3f(0.);
    for(var bounce=0u;bounce<depth;bounce++){
        let hit=deckIntersect(p,w,2.);
        if hit.t==2. {return sum+beta*vec3f(.032,.086,.145)*max(w.z,0.);}
        p+=hit.t*w;
        let a=Extra[hit.k];
        let b=Extra[hit.k+1u];
        let c=Extra[hit.k+2u];
        let bary=vec3f(1.-hit.uv.x-hit.uv.y,hit.uv);
        let code=a.p.w;
        if code==148. {
            let q=mat3x2f(a.plate.xy,b.plate.xy,c.plate.xy)*bary;
            return sum+beta*deckScope(q,p.x>.334)*4.;
        }
        if a.n.w==3. {return sum+beta*a.rgb.xyz*a.rgb.xyz*3.2;}
        var n=normalize(mat3x3f(a.n.xyz,b.n.xyz,c.n.xyz)*bary);
        if dot(n,w)>0. {n=-n;}
        let paint=a.rgb.xyz;
        let base=paint*paint;
        let metal=code==152. || code==127. || code==119.;
        let fill=vec3f(.14,.31,.48)*max(0.,dot(n,normalize(vec3f(-.4,.5,1.))));
        sum+=beta*base*(fill+deckPractical(p,n,deckRand(s),false));
        beta*=select(base,paint,metal);
        if max(beta.x,max(beta.y,beta.z))<.006 {break;}
        let scatter=deckCosine(n,s);
        w=select(scatter,normalize(reflect(w,n)+.18*scatter),metal);
        p+=n*.00014;
    }
    return sum;
}

fn deckReturn(p:vec3f,n:vec3f,v:vec3f,base:vec3f,pixel:vec2f,paths:u32)->vec3f {
    let i=vec2u(pixel);
    var rng=137u+i.x*713u+i.y*19997u;
    var sum=vec3f(0.);
    let f=.042+.65*pow(1.-saturate(dot(n,v)),5.);
    for(var j=0u;j<paths;j++){
        let sampleDir=deckCosine(n,&rng);
        let gloss=deckRand(&rng)<.35;
        let dir=select(sampleDir,normalize(reflect(-v,n)+.25*sampleDir),gloss);
        let factor=select((1.-f)*base/.65,vec3f(f/.35),gloss);
        sum+=min(vec3f(.09),factor*deckPath(p+.00014*n,dir,&rng,4u));
        sum+=base*deckPractical(p,n,(f32(j)+.5)/f32(paths),true);
    }
    return sum/f32(paths);
}

fn deckMirror(p:vec3f,n:vec3f,v:vec3f,pixel:vec2f,paths:u32)->vec3f {
    let i=vec2u(pixel);
    var rng=317u+i.x*713u+i.y*19997u;
    let r=reflect(-v,n);
    if paths==0u {return deckPath(p+n*.0001,r,&rng,1u);}
    var sum=vec3f(0.);
    for(var j=0u;j<paths;j++){
        let w=normalize(r+.00031*deckCosine(n,&rng));
        sum+=deckPath(p+n*.0001,w,&rng,4u);
    }
    return sum/f32(paths);
}
