{{CANOPY}}
{{WATER}}
{{SITE}}
{{ECOLOGY}}
struct HydroScratch {site:vec4f,flux:vec4f,updated:vec4f}
@group(1) @binding(0) var<storage,read_write> Roots:array<vec4f>;
@group(1) @binding(1) var<storage,read_write> Habitat:array<EcoCell>;
@group(1) @binding(2) var<storage,read_write> HydroWork:array<HydroScratch>;
@group(1) @binding(5) var<storage,read_write> RockSites:array<u32>;
{{STAND}}
{{WEATHER}}
@compute @workgroup_size(256) fn ground(@builtin(local_invocation_index) i:u32) {
    if Habitat[0].cover.w>0. {return;}
    if i==0u {
        let eye=vec3f(-.21,2.29,4.65);let forward=normalize(vec3f(0,-1.,-6.25));
        var weight:array<f32,112>;var total=0.;
        for(var k=0u;k<112u;k++){
            let r=rock_shape(k);let d=r.xyz-eye;let depth=dot(d,forward);
            let in_frame=depth>.0 && abs(d.x)<depth*.72+r.w && abs(dot(d,cross(vec3f(1,0,0),forward)))<depth*.4+r.w;
            weight[k]=r.w*r.w*select(.025,1.,in_frame)/max(2.,dot(d,d));
            total+=weight[k];
        }
        var sum=0.;for(var k=0u;k<112u;k++){RockSites[k]=u32(round(3072.*sum/total));sum+=weight[k];}
        RockSites[112]=3072u;
    }
    bake_habitat(i); place_stems(i);
    // The stand generator samples the floodplain. Put the two stems in the
    // active channel up on the cut bank and leave the bend open to the sky.
    storageBarrier();
    if i==5u || i==6u || i==17u {
        var bank=vec2f(-3.64,-2.69);
        if i==6u {bank=vec2f(2.34,-4.35);}
        if i==17u {bank=vec2f(-2.82,-6.14);}
        Roots[i]=vec4f(bank.x,terrain(bank)-.10,bank.y,Roots[i].w);
    }
}
