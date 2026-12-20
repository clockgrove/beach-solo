"""Render using the installed Chrome. Set CHROME_BIN to choose another binary."""
import argparse
import base64
import functools
import json
import http.server
import os
from pathlib import Path
import shutil
import threading

from playwright.sync_api import sync_playwright

ROOT = Path(__file__).resolve().parents[1]

# Read actual pixels before presentation. Some headless compositors return a
# transparent browser screenshot even though the WebGPU color target is valid.
PROBE = """
(() => {
  const configure = GPUCanvasContext.prototype.configure;
  const getTexture = GPUCanvasContext.prototype.getCurrentTexture;
  const submit = GPUQueue.prototype.submit;
  const write = GPUQueue.prototype.writeBuffer;
  let uniforms;
  GPUQueue.prototype.writeBuffer = function(buffer, offset, data, ...args) {
    if (window.motionFrame && data instanceof Float32Array && data.length === 16) {
      const {time, travel, phase} = window.motionFrame;
      data[2]=time; data.set([0,1.75,-3.4,.50,-.065],4);
      data[12]=travel; data[13]=phase;
    }
    if (window.photo && data instanceof Float32Array && data.length === 16) {
      const {time, eye, yaw, pitch, sun, cloud, wind} = window.photo;
      data[2] = time;
      data.set([...eye, yaw, pitch, sun, cloud, wind], 4);
      data[12] = time*(2+23*wind)/3.6;
      data[13] = 0;
    }
    if (data instanceof Float32Array && data.length === 16) uniforms = [...data];
    return write.call(this, buffer, offset, data, ...args);
  };
  let device, texture;
  GPUCanvasContext.prototype.configure = function (config) {
    device = config.device;
    configure.call(this, {...config, usage: GPUTextureUsage.RENDER_ATTACHMENT | GPUTextureUsage.COPY_SRC});
  };
  GPUCanvasContext.prototype.getCurrentTexture = function () {
    texture = getTexture.call(this);
    return texture;
  };
  GPUQueue.prototype.submit = function (commands) {
    submit.call(this, commands);
    const weatherUpdated = window.takeWeatherUpdate();
    if (!window.requestSample || !texture || !weatherUpdated) return;
    if (window.captureSize &&
        (texture.width !== window.captureSize[0] || texture.height !== window.captureSize[1])) return;
    window.requestSample = false;
    if (window.checkWeather) window.readWeather(device,uniforms).then(data=>window.weatherReading=data);
    const width = texture.width, height = texture.height;
    const pitch = Math.ceil(width * 4 / 256) * 256;
    const buffer = device.createBuffer({size: pitch * height, usage: GPUBufferUsage.COPY_DST | GPUBufferUsage.MAP_READ});
    const encoder = device.createCommandEncoder();
    encoder.copyTextureToBuffer({texture}, {buffer, bytesPerRow: pitch}, [width,height]);
    submit.call(this, [encoder.finish()]);
    buffer.mapAsync(GPUMapMode.READ).then(() => {
      const bytes = new Uint8Array(buffer.getMappedRange());
      const sample = [];
      for (let y=8; y<height; y+=13) for (let x=7; x<width; x+=11) {
        sample.push(bytes[pitch*y+x*4+1]);
      }
      if (window.checkWeather) {
        // Follow the offshore glitter column as viewed by the actual camera.
        // The top of the sea just below the horizon stays clear of shore foam.
        const [yaw,tilt]=uniforms.slice(7,9), az=Math.atan2(.33,.944)-yaw;
        const red=texture.format.startsWith('bgra') ? 2 : 0;
        let light=0, count=0;
        for (let elev=-.055;elev<-.012;elev+=.003) for(let delta=-.026;delta<.027;delta+=.005) {
          const along=Math.cos(elev)*Math.cos(az+delta);
          const w=along*Math.cos(tilt)+Math.sin(elev)*Math.sin(tilt);
          const x=Math.floor(width/2+height/1.24*Math.cos(elev)*Math.sin(az+delta)/w);
          const y=Math.floor(height/2-height/1.24*(Math.sin(elev)*Math.cos(tilt)-along*Math.sin(tilt))/w);
          if(x>=0 && x<width && y>=0 && y<height){light+=bytes[y*pitch+x*4+red];count++;}
        }
        window.columnRed=light/Math.max(1,count);
      }
      if (window.exportFrame) {
        const image = new ImageData(width, height);
        const blueFirst = texture.format.startsWith("bgra");
        for (let y=0; y<height; y++) for (let x=0; x<width; x++) {
          const src=y*pitch+x*4, dst=(y*width+x)*4;
          image.data[dst]=bytes[src+(blueFirst?2:0)];
          image.data[dst+1]=bytes[src+1];
          image.data[dst+2]=bytes[src+(blueFirst?0:2)];
          image.data[dst+3]=255;
        }
        const canvas = document.createElement("canvas");
        canvas.width=width; canvas.height=height;
        canvas.getContext("2d").putImageData(image,0,0);
        window.exportedFrame=canvas.toDataURL("image/jpeg",.95).split(",")[1];
      }
      buffer.unmap();
      buffer.destroy();
      window.frameSample = sample;
    });
  };
})();
"""


def sample(page):
    page.evaluate("window.frameSample = null; window.requestSample = true")
    page.wait_for_function("window.frameSample", timeout=90000)
    result = page.evaluate("window.frameSample")
    assert max(result) - min(result) > 40, "Rendered image lacks tonal range"
    return result


def check_conditions(page):
    # Operate the real controls while animation runs. The sky and shadow samples
    # come from the same submitted frame, including while the wind is changing.
    def reading(light, cloud, wind):
        for name, value in (("light", light), ("cloud", cloud), ("wind", wind)):
            page.locator("#" + name).fill(str(value))
        page.evaluate("window.checkWeather=true; window.weatherReading=null")
        pixels = sample(page)
        page.wait_for_function("window.weatherReading", timeout=90000)
        result = page.evaluate("window.weatherReading")
        result["skyMean"] = sum(pixels[:len(pixels)//4]) / (len(pixels)//4)
        result["glitter"] = page.evaluate("window.columnRed")
        return result

    clear = reading(100, 0, 10)
    assert min(clear["values"]) == 255
    warm = reading(54, 0, 10)
    sunset = reading(24, 0, 10)
    dusk = reading(0, 0, 10)
    assert clear["skyMean"] > warm["skyMean"] > dusk["skyMean"], "Sky failed to darken through sunset"
    assert sunset["horizonRGB"][0]/sunset["horizonRGB"][2] > clear["horizonRGB"][0]/clear["horizonRGB"][2], "Horizon failed to redden"
    assert max(dusk["values"]) == 0, "Direct light survived below the horizon"
    broken = reading(70, 50, 100)
    moving = reading(70, 50, 100)
    ceiling = reading(70, 100, 100)
    reopening = reading(70, 32, 100)
    clear_again = reading(70, 0, 10)
    for result in (broken, moving, ceiling, reopening):
        assert abs(result["throughCloud"] - result["shadowAtEye"]) < .10, (result["throughCloud"], result["shadowAtEye"], result["uniforms"])
    assert max(broken["values"]) - min(broken["values"]) > 90, "Broken sky failed to cast broken shadows"
    assert moving["values"] != broken["values"], "Cloud shadows stopped moving in high wind"
    # Changing wind alters phase velocity without teleporting a crest.
    def wave_phase(read):
        u = read["uniforms"]
        return u[2]*(.82+.21*u[11])+u[13]
    dt = broken["uniforms"][2]-dusk["uniforms"][2]
    advance = wave_phase(broken)-wave_phase(dusk)
    assert dt*.819 <= advance <= dt*1.031, "Wind change displaced the wave train"
    assert moving["uniforms"][12] > broken["uniforms"][12], "Wind travel stopped"
    assert sum(ceiling["values"]) < sum(reopening["values"]) * .22, "Overcast failed to close in"
    assert clear_again["glitter"] > ceiling["glitter"]+12, ("Glitter persisted under overcast", clear_again["glitter"], ceiling["glitter"])
    assert min(clear_again["values"]) == 255, "Shadows persisted after clouds cleared"
    page.evaluate("window.checkWeather=false")
    return {
        "skyGreenMeanGoldenToDusk": [round(read["skyMean"], 1) for read in (clear, warm, sunset, dusk)],
        "glitterRedClearAndOvercast": [round(read["glitter"], 1) for read in (clear_again, ceiling)],
        "cloudAndGroundTransmittance": [[round(read[key], 3) for key in ("throughCloud", "shadowAtEye")]
                                        for read in (broken, moving, ceiling, reopening)],
    }


# Times are simulation seconds, positions are metres, angles are radians.
# These poses remain fixed across revisions so a weather change or camera
# movement cannot masquerade as a material improvement.
def photo(time, eye=(0, 1.87, -4.6), yaw=.78, pitch=-.155, sun=.63, cloud=.47, wind=.42):
    return dict(time=time, eye=eye, yaw=yaw, pitch=pitch, sun=sun, cloud=cloud, wind=wind)


VIEWS = {
    "shoreline": photo(2.8),
    "receding": photo(6.3),
    "swash": photo(3.5, (-1.3, 1.34, -4.48), .62, -.72, cloud=.88),
    "strand": photo(6.7, (6, 1.72, -1.45), -1.55, -.43, sun=.87, cloud=.49),
    "sun-path": photo(4.5, (0, 1.75, -1.8), .32, -.065, cloud=.36),
    "portrait": photo(3.8, yaw=.49),
}


def capture(page, folder, name, width, height, pose):
    viewport = {"width": width, "height": height}
    if page.viewport_size != viewport:
        page.set_viewport_size(viewport)
    page.evaluate("""pose => {
      window.photo = pose;
      document.querySelector('#quality').value = '1.35';
      window.captureSize = [Math.round(innerWidth * 1.35), Math.round(innerHeight * 1.35)];
      window.exportFrame = true;
      window.exportedFrame = null;
      window.requestSample = true;
    }""", pose)
    page.wait_for_function("window.exportedFrame", timeout=120000)
    (folder / (name + ".jpg")).write_bytes(base64.b64decode(page.evaluate("window.exportedFrame")))


def capture_motion(page, folder):
    # Drive the public sliders while advancing both simulation integrals at a
    # fixed cadence. Playback therefore has the same wave and wind speeds on
    # hardware and software WebGPU, regardless of capture throughput.
    keys = [(0, 92, 0, 12), (3, 72, 46, 35), (6, 70, 65, 100),
            (8, 70, 100, 100), (10, 68, 88, 100), (12, 46, 38, 62),
            (14, 17, 12, 24), (16, 0, 0, 12)]
    folder.mkdir(parents=True, exist_ok=True)
    page.set_viewport_size({"width": 680, "height": 384})
    page.evaluate("""() => {
      document.querySelector('#quality').value='.8';
      window.photo=null; window.captureSize=[Math.round(innerWidth*.8),Math.round(innerHeight*.8)];
    }""")
    travel = phase = 0
    last_wind = keys[0][3] / 100
    for frame in range(81):
        seconds = frame / 5
        a, b = next((a, b) for a, b in zip(keys, keys[1:]) if a[0] <= seconds <= b[0])
        f = (seconds - a[0]) / (b[0] - a[0])
        light, cloud, wind = [round(x+(y-x)*f) for x, y in zip(a[1:], b[1:])]
        t = 2.8 + seconds
        if frame:
            phase += (t-.2)*.21*(last_wind-wind/100)
            travel += .2*(2+23*wind/100)/3.6
        last_wind = wind/100
        page.evaluate("""([light,cloud,wind,time,travel,phase])=>{
          for(const [name,value] of Object.entries({light,cloud,wind})){
            const slider=document.querySelector('#'+name);
            slider.value=value; slider.dispatchEvent(new Event('input',{bubbles:true}));
          }
          window.motionFrame={time,travel,phase};
          window.exportFrame=true; window.exportedFrame=null; window.requestSample=true;
        }""", [light, cloud, wind, t, travel, phase])
        page.wait_for_function("window.exportedFrame", timeout=90000)
        (folder / f"{frame:03}.jpg").write_bytes(base64.b64decode(page.evaluate("window.exportedFrame")))


def check(hardware_out=None, comparison_out=None, motion_out=None):
    handler = functools.partial(http.server.SimpleHTTPRequestHandler, directory=ROOT / "site")
    with http.server.ThreadingHTTPServer(("127.0.0.1", 0), handler) as server, sync_playwright() as pw:
        threading.Thread(target=server.serve_forever, daemon=True).start()
        chrome = os.getenv("CHROME_BIN") or shutil.which("google-chrome") or shutil.which("chromium")
        icds = [Path("/usr/lib/chromium/vk_swiftshader_icd.json")]
        if chrome:
            icds.append(Path(chrome).resolve().parent / "vk_swiftshader_icd.json")
        flags = ["--enable-features=Vulkan", "--disable-vulkan-surface", "--enable-unsafe-webgpu"]
        if hardware_out:
            flags.extend(["--use-angle=vulkan", "--ignore-gpu-blocklist"])
        else:
            flags.extend(["--use-angle=swiftshader", "--enable-unsafe-swiftshader", "--disable-gpu-watchdog"])
            for icd in icds:
                if icd.exists():
                    os.environ.setdefault("VK_ICD_FILENAMES", str(icd))
                    break
        browser = pw.chromium.launch(executable_path=chrome, env=dict(os.environ), args=flags)
        page = browser.new_page(viewport={"width": 400, "height": 280})
        errors = []
        page.on("pageerror", lambda error: errors.append(str(error)))
        page.on("console", lambda msg: errors.append(msg.text) if msg.type == "error" else None)
        page.add_init_script(path=ROOT / "scripts/weather-probe.js")
        page.add_init_script(PROBE)
        page.goto(f"http://127.0.0.1:{server.server_port}/")
        page.wait_for_function("""document.querySelector('canvas').dataset.ready ||
            document.querySelector('#message').textContent !== 'Opening the shoreline…'""", timeout=90000)
        assert page.locator("canvas").get_attribute("data-ready"), (errors, page.locator("#message").text_content())
        page.get_by_role("button", name="Conditions").click()
        page.locator("#quality").select_option(".8")
        first, second = sample(page), sample(page)
        assert first != second, "Surf failed to animate"
        conditions = check_conditions(page)
        print(json.dumps(conditions), flush=True)
        page.locator("#cloud").fill("100")
        page.locator("#light").fill("18")
        page.locator("#wind").fill("80")
        page.get_by_role("button", name="Crouch").click()
        page.get_by_role("button", name="Sound off").click()
        assert page.get_by_role("button", name="Sound on").get_attribute("aria-pressed") == "true"
        page.keyboard.press("Escape")
        page.locator("#quality").evaluate("(element) => { element.value = '.55'; }")
        page.set_viewport_size({"width": 280, "height": 400})
        sample(page)
        assert page.locator("canvas").evaluate("(c) => c.height > c.width")
        folder = hardware_out or comparison_out
        if folder:
            info = page.evaluate("""async () => {
              const adapter = await navigator.gpu.requestAdapter({powerPreference:'high-performance'});
              return [adapter.info.vendor, adapter.info.architecture, adapter.info.description];
            }""")
            if hardware_out:
                assert "nvidia" in " ".join(info).lower(), info
            folder.mkdir(parents=True, exist_ok=True)
            (folder / "adapter.json").write_text(json.dumps(info))
            (folder / "weather.json").write_text(json.dumps(conditions, indent=2))
            for name, pose in VIEWS.items():
                size = (390, 844) if name == "portrait" else (1200, 750)
                capture(page, folder, name, *size, pose)
        if motion_out:
            capture_motion(page, motion_out)
        assert not errors, errors
        browser.close()
        server.shutdown()


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    output = parser.add_mutually_exclusive_group()
    output.add_argument("--hardware-out", type=Path)
    output.add_argument("--comparison-out", type=Path)
    parser.add_argument("--motion-out", type=Path)
    args = parser.parse_args()
    check(args.hardware_out, args.comparison_out, args.motion_out)
