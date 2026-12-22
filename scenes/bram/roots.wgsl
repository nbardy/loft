@group(1) @binding(0) var<storage,read> Body:array<vec4f>;
@group(1) @binding(1) var<storage,read> Reference:array<vec4f>;
@group(1) @binding(2) var<storage,read> Faces:array<f32>;
@group(1) @binding(3) var<storage,read> Groom:array<vec4f>;
@group(1) @binding(4) var<storage,read> Fibers:array<vec4f>;

@vertex fn screen(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
    return vec4f(array(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[i],0,1);
}
@fragment fn compare(@builtin(position) p:vec4f)->@location(0) vec4f {
    let h=u32(p.x)+320u*u32(p.y);
    let info=Groom[8u*h];
    let f=3u*u32(info.x);
    let a=u32(Faces[f]);
    let b=u32(Faces[f+1u]);
    let c=u32(Faces[f+2u]);
    // Use edge differences so this also checks the production barycentric formula.
    let anchor=Body[a].xyz + info.y*(Body[b].xyz-Body[a].xyz) + info.z*(Body[c].xyz-Body[a].xyz);
    let refPos=Reference[a].xyz + info.y*(Reference[b].xyz-Reference[a].xyz)
        + info.z*(Reference[c].xyz-Reference[a].xyz);
    var prev=Fibers[16u*h].xyz;
    let attached=refPos.y>0. && distance(prev,anchor)<.001 && distance(prev,refPos)<.001;
    var delta=vec3f(0.);
    var preserved=true;
    for(var i=1u;i<8u;i++){
        let q=Fibers[16u*h+2u*i].xyz;
        let d=Groom[8u*h+i].xyz;
        let expected=distance(d,delta);
        preserved=preserved && expected>0. && abs(distance(q,prev)-expected)<.001;
        prev=q;
        delta=d;
    }
    return vec4f(select(1.,0.,attached),select(0.,1.,attached && preserved),
                  select(1.,0.,preserved),1.);
}
