{{SAMPLES}}
{{VALUE3}}
{{UNTILE}}
@group(1) @binding(0) var AtlasAlbedoAO:texture_storage_2d<rgba16float,write>;
@group(1) @binding(1) var AtlasNormalRT:texture_storage_2d<rgba16float,write>;
@group(1) @binding(2) var<storage,read_write> SwatchReady:array<u32>;
fn unpack3(w:u32)->vec3f {return vec3f(vec3u(w,w>>8u,w>>16u)&vec3u(255));}
fn ranks(tile:u32,p:vec2i)->vec3f {
    let xy=vec2u(p)&vec2u(63);
    return (unpack3(EXEMPLAR[tile*4096u+xy.y*64u+xy.x])-127.5)/38.;
}
fn density(z:f32)->u32 {
    // Logistic approximation to the normal CDF, with exact empirical quantile lookup.
    return u32(clamp(256./(1.+exp(-1.702*z)),0.,255.));
}
fn exemplar(tile:u32,ij:vec2i)->vec3f {
    let p=(vec2f(vec2u(ij)&vec2u(511))+.5)/64.;
    let cell=vec2i(floor(p));let w=untile_weights(p);var v:array<vec3f,4>;
    for(var i=0u;i<4u;i++){
        let site=(cell+vec2i(vec2u(i&1u,i>>1u)))%vec2i(8);
        let shift=vec2i(64.*untile_offset(site+vec2i(i32(tile)*13,0)));
        v[i]=ranks(tile,ij+shift);
    }
    var color=vec3f(0);
    for(var k=0u;k<3u;k++){
        let z=hp_blend(vec4f(v[0][k],v[1][k],v[2][k],v[3][k]),w);
        let encoded=unpack3(QUANTILE[tile*256u+density(z)])[k]/255.;
        color[k]=encoded*encoded;
    }
    return color;
}
@compute @workgroup_size(8,8) fn deposit(@builtin(global_invocation_id) g:vec3u,@builtin(workgroup_id) group:vec3u){
    let flag=group.y*128u+group.x;
    if SwatchReady[flag]!=0u {return;}
    let tile=g.x/512u+2u*(g.y/512u);let ij=vec2i(g.xy%512u);
    let c=exemplar(tile,ij);let Y=vec3f(.27,.64,.09);
    // Each band perturbs the tangent normal left by the preceding height band.
    var n=vec3f(0,0,1);
    for(var k=0u;k<4u;k++){
        let dx=i32(1u<<k);let dy=vec2i(0,dx);let du=dy.yx;
        let grad=vec2f(dot(exemplar(tile,ij+du)-exemplar(tile,ij-du),Y),
                       dot(exemplar(tile,ij+dy)-exemplar(tile,ij-dy),Y));
        n=normalize(n-vec3f(grad*(2.0/f32(dx)),0));
    }
    textureStore(AtlasAlbedoAO,vec2i(g.xy),vec4f(c,1));
    textureStore(AtlasNormalRT,vec2i(g.xy),vec4f(.5+.5*n.xy,.44+.30*clamp(dot(c,Y)*2.,0,1),1));
}
@compute @workgroup_size(64) fn publish(@builtin(global_invocation_id) g:vec3u){SwatchReady[g.x]=1u;}
