@group(1) @binding(0) var<storage,read_write> HazeField:array<vec2u>;
@group(1) @binding(1) var<storage,read> AirFrame:array<vec4f>;
@group(1) @binding(2) var<storage,read> FineDust:array<f32>;
@group(3) @binding(0) var SunMap:texture_depth_2d;
fn stop_settings()->vec4f {return {{STOPS}}();}
{{SUN}}
{{SUNLIGHT}}
@group(1) @binding(3) var<storage,read_write> SunDust:array<vec2u>;
{{FINE_FOLD}}
{{DEPTH}}
fn encode(v:vec2f)->u32 {return pack2x16unorm(.25*sqrt(max(v,vec2f(0))));}
@compute @workgroup_size(128) fn light_dust(@builtin(global_invocation_id) id:vec3u){
    let box=AirFrame[2];
    if box.w<=0. {return;}
    let j=id.x;
    let i=983041u+j;
    let d=FineDust[j];
    if AirFrame[10].z>.5 {
        if d<.000001 {SunDust[j]=vec2u(0);return;}
        let pos=vec3f(vec3u(j%160u,j/25600u,(j/160u)%160u))+.5;
        var world=box.xyz+box.w*(pos-vec3f(80,0,80));
        var origin=pos;
        let fold=fold_motion();
        if fold.w>0. {
            world=dust_push(world,fold);
            origin=(world-box.xyz)/box.w+vec3f(80,0,80);
        }
        let scale=AirFrame[11].x*box.w;
        let visibility=sun_coverage(world);
        var direct=0.;
        if visibility>0. {direct=visibility*through_dust(origin,key(),scale);}
        var above=.5*d;
        for(var m=j+25600u;m<3276800u;m+=25600u){above+=FineDust[m];}
        SunDust[j]=vec2u(bitcast<u32>(d),pack2x16unorm(vec2f(direct,exp(-scale*above))));
        return;
    }
    if d<.000001 {
        HazeField[i]=vec2u(0);
        return;
    }
    let cell=vec3u(j%160u,j/25600u,(j/160u)%160u);
    let p=vec3f(cell)+.5;
    let world=box.xyz+box.w*(p-vec3f(80,0,80));
    let dir=key();
    let s={{STAGE}}().z*box.w;
    var depth=.5*d;
    for(var k=0u;k<30u;k++){
        let q=p+dir*(1.+1.67*f32(k));
        if any(q<vec3f(0)) || any(q>=vec3f(160,128,160)) || depth*s>6. {break;}
        depth+=1.67*FineDust[dot(vec3u(q),vec3u(1,25600,160))];
    }
    var over=.5*d;
    for(var n=1u;n<16u;n++){
        if cell.y+2u*n>=128u {break;}
        over+=2.*FineDust[j+51200u*n];
    }
    if AirFrame[10].x>0. {
        // Three paths through the same extinction field. Grazing sunlight
        // is attenuated more strongly than the diffuse upper hemisphere.
        let sun_tau=s*depth;
        let sky_tau=s*over;
        let lit=sun_coverage(world);
        let direct=lit*exp(-1.47*sun_tau);
        let sky_fill=exp(-.76*sky_tau);
        let broad=exp(-.31*(sun_tau+.54*sky_tau))*(.38+.62*lit);
        HazeField[i]=vec2u(encode(vec2f(d,d*direct)),encode(vec2f(d*sky_fill,d*broad)));
        return;
    }
    let beam=exp(-s*depth)*sun_coverage(world);
    let sky=exp(-s*over);
    HazeField[i]=vec2u(encode(vec2f(d,d*beam)),encode(vec2f(d*sky,d*exp(-.28*s*over))));
}
