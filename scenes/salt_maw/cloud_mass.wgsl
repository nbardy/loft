fn deposit_cloud(p:vec3f,mass:f32,layer:u32){
    let box=cloud_box(layer);
    let pos=(p-box.xyz)/box.w-.5;
    let base=vec3i(floor(pos));
    let f=fract(pos);
    for(var j=0u;j<8u;j++){
        let offset=vec3i(i32(j&1u),i32((j>>1u)&1u),i32(j>>2u));
        let cell=base+offset;
        if !voxel_in(cell) {continue;}
        let weight=select(1.-f,f,offset==vec3i(1));
        let units=u32(round(1048576.*mass*weight.x*weight.y*weight.z));
        add_cloud(layer*CLOUD_CELLS+voxel_id(cell),units);
    }
}
