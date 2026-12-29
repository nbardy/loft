// A sand triangle one metre away covers only x>=1/2. Behind it
// another surface must be found when the first intersection is cut.
@group(1) @binding(0) var<storage,read_write> Planes:array<vec4u>;
@group(1) @binding(0) var<storage,read_write> Coverage:array<vec4f>;
@group(1) @binding(1) var<storage,read> Tree:array<vec4u>;
fn bvhRow(i:u32)->vec4u {return Tree[i];}
{{TRACE}}
@compute @workgroup_size(1) fn build(){
    Planes[0]=vec4u(1,0,0,0);
    Planes[1]=vec4u(bitcast<vec3u>(vec3f(0,0,1)),0x80000003u);
    Planes[2]=vec4u(bitcast<vec3u>(vec3f(1,1,2)),0x80000902u);
    for(var j=0u;j<2u;j++){
        let p=vec3f(0.,0.,1.+f32(j));
        Planes[3u+3u*j]=vec4u(bitcast<vec3u>(p),0u);
        Planes[4u+3u*j]=vec4u(bitcast<vec3u>(p+vec3f(1,0,0)),1u);
        Planes[5u+3u*j]=vec4u(bitcast<vec3u>(p+vec3f(0,1,0)),2u);
    }
    Planes[9]=vec4u(bitcast<vec3u>(vec3f(-1,1,-1)),0u);
    Planes[10]=vec4u(bitcast<vec3u>(vec3f(1)),0u);
}
@compute @workgroup_size(3) fn probe(@builtin(global_invocation_id) id:vec3u){
    let o=vec3f(.25+.25*f32(id.x),.125,0.);
    let d=vec3f(0,0,1);
    let hit=intersectMesh(o,d,0.,3.,false);
    let sun=intersectMesh(o,d,0.,1.5,true);
    Coverage[id.x]=vec4f(hit.t,hit.uv,f32(sun.tri));
}
