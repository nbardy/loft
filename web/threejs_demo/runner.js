// The .loftb runs in LoftView. A Three.js object publishes its actual camera
// to Loft and draws the resulting color and depth into the same scene.
import {
  DepthFormat, ExternalTexture, FloatType, LessDepth, Matrix4, MeshBasicNodeMaterial,
  NearestFilter, OrthographicCamera, QuadMesh, TSL, Vector2, Vector3, WebGPUCoordinateSystem,
} from 'three/webgpu';

function external(texture) {
  const map = new ExternalTexture(texture);
  map.image = {width:texture.width,height:texture.height};
  map.generateMipmaps = map.flipY = false;
  map.minFilter = map.magFilter = NearestFilter;
  return map;
}

// A full-frame object, like a background with per-pixel depth. The standard
// camera ABI has one main frame and at most one directional shadow camera.
export function loftLayer({view, plan}, sun) {
  const {frame, size:[width, height]} = plan;
  if (!frame || frame.variants.length !== (frame.shadowSize ? 1 : 0)) {
    throw new Error('Expected a standard Loft frame with at most one directional shadow camera');
  }
  if (!sun.isDirectionalLight) throw new Error('Expected a directional light');
  const color = view.texture();
  const depth = view.texture(frame.depth);
  for (const image of [color, depth]) {
    if (image.width !== width || image.height !== height || image.sampleCount !== 1) {
      throw new Error('Expected matching single-sample Loft textures');
    }
  }
  // r180 infers the WGSL binding type from the Three texture, not from
  // sourceTexture.format. Describe depth explicitly to read texture_depth_2d.
  const z = Object.assign(external(depth),{
    isDepthTexture:true, format:DepthFormat, type:FloatType, compareFunction:null,
  });
  const {vec4,ivec2,positionGeometry,textureLoad,screenCoordinate} = TSL;
  const pixel = ivec2(screenCoordinate);
  const material = new MeshBasicNodeMaterial();
  material.vertexNode = vec4(positionGeometry,1);
  // Sampling the sRGB output linearizes it. Three owns the display transfer.
  material.fragmentNode = textureLoad(external(color),pixel);
  material.depthNode = textureLoad(z,pixel);
  material.depthFunc = LessDepth; // A Loft miss (1.0) leaves the background intact.
  material.fog = false;
  const layer = new QuadMesh(material);
  layer.frustumCulled = false;
  const extent = new Vector2(), light = new OrthographicCamera();
  const cameraVP = new Matrix4(), inverse = new Matrix4(), lightVP = new Matrix4();
  const eye = new Vector3(), towardSun = new Vector3(), center = new Vector3();
  const bytes = new Uint8Array(256), f = new Float32Array(bytes.buffer), u = new Uint32Array(bytes.buffer);
  const columns = Math.ceil(width / 8);
  u.set([width,height,columns,columns*Math.ceil(height / 8),0,0,Number(!!frame.shadowSize),0],40);
  function upload(id, vp, position, shadow) {
    f.set(vp.elements);
    f.set(inverse.copy(vp).invert().elements,16);
    position.toArray(f,32);
    u[45] = Number(shadow);
    view.write(id,bytes);
  }
  layer.onBeforeRender = (renderer,scene,camera) => {
    if (!renderer.backend.isWebGPUBackend || renderer.backend.device !== view.device) {
      throw new Error('Create WebGPURenderer with the LoftView device');
    }
    renderer.getDrawingBufferSize(extent);
    if (extent.width !== width || extent.height !== height) throw new Error('Match the Loft and Three backing sizes');
    if (!camera.isPerspectiveCamera || camera.coordinateSystem !== WebGPUCoordinateSystem ||
        camera.reversedDepth || renderer.logarithmicDepthBuffer || !renderer.depth) {
      throw new Error('Expected a WebGPU perspective camera with standard depth');
    }
    camera.updateWorldMatrix(true,false);
    cameraVP.multiplyMatrices(camera.projectionMatrix,camera.matrixWorldInverse);
    eye.setFromMatrixPosition(camera.matrixWorld);
    sun.target.getWorldPosition(center);
    sun.getWorldPosition(towardSun).sub(center).normalize();
    if (towardSun.lengthSq() === 0) throw new Error('Sun and target must differ');
    towardSun.toArray(f,36);
    if (frame.shadowSize) {
      light.copy(sun.shadow.camera,false);
      light.coordinateSystem = WebGPUCoordinateSystem;
      sun.getWorldPosition(light.position);
      light.lookAt(center);
      light.updateProjectionMatrix();
      light.updateMatrixWorld();
      lightVP.multiplyMatrices(light.projectionMatrix,light.matrixWorldInverse);
      f.set(lightVP.elements,48);
      f[39] = (light.right-light.left)/(light.zoom*frame.shadowSize);
      upload(frame.variants[0],lightVP,towardSun.negate(),true);
    }
    upload(frame.main,cameraVP,eye,false);
    // Submit before Three samples the textures, without a CPU wait.
    view.render(performance.now()/1000);
  };
  return layer;
}
