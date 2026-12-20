// A narrow source can be bright at its ends yet go dark between point
// samples. Compare the actual stdlib shader with a dense area integral.
// Run via tools/gpu_lock.sh --gpu-burst node tools/loft-verify/metal-rectangle.cjs
const assert=require('node:assert/strict')
const {readFileSync}=require('node:fs')
const {chromium}=require('playwright')
// A plate at half distance covers x <= 0. The full receiver at z=.2
// is in the atlas too. A bias applied in the wrong depth convention
// makes it shadow itself, even on the unobstructed half.
const atlas=require('../../stdlib/lighting/strip_visibility.js')({
  positions:[-.3,-.3,.1, 0,-.3,.1, 0,.3,.1, -.3,.3,.1,
             -.3,-.3,.2, .3,-.3,.2, .3,.3,.2, -.3,.3,.2],
  indices:[0,1,2,0,2,3,4,5,6,4,6,7]
},[{center:[0,0,0],u:[.038,0,0],v:[0,.0032,0]}])
const code=readFileSync('stdlib/materials/rolled_alloy.wgsl','utf8')+
  readFileSync('stdlib/lighting/strip_visibility.wgsl','utf8')+`
// Two opposing slopes, then their packed one-texel parent.
fn alloy_load(i:u32)->u32 {
    // A fully unresolved die. Both slopes average to zero, but their
    // second moment is 1/32 (binary16 0x2800) in every parent texel.
    if i>=RA_DIE {return select(0u,0x2800u,(i&1u)==1u);}
    if i==4u {return 128u|(128u<<8u)|(128u<<16u)|(73u<<24u);}
    let x=select(176u,80u,(i&1u)==0u);
    return x|(128u<<8u)|(128u<<16u)|(51u<<24u);
}
var<workgroup> sums:array<vec3f,64>;
@group(0) @binding(0) var<storage,read_write> results:array<vec4f>;
@group(0) @binding(1) var<storage,read> blockers:array<u32>;
fn strip_load(i:u32)->u32 {return blockers[i];}
@compute @workgroup_size(64)
fn compare(@builtin(workgroup_id) id:vec3u,@builtin(local_invocation_index) lane:u32) {
    // A 76 x 6.4 mm strip in four poses, then two bead sizes in the
    // same poses. The topmost bead also checks the pole of the cap frame.
    let pose=id.y%4u;
    let sphere=id.y>=16u;
    var center=array<vec3f,4>(vec3f(.0,.025,.18),vec3f(.0,.025,.052),vec3f(.01,.054,.016),vec3f(.01,.03,.001))[pose];
    if id.y==20u {center=vec3f(0.,0.,.112);}
    let tilt=array<f32,4>(0.,.25,.8,1.58)[(id.y/4u)%4u];
    let up=normalize(vec3f(0.,-center.z,center.y));
    let side=vec3f(1.,0.,0.);
    let u=(cos(tilt)*side+sin(tilt)*up)*.038;
    let v=(cos(tilt)*up-sin(tilt)*side)*.0032;
    let area=4.*length(cross(u,v));
    let normal=vec3f(0.,0.,1.);
    let rough=array<f32,4>(.18,.28,.43,.58)[id.z];
    let metal=select(1.,0.,id.z==3u);
    let sample=Alloy(vec3f(.59,.37,.24),normal,vec3f(1.,0.,0.),metal,rough,.52,1.);
    let view=normalize(vec3f((f32(id.x)*.05-.8)*.084-center.x,-center.y,center.z));
    // A 384-wide reference itself misses the narrow reflection when a
    // polished plate faces a grazing light. Resolve that case separately.
    let tiny=pose==3u && id.z==0u;
    let nx=select(384u,3072u,tiny);
    let rows=select(1u,4u,tiny || (sphere && id.z==0u));
    let k=select(.1,.47,id.y>=20u);
    let radius=k*length(center);
    // Independent reference in the tangent plane. The disk has the
    // silhouette of the sphere and subtends the same solid angle.
    let r=radius*inverseSqrt(1.-k*k);
    let right=normalize(cross(up,center));
    var sum=vec3f(0.);
    for(var i=0u;i<nx*rows;i++){
        let x=(f32(i%nx)+.5)*2./f32(nx)-1.;
        let y=(f32(lane*rows+i/nx)+.5)/(32.*f32(rows))-1.;
        var p=center+u*x+v*y;
        var dA=area;
        if sphere {
            let w=sqrt(1.-x*x);
            p=center+r*(x*right+w*y*up);
            dA=4.*r*r*w;
        }
        let l=normalize(p);
        let cosine=select(dot(-l,normalize(cross(u,v))),dot(l,normalize(center)),sphere);
        let omega=dA*cosine/(f32(nx*64u*rows)*dot(p,p));
        sum+=metalLight(sample,view,l,vec3f(omega),0.);
    }
    sums[lane]=sum;
    workgroupBarrier();
    for(var k=32u;k>0u;k=k>>1u){
        if lane<k {sums[lane]+=sums[lane+k];}
        workgroupBarrier();
    }
    if lane==0u {
        let white=vec3f(1.);
        var fitted=vec3f(0.);
        var reverse=vec3f(0.);
        if sphere {
            fitted=metalSphere(sample,view,center,radius,white);
            reverse=metalSphere(sample,view,-normal,radius,white);
        }else{
            fitted=metalRectangle(sample,view,center,u,v,white);
            reverse=metalRectangle(sample,view,center,u,-v,white);
        }
        let index=2u*(id.x+33u*(id.y+24u*id.z));
        results[index]=vec4f(fitted,length(reverse));
        results[index+1u]=vec4f(sums[0],1.);
        if id.z==0u && id.y==0u {
            let at=vec3f(.003*(16.-f32(id.x)),0.,-.2);
            let U=vec3f(.038,0.,0.);
            let V=vec3f(0.,.0032,0.);
            let cut=visibleStrip(0u,at,U,V,normal);
            let back=visibleStrip(0u,-at,U,V,normal);
            results[6336u+id.x]=vec4f(cut,back);
            let uv=vec2f(.25+.5*f32(id.x)/32.,.5);
            let s=raBilinear(0u,2u,0u,uv);
            let m=raSample(0u,2u,uv,.5);
            results[6369u+id.x]=vec4f(s.x,m.x,
                sqrt(sqrt(s.w-.5*dot(s.xy,s.xy))),
                sqrt(sqrt(m.w-.5*dot(m.xy,m.xy))));
            // Cross the original draw at oblique angles. As the narrow axis
            // changes sides it must retain the mixed moment, not just x and y.
            var foot:AlloyFootprint;
            foot.dx=side;
            foot.dy=vec3f(0.,1.,0.);
            let angle=3.14159265*f32(id.x)/32.;
            let tool=vec3f(cos(angle),sin(angle),0.);
            let sheet=brushAlloyAt(sample,vec3f(0.),normal,tool,1.,4.,.5,foot);
            results[6402u+id.x]=vec4f(sheet.tangent.xy,sheet.rough,sheet.aniso);
        }
    }
}`
async function main(){
  const browser=await chromium.launch({channel:'chrome',headless:true,args:['--enable-gpu']})
  try{
    const page=await browser.newPage()
    await page.route('http://127.0.0.1/',r=>r.fulfill({contentType:'text/html',body:'<!doctype html>'}))
    await page.goto('http://127.0.0.1/')
    const samples=await page.evaluate(async ([code,data])=>{
      const adapter=await navigator.gpu.requestAdapter()
      const device=await adapter.requestDevice()
      try{
        const module=device.createShaderModule({code})
        const errors=(await module.getCompilationInfo()).messages.filter(m=>m.type==='error')
        if(errors.length)throw Error(errors.map(e=>e.lineNum+' '+e.message).join('\n'))
        const pipe=await device.createComputePipelineAsync({layout:'auto',compute:{module,entryPoint:'compare'}})
        const B=GPUBufferUsage, size=33*24*4*32+99*16
        const out=device.createBuffer({size,usage:B.STORAGE|B.COPY_SRC})
        const read=device.createBuffer({size,usage:B.COPY_DST|B.MAP_READ})
        const bytes=Uint8Array.from(atob(data),c=>c.charCodeAt(0))
        const source=device.createBuffer({size:bytes.length,usage:B.STORAGE|B.COPY_DST})
        device.queue.writeBuffer(source,0,bytes)
        const group=device.createBindGroup({layout:pipe.getBindGroupLayout(0),entries:[
          {binding:0,resource:{buffer:out}},{binding:1,resource:{buffer:source}}]})
        const enc=device.createCommandEncoder()
        const pass=enc.beginComputePass()
        pass.setPipeline(pipe);pass.setBindGroup(0,group)
        pass.dispatchWorkgroups(33,24,4);pass.end()
        enc.copyBufferToBuffer(out,0,read,0,size)
        device.queue.submit([enc.finish()])
        await read.mapAsync(GPUMapMode.READ)
        return [...new Float32Array(read.getMappedRange())]
      }finally{device.destroy()}
    },[code,Buffer.from(atlas.buffer).toString("base64")])
    assert(samples.every(Number.isFinite))
    // A mean of opposed slopes is flat. Filtering roughness independently
    // would leave the mirror just as sharp across this whole sweep.
    const stock=samples.slice(6369*4,6402*4)
    for(let i=0;i<33;i++){
      const slope=-.1+.2*i/32
      const moment=.2**4+.5*.1**2
      const mip=.5*(moment+(73/255)**4)
      const expected=[slope,.5*slope,(moment-.5*slope**2)**.25,(mip-.125*slope**2)**.25]
      expected.forEach((v,k)=>assert(Math.abs(stock[4*i+k]-v)<1e-5,'Incorrect slope filtering at '+i+' channel '+k))
    }
    console.log('Opposing slopes, roughness at left, midpoint and right',stock[2],stock[66],stock[130])
    // Reconstruct the covariance from the returned principal widths and
    // compare with direct addition of two independent rotated slope fields.
    // This catches an off-axis glint rotating back onto the texture axes.
    let maxError=0
    for(let i=0;i<=32;i++){
      const [x,y,rough,aniso]=samples.slice((6402+i)*4,(6403+i)*4)
      assert(Math.abs(x*x+y*y-1)<1e-5,'Invalid brush frame at '+i)
      const a=Math.PI*i/32,c=Math.cos(a),s=Math.sin(a)
      const lo=rough**4/(1+aniso)**2,hi=rough**4*(1+aniso)**2
      const seen=[lo*x*x+hi*y*y,(lo-hi)*x*y,lo*y*y+hi*x*x]
      const v=1/256
      const expected=[.18**4/1.52**2+v*(s*s+c*c/16),-v*15/16*c*s,.18**4*1.52**2+v*(c*c+s*s/16)]
      maxError=Math.max(maxError,...seen.map((z,k)=>Math.abs(z-expected[k])))
    }
    assert(maxError<2e-7,'Brush covariance changed by '+maxError)
    console.log('Crossed brush max covariance error',maxError)
    const edge=samples.slice(6336*4,6369*4)
    let e2=0,peak=0
    for(let i=0;i<33;i++){
      const [center,fraction,x,y]=edge.slice(4*i,4*i+4)
      const exact=Math.max(0,Math.min(1,.5+.003*(i-16)/.076))
      if(i===0 || i===32 || i===16)assert.equal(fraction,exact)
      if(i===16)assert.equal(center,.5)
      if(i>0)assert(fraction>=edge[4*i-3]-1e-6,'Shadow stepped backwards')
      assert(Math.abs(x)+Math.abs(y)===0,'Shadow projected through the back')
      if(fraction>0)assert(Math.abs(center-(1-fraction))<.04,'Shadow centroid '+center+' at '+fraction+' coverage, step '+i)
      peak=Math.max(peak,Math.abs(fraction-exact))
      e2+=(fraction-exact)**2
    }
    console.log('Shadow fraction at midpoint',edge[65],'RMS',Math.sqrt(e2/33),'max',peak)
    assert(Math.sqrt(e2/33)<.04 && peak<.075)
    let worst=0
    for(let r=0;r<4;r++){
      const errors=[]
      for(let p=0;p<24;p++){
        let energy=0,error=0
        for(let j=0;j<33;j++){
          const i=8*(33*(24*r+p)+j)
          assert.equal(samples[i+3],0,'Back of lamp emitted light')
          for(let c=0;c<3;c++){
            const ref=samples[i+4+c]
            energy+=ref*ref
            error+=(samples[i+c]-ref)**2
          }
        }
        assert(energy>0)
        const ratio=Math.sqrt(error/energy)
        errors.push((100*ratio).toFixed(2)+'%')
        worst=Math.max(worst,ratio)
      }
      console.log(['polished','machined','brushed','paint'][r],'strip',...errors.slice(0,16),'bead',...errors.slice(16))
    }
    assert(worst<.075,'GGX area integral exceeded 7.5% relative RMS error')
  }finally{await browser.close()}
}
main().catch(e=>{console.error(e);process.exitCode=1})
