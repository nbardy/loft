// One workgroup advances the complete catchment. No-flow faces occur only
// at the four exterior boundaries, including during the biomass diffusion step.
fn adjacent(i:u32)->vec4u {
    let x=i%64u;let z=i/64u;
    return vec4u(i-min(1u,x),i+min(1u,63u-x),i-min(1u,z)*64u,i+min(1u,63u-z)*64u);
}
fn bake_habitat(lane:u32) {
    for(var i=lane;i<4096u;i+=256u){
        let xz=vec2f(-16,-25)+(vec2f(f32(i%64u),f32(i/64u))+.5)*.5;
        let h=terrain(xz);let dx=(terrain(xz+vec2f(.1,0))-terrain(xz-vec2f(.1,0)))*5;
        let dz=(terrain(xz+vec2f(0,.1))-terrain(xz-vec2f(0,.1)))*5;
        HydroWork[i].site=vec4f(h,inverseSqrt(1+dx*dx+dz*dz),open_sky(vec3f(xz.x,h,xz.y)),creek_wave(xz).x);
        Habitat[i].hydro=vec4f(.0007,.63,.48+.22*rnd(i),.06);
    }
    storageBarrier();
    for(var s=0;s<40;s++){
        for(var i=lane;i<4096u;i+=256u){
            let ns=adjacent(i);let a=Habitat[i].hydro;
            var heads:vec4f;for(var k=0u;k<4u;k++){heads[k]=HydroWork[ns[k]].site.x+Habitat[ns[k]].hydro.x;}
            HydroWork[i].flux=a.x*runoff_fraction(HydroWork[i].site.x+a.x,heads,a.x,.5,1);
        }
        storageBarrier();
        for(var i=lane;i<4096u;i+=256u){
            let ns=adjacent(i);let a=Habitat[i].hydro;let site=HydroWork[i].site;
            var total=0.0;var lap=0.0;
            for(var k=0u;k<4u;k++){
                if ns[k]!=i {total+=HydroWork[ns[k]].flux[k^1u];}
                lap+=Habitat[ns[k]].hydro.z-a.z;
            }
            let f={{STEP}}(a,total-dot(HydroWork[i].flux,vec4f(1)),lap,site.y,site.z,1+total*2000,site.x,site.w,.00012,1);
            HydroWork[i].updated=vec4f(f.wet_film,f.pore_water,f.biomass,f.tannin_stain);
            if s==39 {Habitat[i].cover=vec4f(f.scour,f.tannin_stain,site.y,1);}
        }
        storageBarrier();
        for(var i=lane;i<4096u;i+=256u){
            let u=HydroWork[i].updated;
            Habitat[i].hydro=select(u,vec4f(u.xy,HydroWork[i].site.z,u.z),s==39);
        }
        storageBarrier();
    }
}
