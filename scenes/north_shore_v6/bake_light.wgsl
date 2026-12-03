fn bake_corner_light(i:u32){
    if i<arrayLength(&CreekBed) {
        let uv=(vec2f(f32(i%256u),f32(i/256u))+.5)/vec2f(BATHYMETRY);
        let p=probe_site(uv)-UP*.06;
        var col=reflected_hit(p,-UP);
        let point=p-UP*col.w;var occlusion=0.;
        for(var k=0u;k<4u;k++){
            let a=f32(k)*1.5708+.34;let l=vec3f(.85*cos(a),.526,.85*sin(a));
            occlusion+=.25*f32(scene_hit(point+.001*l,l,min(.13,col.w),true).id!=EMPTY);
        }
        col=vec4f(col.rgb*(1.-.64*occlusion),col.w);
        CreekBed[i]=BedSample(vec4f(col.rgb,p.y-col.w),vec4f(1,0,0,0));
    }
    let mesh=Patches[i];let tag=mesh.n[0].w;
    for(var j=0u;j<4u;j++){
        if tag==0. {Visibility[i][j]=vec4f(0,0,0,1);continue;}
        let p=select(mesh.p[j].xyz,mesh.p[0].xyz+UP*.042,i>=MACRO);
        var direct=0.;var skyvis=0.;
        for(var k=0u;k<4u;k++){
            let az=.23+1.570796*f32(k);let disk=vec3f(cos(az),0,sin(az));
            let sun=normalize(vec3f(-.69,.73,.19)+.069*disk);
            let sky=normalize(UP+.78*disk);
            direct+=.25*f32(scene_hit(p+sun*.002,sun,42.,true).id==EMPTY);
            skyvis+=.25*f32(scene_hit(p+sky*.002,sky,6.,true).id==EMPTY);
        }
        let delta=firelight()-p;
        var lamp=0.;
        if dot(delta,delta)<4. {
            let l=normalize(delta);
            lamp=f32(scene_hit(p+l*.004,l,max(.001,length(delta)-.082),true).id==EMPTY);
        }
        Visibility[i][j]=vec4f(direct,skyvis,lamp,1);
        if i>=MACRO {break;}
    }
}
@compute @workgroup_size(64) fn illumination(@builtin(global_invocation_id) g:vec3u){
    if Visibility[g.x][0].w!=0. {return;}
    for(var i=g.x;i<arrayLength(&Visibility);i+=16384u){bake_corner_light(i);}
}
