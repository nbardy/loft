{{VIEW}}
{{GEOMETRY}}
{{GRID}}
{{FIELD}}
{{LAMPS}}
{{STRIP}}
{{GAS_SHADER}}
@group(1) @binding(6) var<storage,read_write> Radiance:array<atomic<u32>>;
@group(3) @binding(0) var KeyDepth:texture_depth_2d;
@group(3) @binding(1) var BulbLight:texture_2d<f32>;
@group(3) @binding(2) var BulbMean:texture_2d<f32>;
{{FILL}}

@compute @workgroup_size(128)
fn coverField(@builtin(global_invocation_id) id:vec3u) {
    let first=3u*id.x;
    if !rgActive(id.y) || first>=GLASS_START+11520u || skipGear(first) {return;}
    let a=position(corner(Corners[first]));
    let b=position(corner(Corners[first+1u]));
    let c=position(corner(Corners[first+2u]));
    let origin=fieldOrigin(id.y);
    let pitch=fieldPitch(id.y);
    rgRaster(id.y,a*pitch-origin,b*pitch-origin,c*pitch-origin,id.x+1u);
}

// Shade the winning triangle at the cell, not the triangle's centroid.
// A large sheet can straddle both sides of a moving shadow. Reproject
// the cell centre onto the sheet before comparing with the sun map.
fn fieldLight(first:u32,p:vec3f)->vec3f {
    let k=Corners[first];
    let v=corner(k);
    let a=position(v);
    let j=Corners[first+1u];
    let l=Corners[first+2u];
    let vb=corner(j);
    let vc=corner(l);
    let b=position(vb);
    let c=position(vc);
    let crossN=cross(b-a,c-a);
    let plane=crossN*inverseSqrt(max(1.e-26,dot(crossN,crossN)));
    let pos=p-plane*dot(p-a,plane);
    let kind=u32(round(v.n.w));
    let code=u32(round(v.p.w));
    // The integral of the luminous face is already evaluated analytically
    // at the receiver. Keep it as an occluder without a second emission.
    if code==164u || code==165u {return vec3f(0.);}
    if kind==1u {return bulbSample(BulbLight,pos);}
    let pigment=saturate(v.rgb.rgb);
    if kind==2u || kind==3u {
        if hangar {
            if kind==2u {return bankedBurner(pos);}
            return pow(pigment,vec3f(2.2))*2.4;
        }
        // The pod discs use blue marker paint in the old mesh. A lookup
        // of that paint here makes a violet reflection of an amber flame.
        let pod=podBurner(pos);
        if kind==3u && !pod {return markerLight(pos,pigment,code);}
        var emission=vec3f(0.);
        for(var i=0u;i<7u;i++) {
            let ray=exitRay(i);
            emission+=ray.w*exhaustLight(pos,vec3f(ray.xy,-ray.z),pigment,pod);
        }
        return emission;
    }
    let paint=pow(pigment,vec3f(2.2));
    if code==148u {return vec3f(.04,.29,.38)*bus;}

    // A triangle can have a lit corner and two corners under a lip. A
    // single vertex lookup at every cell left its diagonal in reflections.
    let inv=1./max(1.e-25,dot(crossN,crossN));
    let u=dot(cross(pos-a,c-a),crossN)*inv;
    let t=dot(cross(b-a,pos-a),crossN)*inv;
    let w=max(vec3f(0.),vec3f(1.-u-t,u,t));
    let weights=w/(w.x+w.y+w.z);
    let n0=v.n.xyz*weights.x+vb.n.xyz*weights.y+vc.n.xyz*weights.z;
    let normal=direction(normalize(select(plane,n0,dot(n0,n0)>.001)),vec2f(v.rgb.w,v.plate.z),v.p.z);
    let ba=posedLight(k);
    let bb=posedLight(j);
    let bc=posedLight(l);
    let bake=Lighting(ba.front*weights.x+bb.front*weights.y+bc.front*weights.z,
        ba.rear*weights.x+bb.rear*weights.y+bc.rear*weights.z,
        ba.lamp*weights.x+bb.lamp*weights.y+bc.lamp*weights.z);
    let access=vec2f(bake.front.x,bake.rear.x);
    let n=select(normal,-normal,access.y>access.x);
    let ao=max(access.x,access.y);
    let q=sunFrame*(pos+n*.0027);
    let uv=q.xy*vec2f(.5,-.5)/2.72+.5;
    let size=vec2i(textureDimensions(KeyDepth));
    let pixel=clamp(vec2i(uv*vec2f(size)),vec2i(0),size-1);
    let shadow=textureLoad(KeyDepth,pixel,0);
    let light=smoothstep(-.00032,.00015,shadow-(.49975-.125*q.z));
    let key=select(vec3f(3.9,4.4,4.75),vec3f(.86,.931,1.),hangar);
    let sky=mix(vec3f(.14,.18,.19),vec3f(.105,.153,.216),.5+.5*n.y);
    let hot=vec3f(0.,0.,clamp(pos.z,-1.98,-1.53))-pos;
    let d2=max(.084,dot(hot,hot));
    let glow=select(bake.lamp.x,bake.lamp.y,access.y>access.x);
    let lamp=bulbSample(BulbMean,vec3f(pos.xy,pos.z+hot.z))*(.077/d2)
        *saturate(dot(n,hot)*inverseSqrt(d2))*saturate(5.*glow+.05*ao);
    let sun=key*(.31831*light*saturate(dot(n,sunDir)));
    var service=vec3f(0.);
    if pos.y>.04 && pos.z>-.53 && pos.z<2.03 {
        let rect=workLight(pos,n);
        let area=4.*cross(rect.u,rect.v);
        let d=rect.offset;
        let range2=max(1.e-6,dot(d,d));
        // Projected area divided by squared range. Soften to a hemisphere
        // as the cell nears the bulb. This term illuminates adjacent metal.
        let projected=max(0.,-dot(area,d))*max(0.,dot(n,d));
        service=rect.energy*projected/(3.141593*range2*range2+projected);
    }
    // Direction-independent secondary radiance. Keep conductor colour,
    // with a broad response instead of tracing a second specular path.
    let copper=(code==154u || code==119u || (code==115u && v.rgb.r>1.25*v.rgb.b));
    let metal=(code>=115u && code<=131u) || code==152u || code==160u;
    let albedo=select(paint,select(.65*paint+.095,vec3f(.53,.234,.085),copper),metal || copper);
    let indirect=select(bake.front.yzw,bake.rear.yzw,access.y>access.x);
    return albedo*(sun+(.2+.8*ao)*sky+lamp+service+.48*indirect);
}

@compute @workgroup_size(128)
fn lightField(@builtin(global_invocation_id) id:vec3u) {
    if !rgActive(id.y) {return;}
    let index=rgBase(id.y,0u)+id.x;
    let tag=atomicLoad(&Radiance[index]);
    if tag==0u {return;}
    let coverage=f32(tag>>24u)/255.;
    let cell=vec3u(id.x%RG_SIZE.x,(id.x/RG_SIZE.x)%RG_SIZE.y,id.x/(RG_SIZE.x*RG_SIZE.y));
    let pos=(vec3f(cell)+.5+fieldOrigin(id.y))/fieldPitch(id.y);
    let rgb=fieldLight(3u*((tag&0xffffffu)-1u),pos);
    atomicStore(&Radiance[index],rgEncode(vec4f(rgb*coverage,coverage)));
}
