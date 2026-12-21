// This is an instantaneous optical field. It never writes into the bed.
fn add_cloud(cell:u32,units:u32){atomicAdd(&DustDensity[cell],units);}
{{MASS}}
fn suspend(p:vec3f,mass:f32,layer:u32){
    if {{CLOUDS}}().x<=0. {return;}
    let flag=2u*CLOUD_CELLS+layer;
    if atomicLoad(&DustDensity[flag])==0u {atomicStore(&DustDensity[flag],1u);}
    deposit_cloud(p,mass,layer);
}
