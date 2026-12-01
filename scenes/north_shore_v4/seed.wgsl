{{CANOPY}}
{{WATER}}
{{SITE}}
{{ECOLOGY}}
struct HydroScratch {site:vec4f,flux:vec4f,updated:vec4f}
@group(1) @binding(0) var<storage,read_write> Roots:array<vec4f>;
@group(1) @binding(1) var<storage,read_write> Habitat:array<EcoCell>;
@group(1) @binding(2) var<storage,read_write> HydroWork:array<HydroScratch>;
@group(1) @binding(3) var<storage,read_write> SeedNodes:array<Seed>;
@group(1) @binding(4) var<storage,read_write> Attractors:array<vec4f>;
@group(1) @binding(5) var<storage,read_write> RockSites:array<u32>;
struct Seed {p:vec4f,topology:vec4f}
{{STAND}}
{{WEATHER}}
@compute @workgroup_size(256) fn ground(@builtin(local_invocation_index) i:u32) {
    if Habitat[0].cover.w>0. {return;}
    if i==0u {
        let eye=vec3f(0,2.35,4.65);let forward=normalize(vec3f(0,-1.,-6.25));
        var weight:array<f32,112>;var total=0.;
        for(var k=0u;k<112u;k++){
            let r=rock_shape(k);let d=r.xyz-eye;let depth=dot(d,forward);
            let in_frame=depth>.0 && abs(d.x)<depth*.72+r.w && abs(dot(d,cross(vec3f(1,0,0),forward)))<depth*.4+r.w;
            weight[k]=r.w*r.w*select(.025,1.,in_frame)/max(2.,dot(d,d));
            total+=weight[k];
        }
        var sum=0.;for(var k=0u;k<112u;k++){RockSites[k]=u32(round(1536.*sum/total));sum+=weight[k];}
        RockSites[112]=1536u;
    }
    bake_habitat(i); place_stems(i);
    // A rooted leader and live axillary buds compete for crown-space markers.
    if i<20u {
        let t=f32(i)/19.; let p=vec3f(.19*sin(6.*t),t*6.8,.13*sin(10.*t));
        SeedNodes[i]=Seed(vec4f(p,.7),vec4f(f32(i-min(i,1u)),1.,.019,0));
    }
    if i<192u {
        let a=f32(i%15u)*2.399963;let t=f32(i%15u)/17.;
        let r=(.30+1.7*rnd(i+612u))*(1.-.53*t);
        Attractors[i]=vec4f(cos(a)*r,1.05+t*6.-.21*r+.28*rnd(i),sin(a)*r,.8);
    }
}
