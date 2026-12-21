// Integrate in emitter-relative metres. RGB is premultiplied radiance,
// alpha is remaining transmittance. Requires noise/value3.wgsl.
fn incense_volume(ro:vec3f,rd:vec3f,stop:f32,time:f32,seed:f32,rig:vec3f)->vec4f {
    let inv=select(vec3f(1.),vec3f(-1.),rd<vec3f(0))/max(abs(rd),vec3f(.000001));
    let a=(vec3f(-.72,-.09,-.63)-ro)*inv;
    let b=(vec3f(.72,1.63,.63)-ro)*inv;
    let near=min(a,b);
    let far=max(a,b);
    let enter=max(0.,max(near.x,max(near.y,near.z)));
    let exit=min(stop,min(far.x,min(far.y,far.z)));
    if exit<=enter {return vec4f(0,0,0,1);}
    let ds=(exit-enter)/64.;
    var sum=vec3f(0);
    var trans=1.;
    for(var i=0;i<64;i++){
        let p=ro+rd*(enter+(f32(i)+.5)*ds);
        let y=max(p.y,0.);
        let phase=seed+6.8*y-1.56*time;
        let noiseP=vec3f(p.x+seed,p.y-.29*time,p.z);
        let roll=grain3(noiseP*4.7)-.5;
        let shear=grain3(noiseP*10.3+3.7)-.5;
        let fine=grain3(noiseP*21.)-.5;
        // The entrained sheet widens, folds back and loses density with height.
        let centre=rig.z*(vec2f(.105*y,0)+(.035+.089*y)*vec2f(sin(phase),cos(phase*.79)));
        let q=p.xz-centre-(.061+.13*y)*vec2f(roll+.36*shear,shear*.56);
        let rot=phase*.87+roll*1.4;
        let axis=vec2f(cos(rot),sin(rot));
        let u=dot(q,axis);
        let v=dot(q,vec2f(-axis.y,axis.x));
        let width=.145+.083*y;
        let fold=v+.076*sin(u*19.+phase+shear)+.023*fine;
        let thread=exp(-u*u/(width*width)-fold*fold/(.00074+.001*y));
        let wake=exp(-dot(q,q)/(.016+.033*y));
        let fade=smoothstep(.065,.33,y)*(1.-smoothstep(.74,1.56,y));
        let density=rig.x*fade*(thread*3.4+.48*wake)*max(.1,1.+1.42*roll+.76*shear);
        let alpha=1.-exp(-density*ds);
        let scatter=mix(vec3f(1.54,.659,.23),vec3f(.74,.797,.88),smoothstep(.12,.64,y));
        let ember=exp(-dot(q,q)*11.-p.y*p.y*22.);
        let flame=exp(-dot(q,q)*36.)*smoothstep(.15,.62,.4+roll+shear*.65+fine*.24-y*.78);
        let hot=(ember*.63+flame*6.5*(1.-smoothstep(.22,.52,y)))*smoothstep(-.09,.045,p.y);
        sum+=trans*(alpha*scatter+ds*rig.y*hot*vec3f(2.7,.745,.091));
        trans*=1.-alpha;
    }
    return vec4f(sum,trans);
}
