// Grid indices are material labels, even when the animal extrudes
// through the vent. A rolled rim adds distance before the return.
fn material_address(local:vec2f,mantle:bool)->vec4f {
    if !mantle {
        let pitch=vec2f(.99,.88)/8.;
        return vec4f(local*pitch,pitch);
    }
    // The crossing uses a 192 m shaft, plus nine metres of collar.
    // The early stills used 55+9. Correct position AND the differential
    // or a mark changes scale and blur at the tangent of the lip.
    let strata={{SHELL_WEAR}}();
    if local.y<400. && (strata.y>0. || strata.z>0.) && stage_settings().x>5.5 {
        return vec4f(.2048*local.x,9.+.5025*(local.y-400.),.2048,.5025);
    }
    let arc=.66*3.14159265/16.;
    let s=-55.+.16*min(400.,local.y)+arc*clamp(local.y-400.,0.,16.)+.16875*max(0.,local.y-416.);
    let dy=select(.16,select(arc,.16875,local.y>=416.),local.y>=400.);
    return vec4f(.2048*local.x,s,.2048,dy);
}
fn skin_map(f:Fragment,c:Camera,n:vec3f,v:vec3f)->SkinMap {
    let mantle=f.start==0u;
    let size=select(vec2u(8),vec2u(240,576),mantle);
    let location=clamp(f.local,vec2f(0),vec2f(size));
    let address=material_address(location,mantle);
    let cell=min(vec2u(location),size-1u);
    let rem=location-vec2f(cell);
    let stride=size.x+1u;
    let i=f.start+cell.y*stride+cell.x;
    let second=rem.x+rem.y>1.;
    let a=Shell[i+select(0u,stride+1u,second)].pos.xyz;
    let u=Shell[i+select(1u,stride,second)].pos.xyz;
    let w=Shell[i+select(stride,1u,second)].pos.xyz;
    let axes=mat2x3f(u-a,w-a)*select(1.,-1.,second);
    let dc=mat2x2f(address.z,0.,0.,address.w);
    let inv=rest_differential(n,f.tangent,axes,dc);
    // Differentiate the common off-axis projection on this triangle.
    // At macro scale dpdx of an absolute world position loses several
    // bits to cancellation and writes a grid into the specular lobe.
    let normal=cross(axes[0],axes[1]);
    let den=dot(normal,v);
    let dual=transpose(meshDual(axes[0],axes[1]));
    let scale=dot(camera_origin(c)-f.pos.xyz,c.back)/(c.focal*f32(frame.size.y));
    let x=c.right-v*(dot(normal,c.right)*den/max(1.e-29,den*den));
    let y=c.up-v*(dot(normal,c.up)*den/max(1.e-29,den*den));
    let map=dc*dual*mat2x3f(x,y)*scale;
    let big=continuum_major_axis(dot(map[0],map[0]),dot(map[0],map[1]),dot(map[1],map[1]));
    let small=abs(determinant(map))/max(big,1.e-10);
    return SkinMap(address.xy,inv,big,small,map);
}
fn chart_ramp(q:vec2f)->vec4f {
    let t=fract(q/.049152);
    return vec4f(t,.5+.5*cos(6.2831853*(t.x-t.y)),1.);
}
fn chart_meter(uv:vec2f)->vec4f {
    let a=sin(6.2831853*uv/.096);
    let b=cos(6.2831853*uv/.48);
    let lines=smoothstep(vec2f(.81),vec2f(.97),abs(a));
    let base=mix(vec3f(.09,.04,.017),vec3f(.49,.17,.052),.5+.5*b.x*b.y);
    let horizontal=mix(base,vec3f(.78,.52,.23),lines.x);
    return vec4f(mix(horizontal,vec3f(.89,.72,.55),lines.y),1.);
}
