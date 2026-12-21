{{STOCK}}
// Four release prints share the red-sensitive dye with Umber. All use
// the complete developed negative, including the sky and airborne sand.
fn release_print(p:vec3f,stock_id:u32)->vec3f {
    if stock_id<14u {return print_stock(p,stock_id);}
    let l=dot(p,vec3f(.25,.65,.10));
    let ochre=print_stock(p,12u);
    let low=1.-smoothstep(.09,.41,l);
    let red=smoothstep(.18,.42,p.x-p.y)*(1.-smoothstep(.55,.81,l));
    let sun=smoothstep(.49,.91,l);
    let mid=4.*l*(1.-l);
    let red_dye=red*vec3f(.062,-.026,-.021);
    switch stock_id {
        case 14u:{
            // Sienna. Preserve the red lip against a chalkier atmosphere.
            let paper=mix(ochre,p,.23+.17*sun);
            return paper+vec3f(.014,-.019,-.016)*mid-vec3f(.039,.038,.017)*low
                 +sun*vec3f(.073,.056,.038)+red_dye;
        }
        case 15u:{
            // Salt. Bleached limestone whites and a cool toe.
            let bleach=mix(ochre,vec3f(l),.19+.23*sun);
            return bleach+mid*vec3f(.052,.038,.031)+low*vec3f(-.012,.006,.046)
                 +sun*vec3f(.084,.066,.046)+1.4*red_dye;
        }
        case 16u:{
            // Cinder. Deep shoulder, darker air and a concentrated gold rim.
            let dense=print_stock(pow(p,vec3f(1.137)),12u);
            return dense+vec3f(-.047,-.04,-.019)*low+sun*vec3f(.052,.028,-.002)
                +mid*vec3f(.006,-.028,-.016)+.65*red_dye;
        }
        default:{
            // Oasis. Retain copper in the mouth against indigo shadow.
            let shadow=print_stock(p,11u);
            return mix(ochre,shadow,.63*low+.246*mid)+red_dye+sun*vec3f(.059,.045,.036);
        }
    }
}
@group(1) @binding(0) var<storage,read_write> Grade:array<u32>;
@compute @workgroup_size(64) fn bake_print(@builtin(global_invocation_id) id:vec3u){
    let i=id.x;
    if i>=35937u {return;}
    let p=vec3f(vec3u(i%33u,(i/33u)%33u,i/1089u))/32.;
    let q=vec3u(round(1023.*saturate(release_print(p,u32(round({{FILM}}().x))))));
    Grade[i]=q.x|(q.y<<10u)|(q.z<<20u);
}
