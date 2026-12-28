@group(1) @binding(1) var<storage,read> ViewFrame:array<vec4f>;
fn stage_settings()->vec4f{return {{STAGE}}();}
fn finish_settings()->vec4f{return {{FINISH}}();}
fn hood_settings()->vec4f{return {{HOOD}}();}
fn structure()->vec4f{return {{STRUCTURE}}();}
fn profiles()->vec4f{return {{PROFILES}}();}
fn cloud_settings()->vec4f{return {{CLOUDS}}();}
fn country_settings()->vec4f{return {{COUNTRY}}();}
fn wind_detail()->vec3f{return {{WIND}}();}
fn lighting()->vec4f{return {{LIGHTING}}();}
fn transport()->vec4f{return {{TRANSPORT}}();}
fn dentition()->vec4f {return {{DENTITION}}();}
fn tooth_finish()->vec4f {return {{TOOTH_FINISH}}();}
fn lining_finish()->vec4f {return {{LINING}}();}
fn stain()->vec4f{return {{STAIN}}();}
fn feeding_settings()->vec4f{return {{FEEDING}}();}
fn rest_valves()->vec4f{return {{VALVES}}();}
{{SCORE}}
fn stop_settings()->vec4f{return {{STOPS}}();}
fn channel_id()->f32{return {{MODE}}();}
fn studio_settings()->vec4f{return {{RIG}}();}
fn gloss_map()->vec4f{return {{GLOSS}}();}
fn shell_rings()->vec4f{return {{RINGS}}();}
fn ring_settings()->vec2f{return {{BANDS}}();}
fn cuticle_settings()->vec2f{return {{CUTICLE}}();}
fn margin_settings()->vec4f{return {{MARGINS}}().edges;}
fn membrane_settings()->vec4f{return {{MARGINS}}().cover;}
fn reflected_sky(d:vec3f)->vec3f{return {{CANOPY}}(d);}
{{PROJECTION}}
{{CAMERA}}
{{SUN}}
struct Node { pos:vec4f, uv:vec4f }
@group(1) @binding(0) var<storage,read> Shell:array<Node>;
@group(1) @binding(2) var<storage,read> FilmState:array<vec4f>;
@group(1) @binding(3) var<storage,read> BedCut:array<f32>;
fn clearance_at(i:u32)->f32 {
    if i>=150721u && i<200322u {return BedCut[i-150721u];}
    return 1.;
}
fn stain_at(i:u32)->vec4f {
    if i>=150721u && i<200322u {return vec4f(clearance_at(i),0.,0.,0.);}
    if i>=150721u || stage_settings().x<.5 {return vec4f(0.);}
    return FilmState[i];
}
struct Fragment {
    @builtin(position) clip:vec4f,
    @location(0) pos:vec4f,
    @location(1) uv:vec4f,
    @location(2) normal:vec3f,
    @location(3) tangent:vec3f,
    @location(4) grit:vec4f,
    @location(5) row:f32,
    @location(6) local:vec2f,
    @location(7) @interpolate(flat) start:u32,
}
struct Address { start:u32, nx:u32, ny:u32, x:u32, y:u32 }
fn addr(i:u32)->Address {
    let k=i/6u;
    let d=array(vec2u(0,0),vec2u(1,0),vec2u(0,1),vec2u(1,0),vec2u(1,1),vec2u(0,1))[i%6u];
    if k<138240u {return Address(0u,240u,576u,k%240u+d.x,k/240u+d.y);}
    if k>=204800u {
        let p=k-204800u;
        return Address(209162u+81u*(p/64u),8u,8u,p%8u+d.x,(p/8u)%8u+d.y);
    }
    if k>=196608u {
        let stream=k-196608u;
        return Address(200322u+1105u*(stream/1024u),16u,64u,stream%16u+d.x,(stream/16u)%64u+d.y);
    }
    if k>=147456u {
        let idx=k-147456u;
        return Address(150721u,256u,192u,idx%256u+d.x,idx/256u+d.y);
    }
    let t=k-138240u;
    return Address(139057u+81u*(t/64u),8u,8u,t%8u+d.x,(t/8u)%8u+d.y);
}
fn locate(a:Address)->u32 {return a.start+a.y*(a.nx+1u)+a.x;}
fn hidden(a:Address)->bool{
    if a.start>=209162u {
        let ch=channel_id();
        return Shell[a.start].pos.w==0. || (ch!=0. && ch!=80. && ch!=18. && !(ch>=20. && ch<23.));
    }
    if channel_id()==80. {return a.start>=200322u;}
    // A specimen in isolation can appear to float long after burial.
    // Keep the original clean turntable and a separate contact view.
    if channel_id()==19. {return a.start!=150721u;}
    if a.start<150721u {return false;}
    if channel_id()==18. {return a.start!=150721u;}
    // Include the bed in the print mask. A specimen on black includes
    // the hidden tail, giving a false silhouette at the bottom edge.
    if (channel_id()>=20. && channel_id()<23.) || channel_id()==68. || channel_id()==88. {
        return stage_settings().y==0. || a.start!=150721u;
    }
    if stage_settings().y==0. || channel_id()!=0. {return true;}
    return a.start>=200322u && (diving() || {{CURRENT}}().x>.5 || stage_settings().w==0. || event_time()<7.03 || event_time()>10.57);
}
struct SolarDepth { @builtin(position) clip:vec4f, @location(0) clearance:f32 }
@vertex fn sun_vertex(@builtin(vertex_index) i:u32)->SolarDepth {
    let a=addr(i);
    if hidden(a) {return SolarDepth(vec4f(2,2,2,1),1.);}
    // A cutout casts a solid shadow before the fragment coverage mask.
    // The density integral now supplies that shadow along the sun ray.
    if a.start>=200322u && a.start<209162u && cloud_settings().x>0. {return SolarDepth(vec4f(2,2,2,1),1.);}
    let j=locate(a);
    return SolarDepth(key_clip(Shell[j].pos.xyz),clearance_at(j));
}
@fragment fn shadow(inlet:SolarDepth){if inlet.clearance<0. {discard;}}
@vertex fn camera_vertex(@builtin(vertex_index) i:u32)->Fragment {
    let a=addr(i);
    if hidden(a) {
        return Fragment(vec4f(2,2,2,1),vec4f(0),vec4f(0),vec3f(0,1,0),vec3f(1,0,0),vec4f(0),0.,vec2f(0),0u);
    }
    let j=locate(a);
    let pt=Shell[j];
    let stride=a.nx+1u;
    let closed=a.start==0u || pt.pos.w<= -3. || (a.start>=200322u && a.start<209162u);
    let dxp=select(j+1u,select(j,j-a.nx+1u,closed),a.x==a.nx);
    let dxm=select(j-1u,select(j,j+a.nx-1u,closed),a.x==0u);
    let dx=Shell[dxp].pos.xyz-Shell[dxm].pos.xyz;
    let dy=Shell[select(j+stride,j,a.y==a.ny)].pos.xyz-Shell[select(j-stride,j,a.y==0u)].pos.xyz;
    let tx=select(dx,vec3f(1,0,0),dot(dx,dx)<.00000001);
    let normal=cross(dy,tx);
    let safe=select(normal,vec3f(0,1,0),dot(normal,normal)<.00000001);
    let row=select(416.+pt.uv.z*5.925926,f32(a.y),a.start==0u);
    return Fragment(project(pt.pos.xyz),pt.pos,pt.uv,normalize(safe),normalize(tx),stain_at(j),row,vec2f(vec2u(a.x,a.y)),a.start);
}
{{CORE}}
{{NOISE}}
{{TISSUE}}
{{SILT}}
{{MINERAL}}
{{FLUX}}
{{MUCOSA}}
{{PLEATS}}
{{SCUTE}}
{{RUGAE}}
fn plume()->vec4f {return {{PLUME}}();}
fn outer_cloud()->vec4f {return {{OUTER}}(frame.eye.w);}
{{GRID}}
{{VOLUME}}
{{HILLS}}
{{DUNES}}
{{TRACE}}
{{REST}}
{{AREA}}
{{CARDS}}
{{DFG}}
{{BRDF}}
{{REFLECTED}}
{{MIRROR}}
{{SURFACE}}
{{SOCKET}}
