import { ShoreAudio } from './audio.js';
const get = id => document.getElementById(id);
const canvas = get('beach');
const message = get('message');
const camera = { x: 0, z: -4.6, yaw: innerWidth < innerHeight ? .49 : .78, pitch: -.155, y: 1.68 };
const keys = new Set();
const sound = new ShoreAudio();
let crouched = false, walk = 0, drag;
const fraction = id => Number(get(id).value) / 100;
function syncLabels() {
  get('lightOut').textContent = Math.round((-0.06 + .23 * fraction('light')) * 180 / Math.PI) + '°';
  get('cloudOut').textContent = get('cloud').value + '%';
  get('windOut').textContent = Math.round(2 + 23 * fraction('wind')) + ' km/h';
}
document.querySelectorAll('input').forEach(el => el.addEventListener('input', syncLabels));
syncLabels();
function stance() {
  crouched = !crouched;
  get('stance').textContent = crouched ? 'Stand' : 'Crouch';
  get('stance').setAttribute('aria-pressed', crouched);
}
get('stance').onclick = stance;
get('conditions').onclick = () => {
  get('panel').hidden = !get('panel').hidden;
  get('conditions').setAttribute('aria-expanded', !get('panel').hidden);
};
get('audio').onclick = async () => {
  const on = await sound.toggle();
  get('audio').textContent = on ? 'Sound on' : 'Sound off';
  get('audio').setAttribute('aria-pressed', on);
};
canvas.onpointerdown = e => { canvas.setPointerCapture(e.pointerId); drag = [e.clientX, e.clientY]; canvas.focus(); };
canvas.onpointermove = e => {
  if (!drag) return;
  camera.yaw -= (e.clientX - drag[0]) * .003;
  camera.pitch = Math.max(-1.25, Math.min(.9, camera.pitch + (e.clientY - drag[1]) * .003));
  drag = [e.clientX, e.clientY];
};
canvas.onlostpointercapture = () => { drag = null; };
for (const button of document.querySelectorAll('[data-step]')) {
  button.onpointerdown = e => { button.setPointerCapture(e.pointerId); walk = Number(button.dataset.step); };
  button.onlostpointercapture = () => { walk = 0; };
}
window.onkeydown = e => {
  if (e.key === 'Escape') { get('panel').hidden = true; get('conditions').setAttribute('aria-expanded', false); }
  if (['INPUT','SELECT'].includes(e.target.tagName)) return;
  const key = e.key.toLowerCase();
  if (key === 'c' && !e.repeat) stance();
  if (key.startsWith('arrow')) e.preventDefault();
  keys.add(key);
};
window.onkeyup = e => keys.delete(e.key.toLowerCase());
window.onblur = () => { keys.clear(); walk = 0; };
function updateCamera(dt) {
  const pressed = (a, b) => Number(keys.has(a) || keys.has(b));
  const f = pressed('w','arrowup') - pressed('s','arrowdown');
  const r = pressed('d','arrowright') - pressed('a','arrowleft');
  const step = dt * (crouched ? .75 : 1.8) / Math.max(1, Math.hypot(f,r));
  camera.x += step * (walk + f*Math.sin(camera.yaw) + r*Math.cos(camera.yaw));
  camera.z += step * (f*Math.cos(camera.yaw) - r*Math.sin(camera.yaw));
  const x = camera.x;
  const shore = .68*Math.sin(x*.13)+1.2*Math.sin(x*.048)+.28*Math.sin(x*.60);
  camera.z = Math.max(shore-13,Math.min(shore+2,camera.z));
  const z = camera.z-shore;
  const h = Math.max(0,-.073*z+.018*Math.sin(x*1.2+z*.73));
  camera.y += (h+(crouched?.48:1.53)-camera.y)*(1-Math.exp(-dt*7));
}
function stoneMesh() {
  const vertices = [];
  const point = (row,col) => {
    const phi = Math.PI*row/10, theta = Math.PI*2*(col + .35*(row%2))/16;
    return [Math.sin(phi)*Math.cos(theta),Math.cos(phi),Math.sin(phi)*Math.sin(theta)];
  };
  for(let j=0;j<=10;j++) for(let i=0;i<=16;i++) vertices.push(...point(j,i));
  return new Float32Array(vertices);
}
// An indexed grid shares the expensive wave-facing stone and terrain vertices
// between adjacent triangles. The sphere duplicates only its longitude seam.
function gridIndices(columns, rows, stride) {
  const indices = new Uint16Array(columns * rows * 6 / (stride * stride));
  let i = 0;
  for (let row = 0; row < rows; row += stride) for (let col = 0; col < columns; col += stride) {
    const a = row * (columns + 1) + col;
    const b = a + (columns + 1) * stride;
    indices.set([a, b, a + stride, a + stride, b, b + stride], i);
    i += 6;
  }
  return indices;
}
async function loadTexture(device, name) {
  const response = await fetch('./assets/'+name+'.jpg');
  if(!response.ok) throw new Error('Could not load '+name);
  const source = await createImageBitmap(await response.blob(), {colorSpaceConversion:'none'});
  const levels = 1+Math.floor(Math.log2(Math.max(source.width,source.height)));
  const texture = device.createTexture({size:[source.width,source.height],format:'rgba8unorm',
    mipLevelCount:levels,usage:GPUTextureUsage.TEXTURE_BINDING|GPUTextureUsage.COPY_DST|GPUTextureUsage.RENDER_ATTACHMENT});
  const mip = document.createElement('canvas');
  for(let i=0;i<levels;i++){
    mip.width=Math.max(1,source.width>>i); mip.height=Math.max(1,source.height>>i);
    const ctx=mip.getContext('2d');ctx.imageSmoothingQuality='high';ctx.drawImage(source,0,0,mip.width,mip.height);
    device.queue.copyExternalImageToTexture({source:mip},{texture,mipLevel:i},[mip.width,mip.height]);
  }
  source.close();
  return texture.createView();
}
async function start() {
  const adapter = await navigator.gpu?.requestAdapter({powerPreference:'high-performance'});
  if(!adapter) throw new Error('This shoreline needs WebGPU. Open it in a WebGPU-enabled browser with graphics acceleration.');
  const device = await adapter.requestDevice();
  const ctx = canvas.getContext('webgpu');
  const format = navigator.gpu.getPreferredCanvasFormat();
  ctx.configure({device,format,alphaMode:'opaque'});
  const shaders=await Promise.all(['weather.wgsl','beach.wgsl'].map(async name=>{
    const response=await fetch('./'+name);
    if(!response.ok) throw new Error('Could not load '+name);
    return response.text();
  }));
  const module=device.createShaderModule({code:shaders.join('\n')});
  const errors=(await module.getCompilationInfo()).messages.filter(m=>m.type==='error');
  if(errors.length) throw new Error(errors.map(m=>m.lineNum+': '+m.message).join('\n'));
  const visibility=GPUShaderStage.VERTEX|GPUShaderStage.FRAGMENT;
  const layout=device.createBindGroupLayout({entries:[
    {binding:0,visibility,buffer:{}},{binding:1,visibility,sampler:{}},
    ...[2,3,4,5,6,8].map(binding=>({binding,visibility,texture:{}})),
    {binding:9,visibility,texture:{viewDimension:'3d'}}]});
  const pipelineLayout=device.createPipelineLayout({bindGroupLayouts:[layout]});
  const pipeline=(vertex,fragment,buffers,blend)=>device.createRenderPipelineAsync({layout:pipelineLayout,
    vertex:{module,entryPoint:vertex,buffers},fragment:{module,entryPoint:fragment,targets:[{format,blend}]},
    depthStencil:{format:'depth24plus',depthWriteEnabled:!blend,depthCompare:'less-equal'}});
  const [atmosphere,scene,rocks,spray,bluffs,...textures]=await Promise.all([pipeline('fullscreen','atmosphere',[]),
    pipeline('beachSurface','landscape',[]),
    pipeline('scatter','rock',[{arrayStride:12,attributes:[{shaderLocation:0,offset:0,format:'float32x3'}]}]),
    pipeline('spindrift','droplets',[],{color:{srcFactor:'src-alpha',dstFactor:'one-minus-src-alpha'},alpha:{srcFactor:'zero',dstFactor:'one'}}),
    pipeline('coast','chaparral',[]),
    ...['sand','stone','surface','damp-sand'].map(name=>loadTexture(device,name))]);
  const uniform=device.createBuffer({size:64,usage:GPUBufferUsage.UNIFORM|GPUBufferUsage.COPY_DST});
  const mesh=stoneMesh();
  const geometry=device.createBuffer({size:mesh.byteLength,usage:GPUBufferUsage.VERTEX|GPUBufferUsage.COPY_DST});
  device.queue.writeBuffer(geometry,0,mesh);
  function indexBuffer(columns, rows, stride) {
    const data = gridIndices(columns, rows, stride);
    const buffer = device.createBuffer({size:data.byteLength,usage:GPUBufferUsage.INDEX|GPUBufferUsage.COPY_DST});
    device.queue.writeBuffer(buffer,0,data);
    return {buffer, count:data.length};
  }
  const geometryLevels = [1, 2].map(stride => ({
    surface: indexBuffer(256,248,stride),
    coast: indexBuffer(240,64,stride),
    stones: indexBuffer(16,10,stride),
  }));
  const sampler=device.createSampler({addressModeU:'repeat',addressModeV:'repeat',addressModeW:'repeat',minFilter:'linear',magFilter:'linear',mipmapFilter:'linear',maxAnisotropy:4});
  // The noise lattice stores scalar seeds. Altitude, wind, coverage and sunward
  // optical depth build the visible cloud volume in the weather shader.
  const size=64, seeds=new Uint8Array(size**3);
  let seed=0x65a31b27;
  for(let i=0;i<seeds.length;i++){
    seed^=seed<<13;seed^=seed>>>17;seed^=seed<<5;seeds[i]=seed>>>24;
  }
  const noise=device.createTexture({size:[size,size,size],dimension:'3d',format:'r8unorm',
    usage:GPUTextureUsage.TEXTURE_BINDING|GPUTextureUsage.COPY_DST});
  device.queue.writeTexture({texture:noise},seeds,{bytesPerRow:size,rowsPerImage:size},[size,size,size]);
  const volumeSampler=device.createSampler({addressModeU:'repeat',addressModeV:'repeat',addressModeW:'repeat',
    minFilter:'linear',magFilter:'linear'});
  const weatherLayout=device.createBindGroupLayout({entries:[
    {binding:0,visibility,buffer:{}},{binding:1,visibility,sampler:{}},{binding:9,visibility,texture:{viewDimension:'3d'}}]});
  const weatherGroup=device.createBindGroup({layout:weatherLayout,entries:[
    {binding:0,resource:{buffer:uniform}},{binding:1,resource:volumeSampler},{binding:9,resource:noise.createView()}]});
  const weatherPipelines=device.createPipelineLayout({bindGroupLayouts:[weatherLayout]});
  async function weatherPipeline(entryPoint,format){
    return device.createRenderPipelineAsync({layout:weatherPipelines,vertex:{module,entryPoint:'weatherQuad'},
      fragment:{module,entryPoint,targets:[{format}]}});
  }
  const [skyPipeline,shadowPipeline]=await Promise.all([
    weatherPipeline('skyField','rgba16float'),weatherPipeline('shadowField','r8unorm')]);
  function weatherTarget(label,pipeline,w,h,format){
    const texture=device.createTexture({label,size:[w,h],format,
      usage:GPUTextureUsage.TEXTURE_BINDING|GPUTextureUsage.RENDER_ATTACHMENT});
    return {label,view:texture.createView(),pipeline};
  }
  function weatherLevel(w,h,span){
    const hemisphere=weatherTarget('Sky hemisphere',skyPipeline,w,h,'rgba16float');
    const shadows=weatherTarget('Cloud shadows',shadowPipeline,span,span,'r8unorm');
    const group=device.createBindGroup({layout,entries:[{binding:0,resource:{buffer:uniform}},{binding:1,resource:sampler},
      {binding:2,resource:hemisphere.view},{binding:3,resource:shadows.view},{binding:9,resource:noise.createView()},
      ...textures.map((resource,i)=>({binding:[4,5,6,8][i],resource}))]});
    return {hemisphere,shadows,group,w,h};
  }
  const smallWeather=weatherLevel(320,80,96),largeWeather=weatherLevel(896,224,192);
  let previousWeather;
  function renderWeather(cmd,target){
    const pass=cmd.beginRenderPass({label:target.label,colorAttachments:[{view:target.view,clearValue:[0,0,0,0],loadOp:'clear',storeOp:'store'}]});
    pass.setPipeline(target.pipeline);pass.setBindGroup(0,weatherGroup);pass.draw(3);pass.end();
  }
  let windTravel=0,waveOffset=0,lastWind=fraction('wind'),weatherTime=-1,lastLight=-1,lastCloud=-1;
  let depth, previous=0,time=2.6,scale=Math.min(1,900/innerHeight),frames=0,elapsed=0,stopped=false;
  device.lost.then(info=>{stopped=true;message.hidden=false;message.textContent='Graphics device lost. Reload to return to the shoreline.';console.error(info.message);});
  async function render(now){
    if(stopped)return;
    const dt=previous ? (now-previous)/1000 : .016; previous=now;
    const wind=fraction('wind'),light=fraction('light'),cloud=fraction('cloud');
    const step=Math.min(dt,1);
    waveOffset+=time*.21*(lastWind-wind);
    lastWind=wind;
    windTravel+=step*(2+23*wind)/3.6;
    time+=step;elapsed+=dt;frames++;
    updateCamera(Math.min(dt,.1));
    const quality=get('quality').value;
    const factor=quality==='auto'?scale:Number(quality);
    const level=geometryLevels[factor<.70 ? 1 : 0];
    const w=Math.max(1,Math.round(canvas.clientWidth*factor)),h=Math.max(1,Math.round(canvas.clientHeight*factor));
    if(!depth||canvas.width!==w||canvas.height!==h){
      canvas.width=w;canvas.height=h;depth?.destroy();
      depth=device.createTexture({size:[w,h],format:'depth24plus',usage:GPUTextureUsage.RENDER_ATTACHMENT});
    }
    if(elapsed>=1){
      const fps=frames/elapsed;
      const triangles=(level.surface.count+level.coast.count+level.stones.count*(69+27*12))/3;
      get('stats').textContent=w+' × '+h+' pixels · '+Math.round(triangles/1000)+'k terrain and stone triangles · '+Math.round(fps)+' fps';
      if(quality==='auto')scale=Math.max(.46,Math.min(1.35,scale*(fps<29?.9:fps>54?1.045:1)));
      elapsed=0;frames=0;
    }
    const weather=w>=800 || h>=800 ? largeWeather : smallWeather;
    device.queue.writeBuffer(uniform,0,new Float32Array([w,h,time,factor,camera.x,camera.y,camera.z,camera.yaw,camera.pitch,
      light,cloud,wind,windTravel,waveOffset,weather.w,weather.h]));
    const cmd=device.createCommandEncoder();
    if(weather!==previousWeather || time-weatherTime>=.12 || light!==lastLight || cloud!==lastCloud){
      renderWeather(cmd,weather.hemisphere);renderWeather(cmd,weather.shadows);
      previousWeather=weather;
      weatherTime=time;lastLight=light;lastCloud=cloud;
    }
    const pass=cmd.beginRenderPass({colorAttachments:[{view:ctx.getCurrentTexture().createView(),clearValue:[0,0,0,1],loadOp:'clear',storeOp:'store'}],
      depthStencilAttachment:{view:depth.createView(),depthClearValue:1,depthLoadOp:'clear',depthStoreOp:'discard'}});
    pass.setBindGroup(0,weather.group);pass.setPipeline(atmosphere);pass.draw(3);
    pass.setPipeline(scene);pass.setIndexBuffer(level.surface.buffer,'uint16');pass.drawIndexed(level.surface.count);
    pass.setPipeline(bluffs);pass.setIndexBuffer(level.coast.buffer,'uint16');pass.drawIndexed(level.coast.count);
    pass.setPipeline(rocks);pass.setVertexBuffer(0,geometry);pass.setIndexBuffer(level.stones.buffer,'uint16');
    pass.drawIndexed(level.stones.count,69+27*12);
    pass.setPipeline(spray);pass.draw(6,96*4);
    pass.end();device.queue.submit([cmd.finish()]);
    sound.update(time,wind,camera.x,waveOffset);
    try { await device.queue.onSubmittedWorkDone(); } catch { return; }
    if(stopped)return;
    message.hidden=true;canvas.dataset.ready='true';
    requestAnimationFrame(render);
  }
  requestAnimationFrame(render);
}
start().catch(error=>{message.hidden=false;message.textContent=error.message;console.error(error);});
