// Inserts study fork of ../../orbital_burn/fitted-surface.wgsl for extras.loft: the
// Extra table's draws and extrasCut() (extras-place.wgsl). Shading is unchanged.
{{VIEW}}
{{GEOMETRY}}
@group(1) @binding(11) var<storage,read> Extra:array<Fitting>;
{{PLACE}}
@group(1) @binding(9) var<storage,read> Radiance:array<u32>;
@group(1) @binding(6) var<storage,read> Stock:array<u32>;
@group(1) @binding(7) var<storage,read> Gas:array<vec4f>;
@group(3) @binding(0) var KeyDepth:texture_depth_2d;
@group(3) @binding(1) var FineDepth:texture_depth_2d;
@group(3) @binding(2) var SceneDepth:texture_depth_2d;
@group(3) @binding(3) var BulbMean:texture_2d<f32>;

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
fn alloy_load(i:u32)->u32 {return Stock[i];}
fn fitting(id:u32)->Varying {
    camera();
    var i:Varying;
    if noHull() || skipGear(id) { i.clip=vec4f(0.,0.,-1.,1.); return i; }
    let k=Corners[id];
    let v=corner(k);
    i.rest=v.p.xyz; i.restN=v.n.xyz;
    i.chart=v.plate.xy; i.paint=v.rgb.xyz; i.coat=vec2f(v.p.w,v.n.w);
    i.P=position(v); i.hinge=vec2f(v.rgb.w,v.plate.z);
    i.N=cabinTurn(direction(i.restN,i.hinge,i.rest.z),i.rest);
    i.clip=project(i.P,{{SIGN}});
    let light=posedLight(k);
    i.transferA=light.front;
    i.transferB=light.rear;
    i.reactor=light.lamp;
    return i;
}
@vertex fn opaque(@builtin(vertex_index) id:u32)->Varying {return fitting(id);}
// The study's own parts (parts.js via extras.cjs): unindexed rows, opaque
// first, glass from EXTRA_GLASS. Moving groups turn in extraPlace(). A lamp
// (kind 3, code 200+i) takes its level from Lens[20+i/4][i%4].
fn extraFitting(id:u32)->Varying {
    camera();
    var i:Varying;
    let v=Extra[id];
    let group=v.plate.w;
    i.rest=v.p.xyz; i.restN=v.n.xyz;
    i.chart=v.plate.xy; i.paint=v.rgb.xyz; i.coat=vec2f(v.p.w,v.n.w);
    if v.n.w==3. && v.p.w>=200. {
        let k=u32(v.p.w)-200u;
        i.paint=v.rgb.xyz*Lens[20u+k/4u][k%4u];
    }
    i.P=extraPlace(v.p.xyz,group); i.hinge=vec2f(0.);
    i.N=extraTurn(v.n.xyz,group);
    i.clip=project(i.P,{{SIGN}});
    let still=vec4f(.83,.046,.042,.038);
    i.transferA=still; i.transferB=still; i.reactor=vec2f(0.);
    return i;
}
@vertex fn extraOpaque(@builtin(vertex_index) id:u32)->Varying {return extraFitting(id);}
@vertex fn extraGlazing(@builtin(vertex_index) id:u32)->Varying {return extraFitting(id+EXTRA_GLASS);}
@vertex fn glazing(@builtin(vertex_index) id:u32)->Varying {return fitting(id+GLASS_START);}

{{STOCK_SHADER}}
{{SKY}}
{{HANGAR}}
{{GAS_SHADER}}
{{INSTRUMENTS}}
{{FINISH}}
{{GRID}}
{{FIELD}}
{{LAMPS}}
{{STRIP}}
{{TRACE}}
{{SURFACE}}

@fragment fn metal(i:Varying)->@location(0) vec4f {
    camera();
    if extrasCut(i.rest,i.coat.x,i.coat.y,i.paint) {discard;}
    return shade(i);
}
@fragment fn glass(i:Varying)->@location(0) vec4f {
    camera();
    for (var j=0u;j<16u;j++) {coals[j]=Gas[j];}
    let c=shade(i);
    // Authored alpha uses src-alpha multiplication in the runner.
    return vec4f(c.rgb/max(.00001,c.a),c.a);
}
