{{VIEW}}
@group(1) @binding(3) var<storage,read_write> Gas:array<vec4f>;

// Two rings of eight solid angles. Stable sector identity avoids popping
// between similarly bright sources. Sum in sprite order on every device.
@compute @workgroup_size(16)
fn cluster(@builtin(local_invocation_index) sector:u32) {
    var sum=vec4f(0.);
    for(var i=0u;i<Vessel[0].draw.y;i++) {
        let fly=Sprites[i];
        let p=fly.posGlow.xyz;
        let energy=fly.posGlow.w*(1.-fly.velocityEscape.w);
        if energy<=.001 {continue;}
        let angle=(atan2(p.y,p.x)+3.14159265)*(4./3.14159265);
        let cell=(u32(angle)&7u)+select(0u,8u,length(p.xy)>.16);
        if sector==cell { sum+=vec4f(p,1.)*energy; }
    }
    Gas[sector]=vec4f(sum.xyz/max(sum.w,.000001),1.-exp(-sum.w*.68));
}
