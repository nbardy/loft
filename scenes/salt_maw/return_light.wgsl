// Low-order discrete angular quadrature for the second scattering event.
// Gather SUNLIT material through the local extinction. The cold sky is
// independent, so a solid in shadow cannot emit another bright shaft.
@group(1) @binding(0) var<storage,read> AirFrame:array<vec4f>;
@group(1) @binding(1) var<storage,read> SunDust:array<vec2u>;
@group(1) @binding(2) var<storage,read> BankRoll:array<vec4f>;
@group(2) @binding(0) var<storage,read_write> HazeField:array<vec2u>;
fn encode_return(v:vec2f)->u32 {return pack2x16unorm(.25*sqrt(max(v,vec2f(0))));}
@compute @workgroup_size(128)
fn diffuse_return(@builtin(global_invocation_id) id:vec3u) {
    if AirFrame[10].z<.5 || AirFrame[2].w<=0. {return;}
    let j=id.x;
    let cut=SunDust[j];
    let i=983041u+j;
    let local=unpack2x16unorm(cut.y);
    let density=bitcast<f32>(cut.x);
    if density<=0. {HazeField[i]=vec2u(0);return;}
    let cell=vec3i(i32(j%160u),i32(j/25600u),i32((j/160u)%160u));
    let scale=AirFrame[11].x*AirFrame[2].w;
    let sky=local.y;
    var fill=0.;
    // Antipodal directions. Exponentially longer segments in the diffuse
    // tail. A half step at the receiver covers the first half cell.
    let tr0=exp(-.5*density*scale);
    for(var k=0u;k<6u;k++){
        let axis=select(vec3i(0),vec3i(1),vec3u(k%3u)==vec3u(0,1,2))*select(-1,1,k<3u);
        var tr=tr0;
        var start=1;
        for(var m=0u;m<9u;m++){
            let span=1<<min(3u,m/3u);
            let v=cell+axis*(start+span/2);
            if any(v<vec3i(0)) || any(v>=vec3i(160,128,160)) {break;}
            let entry=SunDust[u32(dot(v,vec3i(1,25600,160)))];
            let tap=vec2f(bitcast<f32>(entry.x),unpack2x16unorm(entry.y).x);
            let f=1.-exp(-tap.x*scale*f32(span));
            fill+=tr*f*tap.y;
            tr*=1.-f;
            start+=span;
        }
    }
    var bounce=(1.-tr0)*local.x+fill/6.;
    if AirFrame[11].y>0. {
        // The downward path sees a sunlit bank through the same dust.
        // Use a short diffuse return, attenuated over its vertical gap.
        let bank=BankRoll[j%25600u];
        let box=AirFrame[2];
        let h=max(0.,box.y+box.w*(f32(cell.y)+.5)-bank.x);
        let tr=exp(-h*(.185+AirFrame[11].x*density));
        bounce+=.29*bank.y*tr*AirFrame[11].y*sqrt(local.x);
    }
    HazeField[i]=vec2u(encode_return(density*vec2f(1.,local.x)),
                       encode_return(density*vec2f(sky,bounce)));
}
