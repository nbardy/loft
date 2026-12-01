@compute @workgroup_size(64) fn illumination(@builtin(global_invocation_id) g:vec3u){
    let i=g.x;if Visibility[i][0].w!=0. {return;}
    if i<32768u {
        let uv=(vec2f(f32(i%128u),f32(i/128u))+.5)/vec2f(128,256);
        let p=probe_site(uv)-UP*.06;
        let col=reflected_hit(p,-UP);
        CreekBed[i]=BedSample(vec4f(col.rgb,p.y-col.w),vec4f(1,0,0,0));
    }
    let mesh=Patches[i];let tag=mesh.n[0].w;
    for(var j=0u;j<4u;j++){
        if tag==0. {Visibility[i][j]=vec4f(0,0,0,1);continue;}
        let p=mesh.p[j].xyz;
        let sun=normalize(vec3f(-.69,.73,.19));let y=normalize(vec3f(.13,1.,.19));
        let direct=f32(scene_hit(p+sun*.004,sun,42.,true).id==EMPTY);
        let skyvis=f32(scene_hit(p+y*.005,y,6.,true).id==EMPTY);
        let delta=vec3f(SHRINE.x-.032,shrine_floor()+.774,SHRINE.z+.062)-p;
        var lamp=0.;
        if dot(delta,delta)<4. {
            let l=normalize(delta);
            lamp=f32(scene_hit(p+l*.004,l,max(.001,length(delta)-.082),true).id==EMPTY);
        }
        Visibility[i][j]=vec4f(direct,skyvis,lamp,1);
    }
}
