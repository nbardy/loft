import * as THREE from 'three/webgpu';
import { OrbitControls } from 'three/addons/controls/OrbitControls.js';
import { loadLoft } from './generated/viewer.mjs';
import { loftLayer } from './runner.js';

const canvas = document.querySelector('canvas');
const status = document.querySelector('#time');
const position = document.querySelector('#position');
const sunAngle = document.querySelector('#sun');
const alert = document.querySelector('[role=alert]');

export let demo;
try {
  demo = await start();
} catch (error) {
  report(error);
}

function report(error) {
  alert.hidden = false;
  alert.textContent = String(error);
  status.textContent = 'WebGPU demo stopped';
  console.error(error);
}

async function start() {
  if (!navigator.gpu) throw new Error('WebGPU is required');
  const {view, plan} = await loadLoft(canvas.dataset);
  const device = view.device;
  device.addEventListener('uncapturederror', event => report(event.error.message));
  const renderer = new THREE.WebGPURenderer({device,canvas,antialias:false,alpha:false});
  await renderer.init();
  renderer.setSize(...plan.size,false);
  const scene = new THREE.Scene();
  scene.background = new THREE.Color(0x141d24);
  const camera = new THREE.PerspectiveCamera(40,canvas.width/canvas.height,0.05,400);
  camera.coordinateSystem = THREE.WebGPUCoordinateSystem;
  camera.position.set(2.2,1.55,4.4);
  camera.updateProjectionMatrix();

  const orbit = new OrbitControls(camera,canvas);
  orbit.target.set(0,0.55,0);
  orbit.minDistance = 0.32;
  orbit.maxDistance = 32;
  orbit.listenToKeyEvents(canvas);
  orbit.update();
  orbit.saveState();
  canvas.addEventListener('pointerdown',()=>canvas.focus({preventScroll:true}));

  const cube = new THREE.Mesh(new THREE.BoxGeometry(),new THREE.MeshStandardMaterial({
    color:0x298fff,roughness:0.68,
  }));
  cube.rotation.y = 0.15;
  scene.add(cube,new THREE.HemisphereLight(0xf5fbff,0x5d708c,1.35));
  const sun = new THREE.DirectionalLight(0xfff3df,2.15);
  sun.target.position.set(0,0.65,0);
  Object.assign(sun.shadow.camera,{left:-2.5,right:2.5,top:2.5,bottom:-2.5,near:0,far:105});
  const layer = loftLayer({view,plan},sun);
  scene.add(sun,sun.target,layer);
  const cubeCenter = new THREE.Vector3(0.12,0.75,0.08);
  const cubeDistance = {front:0.70,crossing:1,behind:1.48};
  let request = 0;
  const samples = [];

  function draw({three=true,loft=true}={}) {
    const start = performance.now();
    const scale = cubeDistance[position.value];
    cube.visible = three;
    layer.visible = loft;
    // Hold apparent size fixed so depth is the only change between the three settings.
    cube.position.copy(camera.position).lerp(cubeCenter,scale);
    cube.scale.setScalar(0.86*scale);
    const azimuth = THREE.MathUtils.degToRad(Number(sunAngle.value));
    sun.position.set(3*Math.sin(azimuth),4,3*Math.cos(azimuth)).add(sun.target.position);
    renderer.render(scene,camera);
    const cpu = performance.now()-start;
    samples.push({cpu});
    if (samples.length>150) samples.shift();
    status.textContent = plan.passes.length+' Loft passes · '+cpu.toFixed(2)+' ms CPU submit';
  }
  // One update per display frame while dragging. A static study needs no idle frames.
  function requestDraw() {
    if (request || !alert.hidden) return;
    request = requestAnimationFrame(()=>{
      request = 0;
      try { draw(); } catch (error) { report(error); }
    });
  }
  orbit.addEventListener('change',requestDraw);
  position.onchange = sunAngle.oninput = requestDraw;
  document.querySelector('#reset').onclick = ()=>{orbit.reset();requestDraw();};
  canvas.addEventListener('keydown',e=>{if (e.code==='KeyR'&&!e.metaKey&&!e.ctrlKey) orbit.reset();});
  draw();
  return {
    device,renderer,view,plan,camera,orbit,layer,samples,passCount:plan.passes.length,
    capture(options) {
      cancelAnimationFrame(request);
      request = 0;
      draw(options);
      return device.queue.onSubmittedWorkDone();
    },
  };
}
