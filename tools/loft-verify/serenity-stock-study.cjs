// tools/gpu_lock.sh --gpu-burst --cpu-cores 1 node tools/loft-verify/serenity-stock-study.cjs
const {chromium}=require('playwright')
const {readFileSync,mkdirSync,writeFileSync}=require('node:fs')
const {resolve}=require('node:path')
const root=resolve(__dirname,'../..')
const read=name=>readFileSync(resolve(root,name),'utf8')
const fragment=`#version 300 es
precision highp float;
${read('stdlib/materials/rolled_alloy.glsl')}
${read('stdlib/materials/metal_light.glsl')}
uniform vec4 stock;
uniform float polish;
uniform int mode;
uniform vec2 size;
out vec4 color;

Alloy surface(vec3 p,vec3 n){
    return rolledAlloy(p,n,stock.rgb/255.,int(stock.w),vec2(0.),polish,1.);
}
bool valid(Alloy a){
    return abs(length(a.normal)-1.)<.0001 && abs(length(a.tangent)-1.)<.0001
        && abs(dot(a.normal,a.tangent))<.0001 && all(lessThan(abs(a.base),vec3(2.)))
        && all(lessThanEqual(abs(vec4(a.metal,a.rough,a.aniso,a.occlusion)),vec4(1.)));
}
void main(){
    vec2 uv=(gl_FragCoord.xy-.5*size)/size.y;
    if(mode==6){
        // Same p and pixel footprint on both sides of each chart tie.
        vec3 d=vec3(1.,-1.,0.), n=vec3(1.,1.,.2);
        if(gl_FragCoord.y>16.){n=n.zxy;d=d.zxy;}
        if(gl_FragCoord.y>32.){n=n.zxy;d=d.zxy;}
        if(gl_FragCoord.y>48.) n=vec3(1.);
        vec3 q=vec3(uv*.063,.11);
        Alloy a=surface(q,normalize(n+.00001*d)), b=surface(q,normalize(n-.00001*d));
        vec3 err=vec3(distance(a.normal,b.normal),distance(a.base,b.base),abs(a.rough-b.rough));
        color=vec4(1000.*err,valid(a)&&valid(b)&&all(lessThan(err,vec3(.001)))?1.:0.);
        return;
    }
    vec3 v=normalize(vec3(.49,.36,1.));
    vec3 right=normalize(cross(vec3(0,1,0),v));
    vec3 ray=right*uv.x+cross(v,right)*uv.y;
    vec3 p,n;
    float dist;
    if(mode==0){
        vec3 q=ray*.76;
        dist=length(q)-.31;
        p=q+v*sqrt(max(.0000001,.31*.31-dot(q,q)));
        n=normalize(p);
    }else{
        // Orthographic frame. The macro and all AOVs share a physical crop.
        vec3 box=vec3(.337,.189,.109), q;
        p=v+(mode==1?.88*ray:vec3(.296,.133,.146)+.21*ray);
        for(int i=0;i<48;i++){
            q=p-clamp(p,-box,box);
            dist=length(q)-.037;
            if(dist<.000003||dist>2.) break;
            p-=dist*v;
        }
        n=q/max(1.e-7,length(q));
    }
    Alloy a=surface(p,n);
    if(dist>.00001){color=vec4(vec3(.064,.076,.098)*(.95+.33*uv.y),1.);return;}
    vec3 key=mode<2?vec3(-.52,.14,.91):vec3(-1.,.33,.105);
    // A broad fill keeps the flat conductor readable as the
    // smaller key moves to grazing incidence. All four sources stay fixed
    // across materials, including the polished sample.
    vec3 hdr=metalLight(a,v,normalize(key),vec3(3.3,3.07,2.85),.19)
        +metalLight(a,v,normalize(vec3(-.36,-.22,1.)),vec3(.145,.165,.2),.54)
        +metalLight(a,v,normalize(vec3(.23,.89,-.41)),vec3(.79,1.15,1.7),.24)
        +metalLight(a,v,normalize(vec3(.9,-.13,.25)),vec3(.79,.44,.22),.15);
    vec3 rgb=pow(max(vec3(0.),hdr/(1.+hdr)),vec3(1./2.2));
    if(mode==3) rgb=pow(a.base,vec3(1./2.2));
    if(mode==4) rgb=.5+.5*a.normal;
    if(mode==5) rgb=vec3(a.rough);
    // Test HDR before framebuffer clamping. Invalid samples leave alpha zero.
    color=vec4(rgb,valid(a)&&!any(isnan(hdr))&&!any(isinf(hdr))?1.:0.);
}`

async function study(){
  const browser=await chromium.launch({channel:'chrome',headless:true,args:['--enable-gpu']})
  try {
    const page=await browser.newPage()
    await page.addScriptTag({content:read('stdlib/materials/rolled_alloy.js')})
    const result=await page.evaluate(source=>{
      const tile=document.createElement('canvas'),board=document.createElement('canvas')
      const w=424,h=302
      tile.width=w;tile.height=h
      const gl=tile.getContext('webgl2',{antialias:false,failIfMajorPerformanceCaveat:true})
      if(!gl) throw Error('Native WebGL2 required')
      const info=gl.getExtension('WEBGL_debug_renderer_info')
      const adapter=info&&gl.getParameter(info.UNMASKED_RENDERER_WEBGL)
      if(!adapter||/swiftshader|llvmpipe|software/i.test(adapter)) throw Error('Check GPU adapter '+adapter)
      const program=gl.createProgram()
      for(const [type,text] of [[gl.VERTEX_SHADER,'#version 300 es\nvoid main(){gl_Position=vec4(vec2(gl_VertexID<<1&2,gl_VertexID&2)*2.-1.,0.,1.);}'],[gl.FRAGMENT_SHADER,source]]){
        const shader=gl.createShader(type)
        gl.shaderSource(shader,text);gl.compileShader(shader)
        if(!gl.getShaderParameter(shader,gl.COMPILE_STATUS)) throw Error(gl.getShaderInfoLog(shader))
        gl.attachShader(program,shader)
      }
      gl.linkProgram(program)
      if(!gl.getProgramParameter(program,gl.LINK_STATUS)) throw Error(gl.getProgramInfoLog(program))
      gl.useProgram(program)
      const u=name=>gl.getUniformLocation(program,name)
      gl.activeTexture(gl.TEXTURE0);uploadStock(gl)
      gl.uniform1i(u('sheets'),0)
      gl.disable(gl.DITHER)
      const pixels=new Uint8Array(w*h*4),peak=[0,0,0]
      function draw(mode){
        const height=mode===6?64:h
        gl.viewport(0,0,w,height)
        gl.uniform1i(u('mode'),mode);gl.uniform2f(u('size'),w,height)
        gl.drawArrays(gl.TRIANGLES,0,3)
        gl.readPixels(0,0,w,height,gl.RGBA,gl.UNSIGNED_BYTE,pixels)
        if(gl.getError()!==gl.NO_ERROR||gl.isContextLost()) throw Error('Stock draw failed')
        for(let i=0;i<w*height*4;i+=4){
          if(pixels[i+3]!==255) throw Error('Invalid stock or chart tie at mode '+mode+' pixel '+i/4)
          if(mode===6) for(let k=0;k<3;k++)peak[k]=Math.max(peak[k],pixels[i+k])
        }
      }
      board.width=24+4*(w+12);board.height=120+3*(h+12)+3*95
      const ctx=board.getContext('2d',{alpha:false})
      ctx.fillStyle='#080b10';ctx.fillRect(0,0,board.width,board.height)
      ctx.font='600 25px system-ui';ctx.fillStyle='#eff3f9'
      ctx.fillText('Rolled stock    /    Studio light',22,39)
      ctx.font='15px system-ui';ctx.fillStyle='#abb8c8'
      ctx.fillText('Sphere and bevel under key light     ·     4.19× detail under raking light     ·     Base color, object normal and roughness below',22,67)
      const stocks=[['Weathered enamel',140,148,151,1],['Blued plate',148,146,139,2],
                    ['Milled steel',102,103,102,3],['Polished nickel',160,155,145,3]]
      const cabin=[['Blackened steel',48,54,54,8],['Bare nickel',161,155,133,9],
                   ['Leather',107,53,32,10],['Rubber',27,29,28,11]]
      const images={}
      for(const [name,materials] of [['stock',stocks],['cabin-stock',cabin]]){
        ctx.fillStyle='#080b10';ctx.fillRect(0,76,board.width,board.height-76)
        for(const [j,[label,...stock]] of materials.entries()){
          const x=18+j*(w+12)
          ctx.font='600 17px system-ui';ctx.fillStyle='#e8ba81';ctx.fillText(label,x+4,99)
          gl.uniform4fv(u('stock'),stock);gl.uniform1f(u('polish'),+(materials===stocks && j===3))
          draw(6)
          for(let i=0;i<6;i++){
            draw(i)
            if(i<3) ctx.drawImage(tile,x,111+i*(h+12))
            else ctx.drawImage(tile,0,106,w,88,x,111+3*(h+12)+(i-3)*95,w,88)
          }
        }
        const data=board.toDataURL('image/webp',.95)
        if(!data.startsWith('data:image/webp;base64,')) throw Error('WebP unavailable')
        images[name]=data.split(',')[1]
      }
      return {adapter,peak:peak.map(x=>x/255000),images}
    },fragment)
    const dir=resolve(root,'out/orbit-study')
    mkdirSync(dir,{recursive:true})
    for(const [name,image] of Object.entries(result.images))
      writeFileSync(resolve(dir,name+'.webp'),Buffer.from(image,'base64'))
    console.log(result.adapter,'· max tie deltas (normal, base, roughness)',result.peak)
  } finally { await browser.close() }
}
study().catch(e=>{console.error(e);process.exitCode=1})
