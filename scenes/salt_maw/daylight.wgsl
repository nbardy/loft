@group(1) @binding(6) var<storage,read> LayerLight:array<vec4f>;
fn layer_settings()->vec4f{return {{LAYER}}();}
{{BOX}}
{{LOW}}
{{BASIS}}
{{CHART}}
struct VertexLamp { position:vec4f, axis:vec4f, albedo:vec4f, source:vec4f }
struct Node { pos:vec4f, uv:vec4f }
@group(1) @binding(0) var<storage,read_write> VertexLamps:array<VertexLamp>;
@group(1) @binding(1) var<storage,read_write> Through:array<vec4f>;
@group(1) @binding(2) var<storage,read_write> ArcExposure:array<vec4f>;
@group(1) @binding(3) var<storage,read> Shell:array<Node>;
@group(1) @binding(4) var<storage,read> QuadBvh:array<vec4u>;
@group(1) @binding(5) var<storage,read> HazeField:array<vec2u>;
fn bvhRow(i:u32)->vec4u {return QuadBvh[i];}
{{TRACE}}
fn plume()->vec4f {return {{PLUME}}();}
fn outer_cloud()->vec4f {return {{OUTER}}(frame.eye.w);}
{{GRID}}
{{VOLUME}}
@group(1) @binding(7) var<storage,read> AirFrame:array<vec4f>;
@group(1) @binding(8) var<storage,read> FineDust:array<f32>;
{{FINE_FOLD}}
{{DEPTH}}
fn rest_valves()->vec4f{return {{VALVES}}();}
fn stop_settings()->vec4f{return {{STOPS}}();}
fn stage_settings()->vec4f{return {{STAGE}}();}
{{SCORE}}
{{SUN}}
@group(1) @binding(9) var<storage,read> SandDepth:array<f32>;
{{THROUGH_SAND}}
{{ARC}}
{{SEAMLIGHT}}
{{NOISE}}
{{UPPER}}
{{SAILCLOTH}}
fn sheet_distance(p:Node,n:vec3f,d:vec3f,bias:f32)->f32 {
    let start=p.pos.xyz-bias*n;
    let h=intersectMesh(start,d,.25*bias,10.,false);
    if h.tri==0u {return 0.;}
    let a=bvhRow(h.tri);
    if a.w>=139057u {return 0.;}
    // A mouth is not solid. A ray crossing a cleft can strike the
    // opposite valve. Reject entries, grazing re-hits and distant charts.
    let q=Shell[a.w];
    let dp=q.uv.xy-p.uv.xy;
    if cos(dp.x)<.763 || abs(dp.y)>7. || h.t<.036 {return 0.;}
    let ab=bitcast<vec3f>(bvhRow(h.tri+1u).xyz)-q.pos.xyz;
    let ac=bitcast<vec3f>(bvhRow(h.tri+2u).xyz)-q.pos.xyz;
    if dot(cross(ac,ab),d)<=0. {return 0.;}
    let out=start+(h.t+.002)*d;
    if intersectMesh(out,d,.001,900.,true).tri!=0u {return 0.;}
    return h.t+bias*max(0.,-dot(n,d));
}
fn mean_colour(p:Node,land:bool)->vec3f {
    if p.pos.w>=5. {return skiff_pigment(p.pos.w,p.uv);}
    if land {return mix(vec3f(.548,.265,.107),vec3f(.36,.143,.053),smoothstep(.06,2.4,-p.uv.z));}
    let maroon=mix(vec3f(.472,.112,.057),vec3f(.219,.047,.022),smoothstep(.5,11.,p.uv.z));
    if p.pos.w< -1.5 {
        let dent={{DENTITION}}();
        let mineral=select(1.,dent.w*smoothstep(.08,.83,p.uv.w),dent.x>=0.);
        return mix(maroon,vec3f(.465,.223,.113),mineral);
    }
    let clay=mix(vec3f(.176,.077,.039),vec3f(.308,.132,.068),p.uv.w);
    return mix(clay,maroon,smoothstep(-.65,.7,-p.pos.w));
}
@compute @workgroup_size(64) fn expose_mesh(@builtin(global_invocation_id) id:vec3u){
    let ctl={{TRANSPORT}}();
    let i=id.x;
    if i<96400u {ArcExposure[i]=vec4f(0.);}
    if ctl.x<=0. || i>=220826u {return;}
    if i>=200322u && (i<209162u || Shell[i].pos.w==0.) {
        VertexLamps[i]=VertexLamp(vec4f(0.),vec4f(0.),vec4f(0.),vec4f(0.));
        Through[i]=vec4f(0.);
        return;
    }
    let c=chart_of(i);
    let p=Shell[i];
    let ground=i>=150721u && i<200322u;
    // Both copies of the longitudinal seam share the same normal.
    let wrap=p.pos.w<= -3. && (c.x==0 || c.x==8);
    let left=select(relative_to(c,-1,0),c.start+9u*u32(c.y)+7u,wrap);
    let right=select(relative_to(c,1,0),c.start+9u*u32(c.y)+1u,wrap);
    let dx=Shell[right].pos.xyz-Shell[left].pos.xyz;
    let dy=Shell[relative_to(c,0,1)].pos.xyz-Shell[relative_to(c,0,-1)].pos.xyz;
    let oriented=cross(dy,dx);
    let mag=length(oriented);
    let eps=select(select(.004,.0017,i>=209162u),.018,ground);
    let n=oriented/max(mag,1.e-9);
    let colour=mean_colour(p,ground);
    let loc=vec4f(p.pos.xyz,select(0.,1.,ground));
    // Only the portions that can see daylight need a new measurement.
    if mag<1.e-7 || (ground && stage_settings().y==0.) {
        VertexLamps[i]=VertexLamp(loc,vec4f(n,0.),vec4f(colour,0.),vec4f(0));
        Through[i]=vec4f(0.);
        return;
    }
    let sunlight=key();
    let basis=disk_frame(sunlight);
    let disc=1.-cos(ctl.z);
    let count=select(max(1u,u32(round(ctl.y))),1u,ctl.z<.0001);
    let rotation=phase_shift(i+0x7199u);
    let attenuation=exp(-curtain_depth(p.pos.xyz))*dust_visibility(p.pos.xyz,key(),mix(1.,light_at(p.pos.xyz).z,{{CLOUDS}}().x))*floor_transmittance(p.pos.xyz)*high_beam(p.pos.xyz);
    let sigma={{LIGHTING}}().y*vec3f(1.,2.39,3.78);
    // A binary depth limit appears as a dark circle in translucent tissue.
    let taper=smoothstep(-11.,-4.,p.uv.y)*(1.-smoothstep(9.5,18.5,p.uv.z));
    let tissue=i<139057u && taper>0.;
    var potential=0.;
    var lit=0.;
    var transmitted=vec3f(0);
    var distance_sum=0.;
    var exits=0.;
    for(var k=0u;k<count;k++){
        let z=1.-disc*(f32(k)+.5)/f32(count);
        let d=basis*disk_point(rotation,k,z);
        let projected=dot(d,n);
        if projected>0. {
            potential+=projected;
            let blocked=intersectMesh(p.pos.xyz+eps*n,d,.25*eps,900.,true);
            if blocked.tri==0u {lit+=projected;}
        }else if tissue {
            let path=sheet_distance(p,n,d,eps);
            if path>0. {
                transmitted+=(-projected)*exp(-sigma*path);
                distance_sum+=path;
                exits+=1.;
            }
        }
    }
    let inv=1./f32(count);
    let direct=lit*inv*attenuation;
    let arc={{ARC_LAMP}}();
    if arc.x>0. && i<96400u {
        ArcExposure[i]=warm_arc(i,p,n,eps,attenuation,direct,arc);
    }
    let trans=transmitted*inv*attenuation*taper;
    let source=vec3f(2.97,2.23,1.51)*(direct*colour+vec3f(.73,.44,.32)*trans);
    VertexLamps[i]=VertexLamp(loc,vec4f(n,eps),vec4f(colour,direct),vec4f(source,potential*inv));
    Through[i]=vec4f(trans,distance_sum/max(1.,exits));
}
