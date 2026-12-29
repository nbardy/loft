{{GEOMETRY}}
{{TYPES}}
@group(1) @binding(0) var<storage,read> Patches:array<Patch>;
@group(1) @binding(1) var<storage,read> Leaves:array<Patch>;
@group(1) @binding(2) var<storage,read> Nodes:array<Node>;
@group(1) @binding(4) var SprayAtlas:texture_2d<f32>;
struct V { @builtin(position) clip:vec4f,@location(0) n:vec3f,@location(1) uv:vec2f,
    @location(2) @interpolate(flat) id:u32,@location(3) @interpolate(flat) m:u32,
    @location(4) p:vec3f,@location(5) @interpolate(flat) width:u32,@location(6) @interpolate(flat) tile:u32,
    @location(7) local:vec2f }
// A stride of four collapses the eight-sided branch ring to a diameter.
const LODS=array<vec2u,18>(
    vec2u(2,2),vec2u(2,4),vec2u(2,2),vec2u(2,2),vec2u(1,2),vec2u(2,2),
    vec2u(2,4),vec2u(2,2),vec2u(2,2),vec2u(2,1),vec2u(2,2),vec2u(1,1),
    vec2u(2,2),vec2u(1,1),vec2u(1,1),vec2u(1,1),vec2u(2,2),vec2u(1,1));
// Prefix sums of the strided charts. Submerged cobbles have no primary raster span.
const OFFSETS=array<u32,19>(0u,3072u,4416u,6720u,7872u,14528u,17984u,26176u,28864u,31648u,45088u,52768u,52768u,54880u,55504u,57040u,57200u,58928u,59198u);
const NEAR_FERNS=84u;
const SPRAY_CARDS=SPRIGS-NEAR_FERNS;
const FERN_LOD_QUADS=240u; // 24 rachis quads + 36 cambered pinnae × two wings × three bands
fn mesh_vertex(index:u32,j:u32)->V {
    var i=index;
    let c=array<vec2u,4>(vec2u(0),vec2u(1,0),vec2u(1),vec2u(0,1))[j];
    var id=0u;var n=UP;var p=vec3f(0);var uv=vec2f(c);var m=0u;var local_uv=vec2f(0);var width=0u;var tile=EMPTY;
    if i<OFFSETS[18] {
        var k=0u;while i>=OFFSETS[k+1u] {k++;}
        let grid=CHARTS[k];let stride=LODS[k];let size=grid.yz/stride;
        let local=i-OFFSETS[k];let id0=grid.x+grid.y*grid.z*(local/(size.x*size.y));
        let cell=vec2u(local%size.x,(local/size.x)%size.y)*stride+c*(stride-1u);
        let mesh=Patches[id0+cell.x+grid.y*cell.y];
        // Each strided quad covers multiple fine lighting cells. Keep the
        // first fine cell flat and interpolate distance in cells, not UV.
        let base=cell-c*(stride-1u);
        id=id0+base.x+grid.y*base.y;width=grid.y;local_uv=vec2f(c*stride);
        m=mat_id(mesh.n[0].w);
        p=mesh.p[j].xyz;n=mesh.n[j].xyz;uv=unpack_uv(mesh.p[j].w);
    }else{
        i-=OFFSETS[18];
        var slot=0u;var local_corner=j;var billboard=false;
        if i<SPRAY_CARDS {
            var plant=i;
            if plant>=5376u {plant+=60u;}
            if plant>=5376u+744u {plant+=24u;}
            id=MACRO+plant;billboard=true;
        }else if i<SPRAY_CARDS+NEAR_FERNS*FERN_LOD_QUADS {
            let q=i-SPRAY_CARDS;let frond=q/FERN_LOD_QUADS;
            id=MACRO+5376u+frond+select(0u,744u-60u,frond>=60u);
            slot=q%FERN_LOD_QUADS;
            if slot>=24u {
                // Sample both wings and three longitudinal bands, including the actual tip corner.
                let leaf=slot-24u;let band=(leaf%6u)/2u;
                slot=24u+(leaf/6u)*12u+(2u*band+c.y)*2u+leaf%2u;
            }
        }else{
            let q=i-SPRAY_CARDS-NEAR_FERNS*FERN_LOD_QUADS;
            if q<12288u {
                // Striding by 48 alone hits the lantern every second trial.
                // Cycle all 32 host residues exactly once per block of 32.
                let colony=q/3u;let block=colony/32u;let j0=colony%32u;
                let phase=(j0*13u+block*7u)%32u;
                let shift=select(0u,32u,phase<16u && ((j0*5u+block*3u)%7u)<3u);
                id=MOSS_START+48u*colony+phase+shift;
                slot=(colony%16u)*9u+3u+2u*(q%3u);
            }else{
                // One in four new sites keeps full metric length at game distance.
                let pair=(q-12288u)/2u;id=BANK_MOSS+4u*pair+(pair+pair/32u)%4u;
                slot=(q-12288u)%2u;
            }
        }
        let plant=Patches[id];let mat=basis(plant);let proto=prototype_index(plant);
        if plant.n[0].w==0. {return V(vec4f(3,3,1,1),UP,uv,id,0u,p,0u,EMPTY,vec2f(0));}
        if id<MOSS_START && !billboard {local_uv.x=Leaves[proto*512u+slot].n[1].w;}
        if billboard {
            let b=Nodes[CAPACITY*2u+1024u*proto+1u];let ctr=(b.lo+b.hi)*.5;let radius=.5*length(b.hi-b.lo);
            let v=normalize(transpose(dual(mat))*(frame.eye.xyz-plant.p[0].xyz)-ctr);
            let az=u32(i32(round(atan2(v.x,v.z)*1.2732395))+8)%8u;
            let el=u32(clamp(round(asin(clamp(v.y,-1.,1.))/.69)+2.,0.,4.));let view=az+8u*el;
            let axes=spray_frame(view);let ext=.5*(b.hi-b.lo);
            // The baked projection fits inside the orthogonal support of its BLAS box.
            // One atlas texel of padding retains bilinear edge coverage on magnification.
            let rect=min(vec2f(1),vec2f(dot(ext,abs(axes[0])),dot(ext,abs(axes[1])))/radius+2./160.);
            let q=rect*(vec2f(c)*2.-1.);uv=.5+.5*q;
            p=plant.p[0].xyz+mat*(ctr+radius*(q.x*axes[0]+q.y*axes[1]));
            tile=40u*proto+view;m=mat_id(plant.n[0].w);
        }else if id>=BANK_MOSS && (proto==TWIG || proto==NEEDLE || proto==RIBBON) {
            let strip=proto==RIBBON;
            let t=(f32(slot)+f32(c.y))*.5;let x=f32(c.x)*2.-1.;
            let len=select(.064,.19,proto==TWIG);let radius=select(.0011,.0039,proto==TWIG);
            var local=vec3f(.17*len*t*(1.-t)+x*radius*(1.-.86*t),radius+.15*len*t*(1.-t),len*(t-.5));
            var normal=UP;
            if strip {
                local=vec3f(.011*x*(1.-.85*t),.28*t,.028*sin(2.12*t));normal=vec3f(0,0,1);
            }
            p=plant.p[0].xyz+mat*local;n=dual(mat)*normal;uv=vec2f(f32(c.x),t);m=HEART;
        }else{
            if id>=BANK_MOSS {
                if proto==BUBBLES {slot=12u*(id%7u)+slot*3u;}
                else if proto==SORREL_PLANT {slot=51u*(id%5u)+3u+16u*slot+9u;}
                else if proto==SHED_FAN {slot=8u+12u*(id%16u)+slot;}
                else {slot=9u*((id/4u)%16u)+5u+slot*2u;}
            }
            let leaf=Leaves[proto*512u+slot];p=plant.p[0].xyz+mat*leaf.p[local_corner].xyz;
            n=dual(mat)*leaf.n[local_corner].xyz;uv=unpack_uv(leaf.p[local_corner].w);m=mat_id(leaf.n[0].w);
        }
    }
    return V(frame.view_proj*vec4f(p,1),n,uv,id,m,p,width,tile,local_uv);
}
// Static world-space vertices stay valid under camera motion. Pack attributes once,
// so every moving frame fetches only 32 bytes per corner of the decimated mesh.
struct RasterVertex { p:vec3f,id:u32,oct:u32,uv:u32,local:u32,material_width:u32 }
@group(2) @binding(0) var<storage,{{ACCESS}}> RasterVertices:array<RasterVertex>;
@group(2) @binding(1) var<storage,read_write> RasterReady:array<u32>;
{{BAKE}}
@vertex fn photograph(@builtin(vertex_index) vi:u32)->V {
    let index=vi/6u;let j=array<u32,6>(0,1,2,0,2,3)[vi%6u];
    if index>=OFFSETS[18] && index<OFFSETS[18]+SPRAY_CARDS {return mesh_vertex(index,j);}
    let v=RasterVertices[4u*index+j];
    let material=v.material_width>>16u;
    if material==0u {return V(vec4f(3,3,1,1),UP,vec2f(0),0u,0u,vec3f(0),0u,EMPTY,vec2f(0));}
    return V(frame.view_proj*vec4f(v.p,1),oct_normal(unpack2x16snorm(v.oct)),unpack2x16unorm(v.uv),v.id,material,
             v.p,v.material_width&65535u,EMPTY,vec2f(vec2u(v.local&65535u,v.local>>16u))/4096.);
}
struct Coverage { @location(0) normal:vec4f,@location(1) chart:vec4f,@location(2) vis:vec2u }
@fragment fn cover(v:V)->Coverage {
    var n=v.n;var m=v.m;var uv=v.uv;var local=v.local;var id=v.id;
    let footprint=160.*max(length(dpdx(v.uv)),length(dpdy(v.uv)));
    if v.tile!=EMPTY {
        let origin=vec2i(160u*vec2u(v.tile%24u,v.tile/24u));
        let xy=clamp(v.uv*160.-.5,vec2f(0),vec2f(158.999));
        var tap=vec4f(0);
        if footprint<1. {
            // Reconstruct magnified silhouettes from neighbouring covered subpixels.
            let base=origin+vec2i(xy);let f=fract(xy);var coverage=0.;var best=0.;var normal=vec3f(0);
            for(var j=0u;j<4u;j++){
                let off=vec2i(i32(j&1u),i32(j/2u));
                let w=select(1.-f.x,f.x,off.x!=0)*select(1.-f.y,f.y,off.y!=0);
                let sample=textureLoad(SprayAtlas,base+off,0);
                if sample.w>=.5 {coverage+=w;normal+=w*oct_normal(sample.xy);if w>best {best=w;tap=sample;}}
            }
            if coverage<.47 {discard;}n=normal;
        }
        else {tap=textureLoad(SprayAtlas,origin+vec2i(round(xy)),0);n=oct_normal(tap.xy);}
        if tap.w<.5 {discard;}
        n=dual(basis(Patches[v.id]))*n;m=u32(tap.w);
        local.x=2.*fract(tap.w);
        let code=u32(tap.z);uv=vec2f(f32(code%32u)/31.,f32(code/32u)/63.);
    }
    if m==0u {discard;}
    if v.width!=0u {
        // A vertex at the far boundary belongs to the last covered cell.
        let delta=vec2u(max(vec2f(0),ceil(local-.00001)-1.));
        id+=delta.x+v.width*delta.y;local=saturate(local-vec2f(delta));
    }
    return Coverage(vec4f(oct_xy(n),0.,f32(m)),vec4f(uv,local),
        vec2u(id+1u,bitcast<u32>(distance(frame.eye.xyz,v.p))));
}
