// Include radiance_grid and bind Radiance as a read-only array<u32>.
// Input coordinates are in cells of the finest level of the selected grid.
fn rgTap(i:u32)->vec4f {return rgDecode(Radiance[i]);}
fn rgSlab(base:u32,pitch:u32,f:vec2f)->vec4f {
    return mix(mix(rgTap(base),rgTap(base+1u),f.x),
               mix(rgTap(base+pitch),rgTap(base+pitch+1u),f.x),f.y);
}
fn rgSample(grid:u32,level:u32,p:vec3f)->vec4f {
    let size=rgSize(level);
    let q=p/f32(1u<<level)-.5;
    if any(q<vec3f(0.)) || any(q>=vec3f(size)-1.) {return vec4f(0.);}
    let base=rgBase(grid,level)+rgIndex(size,vec3u(q));
    let f=fract(q);
    return mix(rgSlab(base,size.x,f.xy),rgSlab(base+size.x*size.y,size.x,f.xy),f.z);
}

// A smaller cell must not shorten the reach of the reflection. The same
// surface point is expressed in the selected grid and its next coarser
// neighbour. ratio converts distances in fine cells to outer cells.
struct RgProbe { grid:u32, cell:vec3f, outer:vec3f, ratio:f32 }

// Integrate reflected radiance and blocked solid angle together. The
// result replaces only the covered part of the far field. The traced
// half angle follows the projected width of the microfacet distribution.
fn rgGlossy(q:RgProbe,normal:vec3f,ray:vec3f,alpha:f32)->vec4f {
    let slope=.084+2.12*alpha;
    let hit=dot(normal,ray);
    if hit<=-.14 {return vec4f(0.);}
    var grid=q.grid;
    var origin=q.cell+normal*1.09;
    let direction=normalize(ray+normal*max(0.,.035-hit));
    var sum=vec4f(0.);
    var t=1.08;
    // Only unblocked rays need the outer segment. Continue at the last
    // covered distance, with the old transmittance, to avoid seeing the
    // same near wall twice. No extra work for a distant camera.
    for(var k=0;k<19;k++){
        if k==13 {
            if grid==0u {break;}
            grid-=1u;
            t*=q.ratio;
            origin=q.outer+normal*1.09;
        }
        let diameter=clamp(t*slope,1.,8.);
        let level=log2(diameter);
        let small=u32(level);
        let center=origin+direction*t;
        if any(center<vec3f(.5)) || any(center>=vec3f(RG_SIZE)-.5) {
            if k>=13 || grid==0u {break;}
            k=12;
            continue;
        }
        var light=rgSample(grid,small,center);
        if fract(level)>.002 {
            light=mix(light,rgSample(grid,small+1u,center),fract(level));
        }
        // Suppress self-intersections of an opening cone near tangency.
        let vis=smoothstep(.33,1.21,(1.09+max(.035,hit)*t)/diameter);
        sum+=(1.-sum.a)*vis*light;
        if sum.a>.972 {break;}
        t+=diameter*.94;
    }
    return sum*smoothstep(-.14,.035,hit);
}

// Four equal azimuths on a cosine-weighted hemisphere, each using the
// footprint of its patch. The second layer fills the remaining solid
// angle. The tangent is fixed on the object to avoid screen-space noise.
fn rgDiffuse(q:RgProbe,n:vec3f,tangent:vec3f)->vec4f {
    let u=tangent;
    let v=cross(n,u);
    var sum=vec4f(0.);
    for(var i=0u;i<4u;i++){
        let axis=select(u,v,i>=2u)*select(1.,-1.,(i&1u)==1u);
        let d=.68*axis+.7332*n;
        let near=rgSample(q.grid,1u,q.cell+n*1.19+d*2.48);
        let far=rgSample(q.grid,3u,q.cell+n*3.83+d*8.2);
        var beam=near+(1.-near.a)*far;
        if q.grid>0u && beam.a<.96 {
            beam+=(1.-beam.a)*rgSample(q.grid-1u,3u,q.outer+n*3.83+d*8.2);
        }
        sum+=beam;
    }
    return .25*sum;
}
