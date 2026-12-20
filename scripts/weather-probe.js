// Test-only readback of the two lighting passes. The alpha in the direction of
// the sun should agree with transmittance in the ground shadow at the camera.
(() => {
  const create = GPUDevice.prototype.createTexture;
  const createView = GPUTexture.prototype.createView;
  const owners = new WeakMap();
  GPUDevice.prototype.createTexture = function(desc) {
    if (['Sky hemisphere','Cloud shadows'].includes(desc.label)) {
      desc = {...desc, usage:desc.usage | GPUTextureUsage.COPY_SRC};
    }
    return create.call(this,desc);
  };
  GPUTexture.prototype.createView = function(...args) {
    const view = createView.apply(this,args);
    owners.set(view,this);
    return view;
  };
  const begin = GPUCommandEncoder.prototype.beginRenderPass;
  const targets = {};
  let updated = false;
  GPUCommandEncoder.prototype.beginRenderPass = function(desc) {
    if (['Sky hemisphere','Cloud shadows'].includes(desc.label)) {
      targets[desc.label] = owners.get(desc.colorAttachments[0].view);
      updated = true;
    }
    return begin.call(this,desc);
  };
  window.takeWeatherUpdate = () => {const flag=updated;updated=false;return flag;};
  window.readWeather = async (device,uniforms) => {
    const sky=targets['Sky hemisphere'], shadow=targets['Cloud shadows'];
    const elev=-.06+.23*uniforms[9],mu=Math.sin(elev);
    const u=.5+Math.atan2(.33,.944)/(2*Math.PI);
    const x=Math.floor(u*sky.width), y=Math.floor(Math.sqrt(Math.max(0,mu))*sky.height);
    const row=Math.ceil(shadow.width/256)*256;
    const buffer=device.createBuffer({size:256+row*shadow.height,usage:GPUBufferUsage.MAP_READ|GPUBufferUsage.COPY_DST});
    const enc=device.createCommandEncoder();
    enc.copyTextureToBuffer({texture:sky,origin:[x,y]}, {buffer}, [1,1]);
    enc.copyTextureToBuffer({texture:sky,origin:[x,Math.floor(Math.sqrt(.045)*sky.height)]}, {buffer,offset:8}, [1,1]);
    enc.copyTextureToBuffer({texture:shadow}, {buffer,offset:256,bytesPerRow:row}, [shadow.width,shadow.height]);
    device.queue.submit([enc.finish()]);
    await buffer.mapAsync(GPUMapMode.READ);
    const data=buffer.getMappedRange();
    const halves=new Uint16Array(data);
    function decode(bits){
      const exp=(bits>>10)&31;
      return exp ? (1+(bits&1023)/1024)*2**(exp-15) : (bits&1023)*2**-24;
    }
    const throughCloud=decode(halves[3]);
    const horizonRGB=[4,5,6].map(i=>decode(halves[i]));
    const pixels=new Uint8Array(data,256);
    const at=(i,j)=>pixels[j*row+i]/255;
    // Project the camera onto sea level along the incident ray, as the material shader does.
    const projection=uniforms[5]/Math.max(.003,Math.tan(elev));
    const texel = (p,axis) => {
      const delta=(p-Math.floor(axis/32)*32)/2304;
      const q=2*delta/(.18+Math.sqrt(.18*.18+3.28*Math.abs(delta)));
      return (.5+.5*q)*shadow.width-.5;
    };
    const sx=texel(uniforms[4]-.33*projection,uniforms[4]);
    const sz=texel(uniforms[6]-.944*projection,uniforms[6]);
    const ix=Math.floor(sx),iz=Math.floor(sz),fx=sx-ix,fz=sz-iz;
    const shadowAtEye=(1-fz)*((1-fx)*at(ix,iz)+fx*at(ix+1,iz))
                     +fz*((1-fx)*at(ix,iz+1)+fx*at(ix+1,iz+1));
    const values=[];
    for(let j=2;j<shadow.height;j+=5) for(let i=2;i<shadow.width;i+=5) values.push(Math.round(255*at(i,j)));
    buffer.unmap();buffer.destroy();
    return {throughCloud,shadowAtEye,horizonRGB,values,uniforms};
  };
})();
