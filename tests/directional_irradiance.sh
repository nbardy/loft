#!/usr/bin/env bash
# Exercise the shipped shader rather than duplicating the SH math in a fixture.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p out
shader="$(mktemp out/directional-irradiance.XXXXXXXX)"
cat stdlib/lighting/directional_irradiance.wgsl - >"$shader" <<'WGSL'
// Missing the vertical moment or applying a second cosine convolution
// changes these three analytic integrals.
@group(0) @binding(0) var<storage,read> test_in:array<f32>;
@group(0) @binding(1) var<storage,read_write> test_out:array<f32>;
@compute @workgroup_size(1) fn test_directional_irradiance() {
    test_out[4]=f32(arrayLength(&test_in));
    let axis=normalize(vec3f(.2,.8,-.5));
    var sh:DiffuseSH;
    for(var k=0u;k<48u;k++){
        let w=sector_direction(k/2u,f32(k%2u));
        let t=dot(w,axis);
        let rgb=vec3f(1.,1.+t,1.+.5*(3.*t*t-1.));
        project_irradiance(&sh,w,rgb/48.);
    }
    var err=vec3f(0);
    for(var i=0u;i<50u;i++){
        let n=select(sector_direction(i/2u,f32(i%2u)),select(axis,-axis,i==49u),i>=48u);
        let t=dot(n,axis);
        let expected=vec3f(1.,1.+(2./3.)*t,1.+.125*(3.*t*t-1.));
        err=max(err,abs(diffuse_irradiance(sh,n)-expected));
    }
    let c=vec3f(.125,2.,16.);
    if any(unpack_radiance(pack_radiance(c))!=c) {test_out[0]=2.;}
    if any(err>vec3f(.00001)) {test_out[0]=1.;}
    test_out[1]=max(err.x,max(err.y,err.z));
}
WGSL
"${LOFT_BIN:-target/lab/loft}" test-gpu "$shader" --json
