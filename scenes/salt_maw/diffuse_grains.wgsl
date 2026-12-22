// Blur packet mass before erosion. The three passes alternate disjoint
// parts of the yet unwritten fine light volume. The two coarse grids and
// their sentinel remain intact for the rest of the lighting calculation.
@group(1) @binding(0) var<storage,read_write> HazeField:array<vec2u>;
@group(1) @binding(1) var<storage,read> AirFrame:array<vec4f>;
@group(1) @binding(2) var<storage,read> DustDensity:array<u32>;
const first=983041u;
const last=1474561u;
fn filter_line(i:u32,axis:u32){
    if AirFrame[2].w<=0. {return;}
    let dim=vec3u(96,64,80)[axis];
    let stride=vec3u(1,96,6144)[axis];
    let x=i32((i/stride)%dim);
    let start=select(first,last,axis==2u);
    let dest=select(first,last,axis==1u);
    let sigma=clamp(1.87*AirFrame[0].w/sqrt(AirFrame[1].w),.85,2.67);
    let origin=u32(AirFrame[3].z)*491520u;
    var mass=0.;
    var area=0.;
    var norm=0.;
    for(var j=-5;j<=5;j++){
        let k=exp(-.5*f32(j*j)/(sigma*sigma));
        norm+=k;
        if x+j<0 || x+j>=i32(dim) {continue;}
        let site=u32(i32(i)+j*i32(stride));
        if axis==0u {mass+=k*f32(DustDensity[origin+site])/1048576.;}
        else {mass+=k*bitcast<f32>(HazeField[start+site].x);}
        if AirFrame[11].y>0. {
            let source=select(start,last,axis==0u);
            area+=k*bitcast<f32>(HazeField[source+site].y);
        }
    }
    HazeField[dest+i]=bitcast<vec2u>(vec2f(mass,area)/norm);
}
@compute @workgroup_size(128) fn along_x(@builtin(global_invocation_id) id:vec3u){
    filter_line(id.x,0u);
}
@compute @workgroup_size(128) fn along_y(@builtin(global_invocation_id) id:vec3u){
    filter_line(id.x,1u);
}
@compute @workgroup_size(128) fn along_z(@builtin(global_invocation_id) id:vec3u){
    filter_line(id.x,2u);
}
