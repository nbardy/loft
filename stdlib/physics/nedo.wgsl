// SPDX-License-Identifier: Apache-2.0
// Forward equations from zhojyu/nedo 7fdfb8c, nedo/nn/network.py.
// One vertex per workgroup, one lane per channel. Checkpoint order is
// validated before upload. The CPU owns the energy, pins and acceptance.
@group(1) @binding(0) var<storage,read> Weights:array<f32>;
@group(1) @binding(1) var<storage,read> Features:array<f32>;
@group(1) @binding(2) var<storage,read> Encoded:array<vec2f>;
@group(1) @binding(3) var<storage,read> Neighbors:array<f32>;
@group(1) @binding(4) var<storage,read> Hidden:array<f32>;
@group(2) @binding(0) var<storage,read_write> OutEncoding:array<vec2f>;
@group(2) @binding(1) var<storage,read_write> OutHidden:array<f32>;
@group(2) @binding(2) var<storage,read_write> Predictions:array<vec4f>;
var<workgroup> x:array<f32,384>;
var<workgroup> moments:vec2f;

fn dense(row:u32, cols:u32, matrix:u32, bias:u32)->f32 {
    var sum=Weights[bias+row];
    for(var k=0u;k<cols;k++){
        sum+=Weights[matrix+row*cols+k]*x[k];
    }
    return sum;
}
fn silu(v:f32)->f32 {return v/(1.+exp(-v));}
fn gelu(v:f32)->f32 {
    // Abramowitz & Stegun 7.1.26 for erf, since the checkpoint uses exact GELU.
    let z=abs(v)*.707106781;
    let t=1./(1.+.3275911*z);
    let p=t*(.254829592+t*(-.284496736+t*(1.421413741+t*(-1.453152027+t*1.061405429))));
    return .5*v*(1.+sign(v)*(1.-p*exp(-z*z)));
}
fn normalize_layer(i:u32,v:f32,weight:u32,bias:u32)->f32 {
    workgroupBarrier();
    x[i]=v;
    workgroupBarrier();
    if i==0u {
        var mean=0.;
        for(var k=0u;k<96u;k++){mean+=x[k];}
        mean/=96.;
        var variance=0.;
        for(var k=0u;k<96u;k++){let d=x[k]-mean; variance+=d*d;}
        moments=vec2f(mean,inverseSqrt(variance/96.+1e-5));
    }
    workgroupBarrier();
    return (v-moments.x)*moments.y*Weights[weight+i]+Weights[bias+i];
}
@compute @workgroup_size(96)
fn encode(@builtin(workgroup_id) group:vec3u,@builtin(local_invocation_index) i:u32) {
    let node=group.x;
    if i<9u {x[i]=Features[node*9u+i];}
    workgroupBarrier();
    let first=silu(dense(i,9u,0u,864u));
    workgroupBarrier();
    x[i]=first;
    workgroupBarrier();
    let raw=dense(i,96u,960u,10176u);
    let norm=normalize_layer(i,raw,10272u,10368u);
    OutEncoding[node*96u+i]=vec2f(raw,norm);
}
@compute @workgroup_size(96)
fn graph_block(@builtin(workgroup_id) group:vec3u,@builtin(local_invocation_index) i:u32) {
    let node=group.x;
    let count=u32(Neighbors[node*9u]);
    var mean=0.;
    for(var k=0u;k<count;k++){
        let j=u32(Neighbors[node*9u+k+1u]);
        mean+=Encoded[j*96u+i].y;
    }
    x[i]=mean/f32(max(1u,count));
    workgroupBarrier();
    let residual=Encoded[node*96u+i].x+dense(i,96u,10464u,19680u);
    let norm=normalize_layer(i,residual,19776u,19872u);
    workgroupBarrier();
    x[i]=norm;
    workgroupBarrier();
    var expansion:array<f32,4>;
    for(var k=0u;k<4u;k++){
        expansion[k]=gelu(dense(i+96u*k,96u,19968u,56832u));
    }
    workgroupBarrier();
    for(var k=0u;k<4u;k++){x[i+96u*k]=expansion[k];}
    workgroupBarrier();
    let result=residual+dense(i,384u,57216u,94080u);
    let final_norm=normalize_layer(i,result,94176u,94272u);
    OutHidden[node*96u+i]=final_norm;
}
@compute @workgroup_size(96)
fn predict(@builtin(workgroup_id) group:vec3u,@builtin(local_invocation_index) i:u32,
           @builtin(num_workgroups) grid:vec3u) {
    let node=group.x;
    let n=grid.x-1u;
    let global_head=node==n;
    if global_head {
        var sum=0.;
        for(var k=0u;k<n;k++){sum+=Hidden[96u*k+i];}
        x[i]=sum/f32(n);
    } else {
        x[i]=Hidden[96u*node+i];
    }
    workgroupBarrier();
    let a=silu(dense(i,96u,select(94368u,103971u,global_head),select(103584u,113187u,global_head)));
    workgroupBarrier();
    x[i]=a;
    workgroupBarrier();
    if i==0u {
        var h=vec3f(0.);
        for(var k=0u;k<3u;k++){
            h[k]=dense(k,96u,select(103680u,113283u,global_head),select(103968u,113571u,global_head));
        }
        Predictions[node]=vec4f(select(tanh(h),2.*tanh(h*.5)-1.,global_head),1.);
    }
}
