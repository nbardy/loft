// Sample the actual GPU mesh after deformation. Height is taken at
// the centre of the rolled edge. A marching jaw can open a hole at the cylindrical seam.
export function measure(buffer,args) {
 const f=new Float32Array(buffer)
 if(f.length<150721*8||!f.every(Number.isFinite))throw Error('Bad Shell readback')
 const point=i=>[f[i*8],f[i*8+1],f[i*8+2]]
 const diff=(a,b)=>a.map((x,i)=>x-b[i])
 const distance=(a,b)=>Math.hypot(...diff(a,b))
 let seam=0
 for(let y=0;y<577;y++)seam=Math.max(seam,distance(point(241*y),point(241*y+240)))
 if(seam>.001)throw Error('Open shell seam at '+args.t+' s, '+seam+' m')
 const ring=Array.from({length:240},(_,x)=>point(241*408+x))
 const circum=ring.reduce((v,a,i)=>v+distance(a,ring[(i+1)%240]),0)
 const heights=ring.map(p=>p[1])
 const centre=ring.reduce((a,p)=>a.map((x,i)=>x+p[i]/240),[0,0,0])
 const samples=ring.filter((_,i)=>!(i%10))
 return {t:args.t,seam,circum,centre,low:Math.min(...heights),high:Math.max(...heights),samples}
}
