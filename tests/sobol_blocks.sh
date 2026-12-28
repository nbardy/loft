#!/bin/bash
# A 256-point net is stratified in each dimension. The second net used
# to walk the first one backwards, making a longer exposure ineffective.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p out
shader="$(mktemp out/sobol-blocks.XXXXXXXX)"
cat stdlib/engines/sobol.wgsl - >"$shader" <<'WGSL'
@group(0) @binding(0) var<storage,read> test_in:array<f32>;
@group(0) @binding(1) var<storage,read_write> test_out:array<f32>;
@compute @workgroup_size(1) fn test_sobol_blocks() {
    test_out[4]=f32(arrayLength(&test_in));
    for(var dim=0u;dim<48u;dim++){
        var seen:array<u32,8>;
        var replay=true;
        for(var i=0u;i<256u;i++){
            let a=sobol(255u-i,dim,71u);
            let b=sobol(256u+i,dim,71u);
            replay=replay && a==b;
            let k=u32(b*256.);
            if k>=256u {test_out[0]=1.;return;}
            let bit=1u<<(k%32u);
            if (seen[k/32u]&bit)!=0u {test_out[0]=2.;return;}
            seen[k/32u]|=bit;
        }
        if replay {test_out[0]=3.;return;}
    }
}
WGSL
"${LOFT_BIN:-target/lab/loft}" test-gpu "$shader" --json
