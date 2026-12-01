// SPDX-License-Identifier: Apache-2.0
{{LIBRARY}}
const TAU=6.2831853;
fn hash_u(v:u32)->u32 {
    var h=v^(v>>16u); h*=0x7feb352du; h^=h>>15u; h*=0x846ca68bu; return h^(h>>16u);
}
fn unit(v:u32)->f32 {return f32(hash_u(v)>>8u)/16777216.;}
fn yaw(a:f32)->vec4f {return vec4f(0,sin(.5*a),0,cos(.5*a));}
struct Vtx { p:vec3f,n:vec3f,uv:vec2f }
fn tri(a:Vtx,b:Vtx,c:Vtx)->Triangle {
    return Triangle(a.p,pack2x16unorm(a.uv),b.p,pack2x16unorm(b.uv),c.p,pack2x16unorm(c.uv),
        vec4u(pack_normal(a.n),pack_normal(b.n),pack_normal(c.n),0u));
}
fn rock_point(face:u32,uv:vec2f)->Vtx {
    let v=uv*2.-1.;
    var c=array<vec3f,6>(vec3f(v.x,1,-v.y),vec3f(v.x,-1,v.y),vec3f(1,v.y,-v.x),
        vec3f(-1,v.y,v.x),vec3f(v.x,v.y,1),vec3f(-v.x,v.y,-1))[face];
    let n=normalize(c); let p=mix(c,n,.71);
    let d=1.+.073*sin(3.7*n.z+2.9*n.y)*cos(3.2*n.x-1.7*n.y)+.042*sin(6.2*n.x+4.2*n.y);
    return Vtx(p*d+vec3f(.09*n.y,.085*n.x-.052*n.z,0),n,uv);
}
fn rock_triangle(i:u32)->Triangle {
    let cell=i/2u; let f=cell/36u; let uv=vec2f(vec2u(cell%6u,(cell/6u)%6u))/6.;
    let a=rock_point(f,uv); let b=rock_point(f,uv+vec2f(1./6.,0));
    let c=rock_point(f,uv+vec2f(1./6.)); let d=rock_point(f,uv+vec2f(0,1./6.));
    if i%2u==0u {return tri(a,b,c);} return tri(a,c,d);
}
// Four triangles per keeled blade. Both the midrib and the arch change depth.
fn blade(root:vec3f,axis:vec3f,side:vec3f,bow:vec3f,j:u32)->Triangle {
    let n=normalize(cross(side,axis));
    let a=Vtx(root,n,vec2f(.5,0)); let tip=Vtx(root+axis,n,vec2f(.5,1));
    let mid=root+.48*axis+bow;
    let l=Vtx(mid-side,normalize(n-.28*normalize(side)),vec2f(0,.48));
    let r=Vtx(mid+side,normalize(n+.28*normalize(side)),vec2f(1,.48));
    let m=Vtx(mid+.34*length(side)*n,n,vec2f(.5,.48));
    switch j {case 0u:{return tri(a,l,m);}case 1u:{return tri(l,tip,m);}case 2u:{return tri(a,m,r);} default:{return tri(m,tip,r);}}
}
fn moss_triangle(i:u32)->Triangle {
    let k=i/4u; let h=f32(k)/8.; let a=f32(k)*2.39996; let out=vec3f(cos(a),0,sin(a));
    return blade(vec3f(0,h*.56,0),out*(.48-.31*h)+vec3f(0,.47+.12*h,0),
        .105*vec3f(-out.z,0,out.x),vec3f(0,.095,0),i%4u);
}
fn stem(t:f32)->vec3f {return vec3f(.09*t*t,1.85*t-1.32*t*t,1.55*t*t+.12*t);}
fn fern_triangle(i:u32)->Triangle {
    if i<112u {
        let k=i/4u; let t=.045+.9*f32(k/2u)/14.; let side=select(-1.,1.,k%2u==0u);
        let l=(.18+.31*sin(3.14159*t))*(1.-.65*t);
        return blade(stem(t),vec3f(side*l,.08-.13*t,.24*l+.06),vec3f(0,.012,.15*l),
                     vec3f(0,.045,0),i%4u);
    }
    let k=i-112u; let t=f32(k/2u)/14.; let t1=t+1./14.; let n=vec3f(0,1,0);
    let s=vec3f(.012*(1.1-t),0,0); let s1=vec3f(.012*(1.1-t1),0,0);
    let a=Vtx(stem(t)-s,n,vec2f(0,t)); let b=Vtx(stem(t)+s,n,vec2f(1,t));
    let c=Vtx(stem(t1)+s1,n,vec2f(1,t1)); let d=Vtx(stem(t1)-s1,n,vec2f(0,t1));
    if k%2u==0u{return tri(a,b,c);}return tri(a,c,d);
}
fn big_rock(k:u32)->Instance {
    let p=array<vec3f,4>(vec3f(-.55,.005,-.15),vec3f(-2.5,-.13,-1.92),vec3f(1.8,-.1,-2.95),vec3f(-3.05,-.16,1.5))[k];
    let s=array<vec3f,4>(vec3f(1.55,.82,1.13),vec3f(1.34,.62,1.04),vec3f(1.19,.48,.69),vec3f(.88,.46,.72))[k];
    return instance_of(p,yaw(f32(k)*1.1-.21),s,0u,k);
}
@compute @workgroup_size(64) fn habitat(@builtin(global_invocation_id) gid:vec3u) {
    let i=gid.x;
    if TlasReady[0]!=0u {return;}
    if i==0u {
        TlasDomain[0]=vec4f(-8,-.65,-8,0);TlasDomain[1]=vec4f(8,1.6,8,0);
        BlasPrototypes[0]=vec4u(0,432,0,128);BlasPrototypes[1]=vec4u(432,32,256,8);BlasPrototypes[2]=vec4u(464,140,272,64);
    }
    if i<432u {BlasTriangles[i]=rock_triangle(i);}
    else if i<464u {BlasTriangles[i]=moss_triangle(i-432u);}
    else if i<604u {BlasTriangles[i]=fern_triangle(i-464u);}
    if i<4u {TlasInstances[i]=big_rock(i);return;}
    let k=hash_u(i);let a=unit(k+1u);let b=unit(k+2u);let c=unit(k+3u);let d=unit(k+4u);
    if i<92000u {
        let rock=big_rock(select(0u,1u+k%3u,d>.58));
        var face=0u; var uv=vec2f(a,b);
        if c>.71 {face=2u+k%4u;uv.y=mix(.25+.16*sin(6.4*a+f32(face))+.09*cos(13.*a),1.,sqrt(b));}
        let cell=min(vec2u(uv*6.),vec2u(5)); let f=fract(uv*6.);
        let upper=f.y>f.x;
        let tr=rock_triangle(72u*face+2u*(cell.x+6u*cell.y)+u32(upper));
        let bc=select(vec2f(f.x-f.y,f.y),vec2f(f.x,f.y-f.x),upper);
        let p=tr.a+(tr.b-tr.a)*bc.x+(tr.c-tr.a)*bc.y;
        let root=rock.translation+rotate_q(rock.q,p*rock.scale);
        let n=normalize(rotate_q(rock.q,cross(tr.b-tr.a,tr.c-tr.a)*rock.inverse_scale));
        let tilt=normalize(vec4f(n.z,0,-n.x,1.+n.y));
        let spin=yaw(TAU*unit(k+19u)); let q=vec4f(tilt.w*spin.xyz+spin.w*tilt.xyz+cross(tilt.xyz,spin.xyz),tilt.w*spin.w-dot(tilt.xyz,spin.xyz));
        let colony=sin(5.3*root.x+1.8*root.z)+.65*cos(7.1*root.z-2.*root.x)+.27*sin(16.*root.x);
        let damp=smoothstep(.10,.47,root.y+.13*sin(5.*root.x-2.1*root.z)+.07*sin(11.*root.z));
        let size=(.032+.040*c)*(.08+damp*smoothstep(-.82,.54,colony));
        if i%97u==0u && face==0u && colony>.22 {
            TlasInstances[i]=instance_of(root,q,vec3f(.13+.20*d),2u,k);
        } else {
            TlasInstances[i]=instance_of(root,q,vec3f(size),1u,k);
        }
    } else {
        let p=(vec2f(a,b)-.5)*mix(vec2f(15.5,15.),vec2f(32.,38.),smoothstep(.76,1.,unit(k+37u)));
        let shoal=smoothstep(-.35,.92,sin(1.36*p.x+.88*p.y)+.74*cos(2.17*p.y-.34*p.x));
        let r=.016+(.040+.091*shoal)*c*c+(.08+.20*shoal)*pow(c,19.);
        TlasInstances[i]=instance_of(vec3f(p.x,-.40+.09*sin(1.1*p.y+.7*p.x),p.y),yaw(TAU*d),vec3f(r*(1.+.65*d),r*.69,r),0u,k);
    }
}
@vertex fn screen(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
    return vec4f(array<vec2f,3>(vec2f(-1,-1),vec2f(3,-1),vec2f(-1,3))[i],0,1);
}
fn finite3(v:vec3f)->bool {return all((bitcast<vec3u>(v)&vec3u(0x7f800000u))!=vec3u(0x7f800000u));}
fn slate(p:vec3f,seed:f32)->vec3f {
    let strata=dot(p,vec3f(3.6,9.4,1.6))+.39*sin(4.*p.z+1.8*p.x)+.14*cos(11.*p.x);
    let band=.5+.5*cos(TAU*strata+.55*sin(27.*p.z+14.*p.y));
    let seam=pow(band,19.)*smoothstep(-.36,.41,sin(2.4*p.x+6.*p.z+seed));
    let grain=.5+.5*sin(163.*p.x+177.*p.z+4.*sin(38.*p.y))*cos(199.*p.y+32.*p.x);
    return mix(vec3f(.14,.127,.10),vec3f(.27,.286,.26),seed)*(.74+.23*grain+.065*band)+seam*vec3f(.055,.062,.056);
}
fn water_slope(p:vec2f)->vec2f {
    // Capillary waves advected around the upstream nose of the main stone.
    let q=p-vec2f(-.5,-.2); let radius=max(.06,length(q*vec2f(.7,1)));
    let wake=exp(-.65*radius)*sin(28.*radius-3.*q.x);
    return vec2f(.054*cos(8.*p.x+2.*sin(2.*p.y))+.024*cos(32.*p.x+8.*p.y),
        .074*cos(14.*p.y+3.*sin(2.4*p.x))+.032*cos(30.*p.y-5.*p.x))+.064*wake*q/radius;
}
// A sparse audit bypasses both trees. It intersects world-space triangles,
// including the reflected/nonuniform normal transform implicit in their edges.
fn brute_hit(ray:Ray)->Hit {
    var best=miss(ray);let slab=slabs(ray.direction);
    for(var id=0u;id<arrayLength(&TlasInstances);id++) {
        let ins=TlasInstances[id];
        if entry_t(ray,slab,ins.box,best.t)>=1e30 {continue;}
        let proto=BlasPrototypes[ins.blas];
        for(var j=0u;j<proto.y;j++){
            var tr=BlasTriangles[proto.x+j];
            tr.a=ins.translation+rotate_q(ins.q,tr.a*ins.scale);
            tr.b=ins.translation+rotate_q(ins.q,tr.b*ins.scale);
            tr.c=ins.translation+rotate_q(ins.q,tr.c*ins.scale);
            let tuv=triangle_t(ray,tr,best.t);
            if tuv.x>=0. {
                best.t=tuv.x;best.instance_id=id;best.blas_id=ins.blas;
                best.geometric=normalize(cross(tr.b-tr.a,tr.c-tr.a));
                best.uv=unpack2x16unorm(tr.uv0)*(1.-tuv.y-tuv.z)+unpack2x16unorm(tr.uv1)*tuv.y+unpack2x16unorm(tr.uv2)*tuv.z;
            }
        }
    }
    return best;
}
@fragment fn creek(@builtin(position) pixel:vec4f)->@location(0) vec4f {
    let size=vec2f(frame.size.xy); let screen_p=(2.*pixel.xy-size)/size.y;
    let eye=vec3f(2.0,2.91,3.52);let aim=vec3f(-.32,.28,-.27);
    let fwd=normalize(aim-eye); let right=normalize(cross(fwd,vec3f(0,1,0)));
    let d=normalize(fwd+.318*(right*screen_p.x-cross(right,fwd)*screen_p.y));
    let sun=normalize(vec3f(-.65,.65,-.39)); let water_y= -.205;
    let tw=(water_y-eye.y)/d.y; let surface=eye+d*tw;
    let slope=water_slope(surface.xz); let wn=normalize(vec3f(-slope.x,1,-slope.y));
    var ray=Ray(eye,.0001,d,min(30.,tw)); var h=trace_tlas(ray);
    let submerged=h.instance_id==INVALID;
    if submerged {
        let td=refract(d,wn,1./1.333);
        ray=Ray(surface,.0001,td,(-.46-water_y)/td.y);
        h=trace_tlas(ray);
    }
    let found=h.instance_id!=INVALID;
    var p=ray.origin+ray.direction*ray.far; var n=vec3f(0,1,0);var geo=n;
    let seed=unit(h.material_seed);
    let sand=.5+.5*cos(44.*p.z+3.*sin(2.7*p.x)+1.2*cos(7.*p.x));
    var base=mix(vec3f(.056,.053,.032),vec3f(.139,.106,.054),sand);
    var gloss=.04; var expn=50.;
    if found {
        p=h.position;geo=faceForward(h.geometric,ray.direction,h.geometric);n=select(h.shading,-h.shading,dot(ray.direction,h.geometric)>0.);
        if h.blas_id==0u {
            base=slate(p,seed); let wet=1.-smoothstep(water_y,water_y+.23,p.y);
            base*=1.-.48*wet;gloss=.08+.65*wet;expn=74.;
        } else {
            let tips=smoothstep(.24,.95,h.uv.y);
            if h.blas_id==1u {
                base=mix(vec3f(.036,.073,.008),vec3f(.38,.45,.047),.13+.65*tips+.20*seed);
            } else {
                base=mix(vec3f(.018,.091,.019),vec3f(.27,.43,.071),.35*tips+.45*seed);
                base*=.82+.18*abs(cos(30.*h.uv.y+6.*abs(h.uv.x-.5)));
            }
            gloss=.09;expn=32.;
        }
    }
    let shadow=trace_tlas_any(Ray(p+geo*.00012,.00006,sun,14.));
    let light=select(1.,.0,shadow);
    let canopy_gap=.47+.53*smoothstep(-.75,.78,sin(2.6*p.x+1.31*p.z)+.76*sin(4.6*p.z-1.5*p.y));
    let sky=.5+.5*n.y; let direct=max(0.,dot(n,sun));
    let halfv=normalize(sun-ray.direction);
    var color=base*(vec3f(.22,.31,.35)*(.55+.65*sky)+vec3f(1.98,1.58,.99)*direct*light*canopy_gap);
    if found && h.blas_id!=0u {
        color+=base*vec3f(.52,.53,.15)*light*max(0.,-dot(n,sun));
    }
    color+=vec3f(1.,.89,.68)*gloss*pow(max(0.,dot(n,halfv)),expn)*light;
    if submerged {
        let refl=reflect(d,wn);let fres=.0204+.9796*pow(1.-max(0.,dot(wn,-d)),5.);
        let depth=h.t;
        let trans=exp(-depth*vec3f(3.5,1.25,.75));
        let sky_gap=smoothstep(-.20,.65,refl.y+.14*sin(13.*refl.x+3.*sin(8.*refl.z)));
        var canopy=mix(vec3f(.031,.059,.036),vec3f(.48,.71,.83),sky_gap);
        let reflected=trace_tlas(Ray(surface+vec3f(0,.0001,0),.0001,refl,12.));
        if reflected.instance_id!=INVALID {
            canopy=select(vec3f(.045,.093,.019),slate(reflected.position,unit(reflected.material_seed))*.53,reflected.blas_id==0u);
            canopy*=.48+.68*max(0.,dot(reflected.shading,sun));
        }
        let caustic=pow(.5+.5*cos(23.*p.z+4.*sin(5.*p.x)+1.4*sin(9.*p.z)),9.);
        color=mix(color*(1.+.38*caustic*light)*trans+vec3f(.018,.076,.069)*(1.-trans),canopy,fres);
        color+=vec3f(.41,.36,.27)*pow(max(0.,dot(wn,normalize(sun-d))),240.)*light;
    }
    let valid=finite3(h.position)&&finite3(h.geometric)&&finite3(h.shading)&&finite3(vec3f(h.uv,h.t))&&finite3(color);
    if !valid {return vec4f(1,0,1,1);}
    if {{AUDIT}}()>.5 {
        let idx=u32(pixel.x)+frame.size.x*u32(pixel.y);let count=arrayLength(&TlasInstances);
        if count!=106496u || trace_tlas_any(ray)!=found {return vec4f(1,0,1,1);}
        if u32(pixel.x)%191u==83u && u32(pixel.y)%149u==61u {
            let reference_hit=brute_hit(ray);
            if reference_hit.instance_id!=h.instance_id || abs(reference_hit.t-h.t)>2e-5 ||
               (found && (dot(reference_hit.geometric,h.geometric)<.999 || distance(reference_hit.uv,h.uv)>.001)) {return vec4f(1,0,1,1);}
        }
        if idx<count {
            let pair=sorted_key(idx);let prev=sorted_key(idx-min(idx,1u));
            if pair.y>=count || pair.x!=morton_of(TlasInstances[pair.y].box) {return vec4f(1,0,1,1);}
            if idx>0u && (prev.x>pair.x || (prev.x==pair.x && prev.y>=pair.y)) {return vec4f(1,0,1,1);}
            if {{AUDIT}}()>1.5 {
                let ins=TlasInstances[pair.y];
                if ins.blas>=3u || any(ins.box.hi<=ins.box.lo) || !finite3(ins.box.hi) || !finite3(ins.box.lo) {return vec4f(1,0,1,1);}
                return vec4f(vec3f(vec3u(ins.blas)==vec3u(0,1,2)),1);
            }
        }
        if !found || {{AUDIT}}()>1.5 {return vec4f(0,0,0,1);}
        return vec4f(vec3f(vec3u(h.blas_id)==vec3u(0,1,2)),1);
    }
    color*=1.19-.084*dot(screen_p,screen_p);
    color=color/(vec3f(.80)+color);
    // Swapchain performs the linear-to-sRGB transfer.
    return vec4f(max(color,vec3f(0)),1);
}
