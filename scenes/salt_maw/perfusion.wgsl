struct SheetPoint { point:vec4f, light:vec4f }
struct Node { pos:vec4f, uv:vec4f }
struct VertexLamp { position:vec4f, axis:vec4f, albedo:vec4f, source:vec4f }
struct FirstField { sky:vec4f, body:vec4f, ground:vec4f }
@group(1) @binding(0) var<storage,read_write> SheetPoints:array<SheetPoint>;
@group(1) @binding(1) var<storage,read> Shell:array<Node>;
@group(1) @binding(2) var<storage,read> VertexLamps:array<VertexLamp>;
@group(1) @binding(3) var<storage,read> MeshFirst:array<FirstField>;
@group(1) @binding(4) var<storage,read> MeshSecond:array<vec4f>;
fn rest_valves()->vec4f{return {{VALVES}}();}
fn stage_settings()->vec4f{return {{STAGE}}();}
{{SCORE}}
@compute @workgroup_size(64) fn receive(@builtin(global_invocation_id) id:vec3u) {
    if {{STAIN}}().w<=0. {return;}
    let col=id.x%240u;
    let row=416u+id.x/240u;
    let i=row*241u+col;
    let p=Shell[i];
    let dx=Shell[row*241u+(col+1u)%240u].pos.xyz-Shell[row*241u+(col+239u)%240u].pos.xyz;
    let dy=Shell[i+241u].pos.xyz-Shell[i-241u].pos.xyz;
    let area=max(.0001,.25*length(cross(dx,dy)));
    // Match the same axial coordinate before deformation. These are
    // the outer and inner spacings of the rolled chart, 0.16 and 0.16875.
    let mate=400.-1.0546875*f32(row-416u);
    let j=u32(mate)*241u+col;
    let a=VertexLamps[j];
    let b=VertexLamps[j+241u];
    let backing=mix(a.position.xyz,b.position.xyz,fract(mate));
    let path=distance(p.pos.xyz,backing);
    let incident=mix(a.albedo.w,b.albedo.w,fract(mate));
    let lighting={{LIGHTING}}();
    let absorption=lighting.y*vec3f(.845,2.56,4.72);
    let from_back=vec3f(2.97,2.23,1.51)*incident*exp(-absorption*path);
    let first=MeshFirst[i];
    let from_front=(first.body.rgb+.83*first.ground.rgb)*saturate(lighting.w)
        +MeshSecond[i].rgb*saturate(lighting.w-1.);
    // The end of the long tongue has a soft cushion under the folds.
    // Keep the other two valves and the base less transmissive.
    let q=p.uv.x-valve_settings().z;
    let pad=pow(saturate(.5+.5*cos(q+.214)),7.);
    let inside=smoothstep(.35,2.14,p.uv.z)*(1.-smoothstep(7.,13.52,p.uv.z));
    let tissue=(.086+.914*pad)*inside*smoothstep(-8.7,-1.4,p.uv.y);
    let absorbed=(.826*from_back+.61*from_front)*vec3f(1.,.315,.166)*tissue;
    SheetPoints[id.x]=SheetPoint(vec4f(p.pos.xyz,area),vec4f(absorbed,tissue));
}
