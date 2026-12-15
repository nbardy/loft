{{VIEW}}
{{GEOMETRY}}
struct LightPair { a:u32, b:u32, response:u32 }
@group(1) @binding(5) var<storage,read> Transfer:array<LightPair>;
@group(1) @binding(6) var<storage,read> Stock:array<u32>;
@group(1) @binding(7) var<storage,read> Gas:array<vec4f>;
@group(3) @binding(0) var KeyDepth:texture_depth_2d;
@group(3) @binding(1) var FineDepth:texture_depth_2d;
@group(3) @binding(2) var SceneDepth:texture_depth_2d;
var<private> coals:array<vec4f,16>;

struct Varying {
    @builtin(position) clip:vec4f,
    // At a subpixel edge the pixel center can be far outside a sliver.
    // Interpolate bounded paint and transfer at a covered point. Positions
    // stay at the center for the material derivatives.
    @location(0) P:vec3f, @location(1) N:vec3f, @location(2) @interpolate(perspective,centroid) paint:vec3f,
    @location(3) chart:vec2f, @location(4) coat:vec2f,
    @location(5) @interpolate(perspective,centroid) transferA:vec4f,
    @location(6) @interpolate(perspective,centroid) transferB:vec4f,
    @location(7) @interpolate(perspective,centroid) reactor:vec2f,
    @location(8) rest:vec3f, @location(9) restN:vec3f,
    @location(10) @interpolate(flat) hinge:vec2f,
}
fn posedDirection(i:Varying,d:vec3f)->vec3f {return direction(d,i.hinge,i.rest.z);}
fn alloy_load(i:u32)->u32 {return Stock[i];}
fn decoded(x:u32)->vec4f {
    let t=unpack4x8unorm(x);
    return vec4f(t.x,t.yzw*t.yzw);
}
fn fitting(id:u32)->Varying {
    camera();
    var i:Varying;
    if noHull() || (id>=1098954u && id<1114218u && !hangar) { i.clip=vec4f(0.,0.,-1.,1.); return i; }
    let k=Corners[id];
    let v=corner(k);
    i.rest=v.p.xyz; i.restN=v.n.xyz;
    i.chart=v.plate.xy; i.paint=v.rgb.xyz; i.coat=vec2f(v.p.w,v.n.w);
    i.P=position(v); i.hinge=vec2f(v.rgb.w,v.plate.z);
    i.N=direction(i.restN,i.hinge,i.rest.z);
    i.clip=project(i.P,{{SIGN}});
    if k>=284782u {
        i.transferA=vec4f(.83,.046,.042,.038);
        i.transferB=i.transferA;
        return i;
    }
    let load=Vessel[0].drive.x;
    let stops=vec4f(0.,.46,.92,1.);
    let first=u32(load>.46)+u32(load>.92);
    let phase=(load-stops[first])/(stops[first+1u]-stops[first]);
    let t=k+first*284782u;
    let a=Transfer[t];
    let b=Transfer[t+284782u];
    i.transferA=mix(decoded(a.a),decoded(b.a),phase);
    i.transferB=mix(decoded(a.b),decoded(b.b),phase);
    let r=unpack4x8unorm(a.response).xy;
    let s=unpack4x8unorm(b.response).xy;
    i.reactor=mix(r*r,s*s,phase);
    return i;
}
@vertex fn opaque(@builtin(vertex_index) id:u32)->Varying {return fitting(id);}
@vertex fn glazing(@builtin(vertex_index) id:u32)->Varying {return fitting(id+1114218u);}

{{STOCK_SHADER}}
{{SKY}}
{{HANGAR}}
{{GAS_SHADER}}
{{INSTRUMENTS}}
{{SURFACE}}

@fragment fn metal(i:Varying)->@location(0) vec4f {
    camera();
    return shade(i);
}
@fragment fn glass(i:Varying)->@location(0) vec4f {
    camera();
    for (var j=0u;j<16u;j++) {coals[j]=Gas[j];}
    let c=shade(i);
    // Authored alpha uses src-alpha multiplication in the runner.
    return vec4f(c.rgb/max(.00001,c.a),c.a);
}
