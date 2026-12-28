{{CANOPY}}
{{WATER}}
{{SITE}}
{{GEOMETRY}}
{{TYPES}}
{{FLAME}}
@group(1) @binding(0) var<storage,read> Patches:array<Patch>;
@group(1) @binding(1) var<storage,read> Nodes:array<Node>;
@group(1) @binding(2) var<storage,read> Leaves:array<Patch>;
@group(2) @binding(1) var<storage,read_write> Visibility:array<array<vec4f,4>>;
{{RAYS}}

fn bake_corner_light(i:u32){
    let mesh=Patches[i];
    for(var j=0u;j<4u;j++){
        if mesh.n[0].w==0. {Visibility[i][j]=vec4f(0,0,0,1);continue;}
        var p=mesh.p[j].xyz;
        if i>=MACRO {
            // Follow the curved rachis. Each ring has three strips. Sample just
            // outside the stem so the stem itself does not black out the sky.
            let stem=Leaves[prototype_index(mesh)*512u+3u*(2u*j+1u)];
            p=mesh.p[0].xyz+basis(mesh)*stem.p[0].xyz+UP*.006;
        }
        var direct=0.;var mask=0u;
        for(var k=0u;k<4u;k++){
            let sun=sun_ray(k);let sky=sky_ray(k);
            direct+=.25*f32(trace_forest(p+sun*.002,sun,42.,true,true).id==EMPTY);
            let open=trace_forest(p+sky*.002,sky,6.,true,true).id==EMPTY;
            mask|=u32(open)<<k;
        }
        let delta=firelight()-p;
        var lamp=0.;
        if dot(delta,delta)<4. {
            let l=safeunit(delta);
            lamp=f32(trace_forest(p+l*.004,l,max(.001,length(delta)-.082),true,true).id==EMPTY);
        }
        Visibility[i][j]=vec4f(direct,lamp,f32(mask),1);
    }
}
@compute @workgroup_size(64) fn illumination(@builtin(global_invocation_id) g:vec3u){
    if Visibility[g.x][0].w!=0. {return;}
    for(var i=g.x;i<arrayLength(&Visibility);i+=16384u){bake_corner_light(i);}
}
