// Periodic obstacle problem on 3..256 evenly spaced material samples.
// Fill stops first, then call taut_ring from one lane. The sag of a
// free span of n intervals is k*n*n/4. Exchange through a workgroup
// barrier before reading motion in other lanes.
var<workgroup> stops:array<f32,256>;
var<workgroup> motion:array<f32,256>;
var<workgroup> hull:array<u32,257>;
fn span_height(root:u32,n:u32,k:f32,a:u32,b:u32,c:u32)->f32 {
    let left=stops[(root+a)%n];
    let right=stops[(root+c)%n];
    return mix(left,right,f32(b-a)/f32(c-a))-k*f32((b-a)*(c-b));
}
fn taut_ring(n:u32,k:f32) {
    // A global maximum must touch. Cutting the ring there turns the
    // cyclic boundary into equal, known endpoint heights.
    var root=0u;
    for(var i=1u;i<n;i++){if stops[i]>stops[root] {root=i;}}
    hull[0]=0u;
    hull[1]=1u;
    var top=1u;
    for(var c=2u;c<=n;c++){
        while top>0u {
            let a=hull[top-1u];
            let b=hull[top];
            if stops[(root+b)%n]>span_height(root,n,k,a,b,c) {break;}
            top--;
        }
        top++;
        hull[top]=c;
    }
    for(var j=1u;j<=top;j++){
        let a=hull[j-1u];
        let c=hull[j];
        for(var b=a;b<c;b++){
            motion[(root+b)%n]=span_height(root,n,k,a,b,c);
        }
    }
}
