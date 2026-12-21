// Cosine-weighted accessibility of the posed sheet and seated teeth.
// A full triangle shadow test preserves small self shadows in a groove.
import './sculpt_mesh.js'
const {count,cross,unit}=globalThis.Sculpt
const {sin,cos,sqrt,ceil,floor,max,min,PI}=Math
export function ambient(p,n,index,directions=64){
 const width=1056
 const screen=new Float32Array(width*width)
 const pass=new Float32Array(count),total=new Float32Array(count)
 const sx=new Float32Array(count),sy=new Float32Array(count),sz=new Float32Array(count)
 for(let turn=0;turn<directions;turn++){
    const h=1-(2*turn+1)/directions,r=sqrt(1-h*h),u=turn*PI*(3-sqrt(5))
    const light=[cos(u)*r,h,sin(u)*r],x=unit(cross([0,1,0],light)),y=cross(light,x)
    let l=Infinity,b=Infinity,m=-Infinity,t=-Infinity
    for(let i=0,k=0;i<count;i++,k+=3){
        sx[i]=p[k]*x[0]+p[k+1]*x[1]+p[k+2]*x[2]
        sy[i]=p[k]*y[0]+p[k+1]*y[1]+p[k+2]*y[2]
        sz[i]=p[k]*light[0]+p[k+1]*light[1]+p[k+2]*light[2]
        l=min(l,sx[i]);b=min(b,sy[i]);m=max(m,sx[i]);t=max(t,sy[i])
    }
    const ax=(width-6)/(m-l),ay=(width-6)/(t-b)
    for(let i=0;i<count;i++){
        sx[i]=3+ax*(sx[i]-l)
        sy[i]=3+ay*(sy[i]-b)
    }
    screen.fill(-Infinity)
    for(let k=0;k<index.length;k+=3){
        const a=index[k],b=index[k+1],c=index[k+2]
        const x=sx[a],y=sy[a],z=sz[a]
        const x0=ceil(min(x,sx[b],sx[c])),x1=floor(max(x,sx[b],sx[c]))
        const y0=ceil(min(y,sy[b],sy[c])),y1=floor(max(y,sy[b],sy[c]))
        if(x0>x1||y0>y1)continue
        const dx=sx[b]-x,dy=sy[b]-y,dz=sz[b]-z
        const ex=sx[c]-x,ey=sy[c]-y,ez=sz[c]-z
        const det=dx*ey-dy*ex
        if(!det)continue
        const du=ey/det,dv=-dy/det
        for(let j=y0;j<=y1;j++){
           let u=((x0-x)*ey-(j-y)*ex)/det
           let v=((j-y)*dx-(x0-x)*dy)/det
           for(let i=x0;i<=x1;i++,u+=du,v+=dv){
              if(u<0||v<0||u+v>1)continue
              const q=width*j+i
              screen[q]=max(screen[q],z+u*dz+v*ez)
           }
        }
    }
    for(let i=0,k=0;i<count;i++,k+=3){
        const w=n[k]*light[0]+n[k+1]*light[1]+n[k+2]*light[2]
        if(w<=0)continue
        total[i]+=w
        const X=n[k]*x[0]+n[k+1]*x[1]+n[k+2]*x[2],Y=n[k]*y[0]+n[k+1]*y[1]+n[k+2]*y[2]
        const offset=.026
        const px=sx[i]+X*offset*ax,py=sy[i]+Y*offset*ay
        const ix=floor(px),iy=floor(py),u=px-ix,v=py-iy
        const cutoff=sz[i]+offset*w+.018/min(1.,w+.17)
        const q=width*iy+ix
        pass[i]+=w*((1-v)*((1-u)*Number(screen[q]<=cutoff)+u*Number(screen[q+1]<=cutoff))
             +v*((1-u)*Number(screen[q+width]<=cutoff)+u*Number(screen[q+width+1]<=cutoff)))
    }
 }
 return pass.map((v,i)=>v/total[i])
}
