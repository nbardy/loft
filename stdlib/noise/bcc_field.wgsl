// C² scalar field and spatial gradient, matched to the second moments of
// quintic value noise. Four independent bytes at each lattice site give
// an affine function a/2 + g·x. Its weight is (1 − |x|²)³ inside the
// unit ball. The body-centred cubic lattice is two shifted copies of Z³.
fn bcc_noise(p:vec3f,seed:u32)->vec4f {
    // For translation-averaged independent uniform [-1,1] coefficients
    // E[f²]=.08121964 and E[fx²]=.49992088 before scaling. Account
    // for the discrete byte variance in gain.
    let frequency=.769684198;
    let gain=1.40511558;
    var value=0.;
    var grad=vec3f(0.);
    for(var h=0u;h<2u;h++){
        let q=frequency*p-f32(h)*.5;
        let f=fract(q);
        let prime=vec3u(0x8da6b343u,0xd8163841u,0xcb1ab31fu);
        let cell=bitcast<vec3u>(vec3i(floor(q)))*prime;
        // Process all four XY corners of each slice in parallel.
        let x=vec4f(f.x)-vec4f(0,1,0,1);
        let y=vec4f(f.y)-vec4f(0,0,1,1);
        let start=cell.x+cell.y+cell.z+seed+h*0x9e3779b9u;
        let addr=vec4u(start)+vec4u(0,1,0,1)*prime.x+vec4u(0,0,1,1)*prime.y;
        for(var j=0u;j<2u;j++){
            let z=f.z-f32(j);
            let t=max(vec4f(0),1.-z*z-x*x-y*y);
            var k=addr+j*prime.z;
            k=(k^(k>>vec4u(16u)))*0x7feb352du;
            k=(k^(k>>vec4u(15u)))*0x846ca68bu;
            k^=k>>vec4u(16u);
            let a=vec4f(k&vec4u(255u))-127.5;
            let gx=vec4f((k>>vec4u(8u))&vec4u(255u))-127.5;
            let gy=vec4f((k>>vec4u(16u))&vec4u(255u))-127.5;
            let gz=vec4f(k>>vec4u(24u))-127.5;
            let local=.5*a+gx*x+gy*y+gz*z;
            let w=t*t*t;
            let s=-6.*t*t*local;
            value+=dot(local,w);
            grad+=vec3f(dot(gx,w)+dot(x,s),dot(gy,w)+dot(y,s),dot(gz,w)+z*dot(vec4f(1),s));
        }
    }
    return vec4f(value,frequency*grad)*(gain/128.);
}
