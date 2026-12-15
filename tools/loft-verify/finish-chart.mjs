// The grip example has an 18 mm wear period. At 86 mm across 800 pixels a
// repeated chip returns after 167 rows. Compare actual WGSL responses in
// independent columns, including negative chart coordinates and triangle seams.
import {WgslExec,WgslParser} from 'wgsl_reflect/wgsl_reflect.module.js'
import {readFileSync} from 'node:fs'
import assert from 'node:assert/strict'
import coat from '../../stdlib/materials/weathered_coat.js'

const parts=['noise/value3','noise/grad_deriv','materials/weathered_coat','materials/stock_grain']
const src=parts.map(p=>readFileSync('stdlib/'+p+'.wgsl','utf8')).join('\n')+`
@group(0) @binding(0) var<storage,read> bank:array<u32>;
@group(0) @binding(1) var<storage,read_write> result:array<vec4f>;
fn wear_load(i:u32)->u32 {return bank[i];}
@compute @workgroup_size(1)
fn test(@builtin(global_invocation_id) pos:vec3u) {
 let pixel=.086/800.;
 let r=(f32(pos.x)*11.+150.5-400.)*pixel/.040;
 let p=vec2f(.04*asin(r),(299.5-f32(pos.y)*14.-167.*f32(pos.z))*pixel);
 let d=wear_chart(p,.018,pixel/sqrt(1.-r*r));
 result[2u*(24u*pos.y+pos.x)+pos.z]=vec4f(d.slope.xy,d.bed,d.variance);
}`
const program=new WgslExec(new WgslParser().parse(src))
const n=24*31, out=new Float32Array(8*n)
program.dispatchWorkgroups('test',[24,31,2],{0:{0:coat.pack(),1:out}})
assert.ok(out.every(Number.isFinite))
let x=0,y=0,xx=0,yy=0,xy=0
for(let i=0;i<n;i++){
 const a=out[i*8+2],b=out[i*8+6]
 assert.ok(a>=0&&a<=1&&b>=0&&b<=1&&out[i*8+3]>=0&&out[i*8+7]>=0)
 x+=a;y+=b;xx+=a*a;yy+=b*b;xy+=a*b
}
const rho=(n*xy-x*y)/Math.sqrt((n*xx-x*x)*(n*yy-y*y))
console.log({n,mean:x/n,lag167:rho})
assert.ok(x/n>.04 && x/n<.15 && Math.abs(rho)<.15)
