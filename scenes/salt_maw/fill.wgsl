{{VOLUME}}
@group(1) @binding(0) var<storage,read_write> Correction:array<vec4f>;
@group(1) @binding(1) var<storage,read> Swept:array<vec4f>;
@compute @workgroup_size(1) fn match_volume(){
    var sum=vec4f(0);
    for(var row=0u;row<257u;row++){sum+=Swept[row];}
    let fit=volume_scale(sum.xyz,sum.w);
    Correction[0]=vec4f(fit,sum.w,swept_at(sum.xyz,1.));
}
