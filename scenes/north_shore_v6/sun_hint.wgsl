{{GEOMETRY}}
{{TYPES}}
@group(1) @binding(0) var<storage,read> Patches:array<Patch>;
@group(1) @binding(1) var<storage,read> Nodes:array<Node>;
@group(1) @binding(2) var<storage,read> Leaves:array<Patch>;
@group(1) @binding(3) var<storage,read_write> SunVisibility:array<f32>;
{{RAYS}}
@compute @workgroup_size(64) fn bake(@builtin(global_invocation_id) g:vec3u){
    if SunVisibility[g.x]!=0. {return;}
    let sun=normalize(vec3f(-.69,.73,.19));let t=normalize(cross(UP,sun));let b=cross(sun,t);
    for(var i=g.x;i<arrayLength(&SunVisibility);i+=32768u){
        let p=Patches[i];var origin=.25*(p.p[0].xyz+p.p[1].xyz+p.p[2].xyz+p.p[3].xyz);
        if i>=MACRO {origin=p.p[0].xyz+select(.43*p.p[3].xyz,.003*p.p[2].xyz,i>=MOSS_START);}
        var v=0.;
        if p.n[0].w!=0. {
            for(var j=0u;j<4u;j++){
                let l=normalize(sun+.042*(t*select(-1.,1.,j%2u==0u)+b*select(-1.,1.,j>=2u)));
                v+=.25*f32(scene_hit(origin+.001*l,l,50.,true).id==EMPTY);
            }
        }
        SunVisibility[i]=1.+v;
    }
}
