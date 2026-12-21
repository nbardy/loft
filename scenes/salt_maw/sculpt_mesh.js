// Shared by the publisher and the offline viewer. Vertex IDs on the
// rolled sheet and in the 144 free-edge charts match Loft exactly.
globalThis.Sculpt=(()=>{
 const count=150721,body=139057
 const {min,max,hypot,floor,sqrt,round,PI,sin,cos}=Math
 const read=(a,i)=>[a[3*i],a[3*i+1],a[3*i+2]]
 const sub=(a,b)=>a.map((v,k)=>v-b[k])
 const add=(a,b)=>a.map((v,k)=>v+b[k])
 const mul=(a,f)=>a.map(v=>v*f)
 const dot=(a,b)=>a[0]*b[0]+a[1]*b[1]+a[2]*b[2]
 const cross=([x,y,z],[u,v,w])=>[y*w-z*v,z*u-x*w,x*v-y*u]
 const unit=v=>{const d=hypot(...v);if(!(d>1e-14))throw Error('Collapsed basis');return mul(v,1/d)}
 function point(i,dx,dy){
    if(i<body){
        return ((i%241+dx+240)%240)+241*min(576,max(0,floor(i/241)+dy))
    }
    const j=i-body
    return i-j%81+min(8,max(0,j%9+dx))+9*min(8,max(0,floor(j%81/9)+dy))
 }
 function normals(p){
    const result=new Float32Array(p.length)
    for(let i=0;i<count;i++){
       const a=point(i,-1,0)*3,b=point(i,1,0)*3,c=point(i,0,-1)*3,d=point(i,0,1)*3
       const u=p[b]-p[a],v=p[b+1]-p[a+1],w=p[b+2]-p[a+2]
       const x=p[d]-p[c],y=p[d+1]-p[c+1],z=p[d+2]-p[c+2]
       let X=y*w-z*v,Y=z*u-x*w,Z=x*v-y*u
       let r=sqrt(X*X+Y*Y+Z*Z)
       // The final blind ring shrinks to a centimetre. Quantisation at
       // the end cap can leave adjacent points in the same pixel cell.
       if(r<1.e-11){
          const A=point(i,-3,0)*3,B=point(i,3,0)*3
          const h=cross([x,y,z],sub(read(p,B/3),read(p,A/3)))
          X=h[0];Y=h[1];Z=h[2];r=hypot(...h)
          if(r<1.e-11){
             if(i<575*241||i>=body)throw Error('No differential at vertex '+i)
             result.set(result.subarray(3*(i-241),3*(i-241)+3),3*i)
             continue
          }
       }
       result[3*i]=X/r;result[3*i+1]=Y/r;result[3*i+2]=Z/r
    }
    return result
 }
 function topology(){
    const index=new Uint32Array(294912*3),parts=[]
    let cursor=0
    function quad(a,stride){
        const b=a+1,c=a+stride,d=c+1
        // The Loft fragment takes cross(dy,dx). glTF determines front
        // faces from the vertex order. Keep the same diagonal as Loft.
        index[cursor++]=a;index[cursor++]=c;index[cursor++]=b
        index[cursor++]=b;index[cursor++]=c;index[cursor++]=d
    }
    for(const [name,start,end,rough] of [['Mantle',0,396,.79],['Rolled lip',396,420,.46],['Lining',420,576,.59]]){
       const first=cursor
       for(let j=start;j<end;j++)for(let x=0;x<240;x++)quad(x+241*j,241)
       parts.push({name,first,n:cursor-first,rough})
    }
    for(let row=0;row<3;row++){
       const first=cursor
       for(let t=48*row;t<48*(row+1);t++)for(let j=0;j<8;j++)for(let x=0;x<8;x++)quad(body+81*t+j*9+x,9)
       parts.push({name:'Enamel '+(row+1),first,n:cursor-first,rough:.34})
    }
    if(cursor!==index.length)throw Error('Topology changed')
    return {index,parts}
 }
 function ring(pos,row){
    const o=[0,0,0]
    for(let x=0;x<240;x++)for(let k=0;k<3;k++)o[k]+=pos[3*(row*241+x)+k]/240
    return o
 }
 function decode(pack){
    const s=atob(pack.bytes)
    if(s.length!==count*10)throw Error('Truncated sculpture')
    const raw=new Uint8Array(s.length)
    for(let i=0;i<s.length;i++)raw[i]=s.charCodeAt(i)
    const q=new Uint16Array(raw.buffer,0,count*3),p=new Float32Array(count*3)
    for(let i=0;i<q.length;i++)p[i]=pack.low[i%3]+q[i]*pack.unit[i%3]
    return {p,n:normals(p),tint:raw.subarray(count*6)}
 }
 return {count,body,read,sub,add,mul,dot,cross,unit,normals,topology,ring,decode}
})()
