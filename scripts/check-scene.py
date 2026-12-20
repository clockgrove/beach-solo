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
  GPUQueue.prototype.writeBuffer = function(buffer, offset, data, ...args) {
    if (window.photo && data instanceof Float32Array && data.length === 12) {
      const {time, eye, yaw, pitch, sun, cloud, wind} = window.photo;
      data[2] = time;
      data.set([...eye, yaw, pitch, sun, cloud, wind], 4);
    }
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
    if (!window.requestSample || !texture) return;
    if (window.captureSize &&
        (texture.width !== window.captureSize[0] || texture.height !== window.captureSize[1])) return;
    window.requestSample = false;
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


def check(hardware_out=None, comparison_out=None):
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
        page.add_init_script(PROBE)
        page.goto(f"http://127.0.0.1:{server.server_port}/")
        page.wait_for_function("""document.querySelector('canvas').dataset.ready ||
            document.querySelector('#message').textContent !== 'Opening the shoreline…'""", timeout=90000)
        assert page.locator("canvas").get_attribute("data-ready"), (errors, page.locator("#message").text_content())
        page.get_by_role("button", name="Conditions").click()
        page.locator("#quality").select_option(".8")
        first, second = sample(page), sample(page)
        assert first != second, "Surf failed to animate"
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
            for name, pose in VIEWS.items():
                size = (390, 844) if name == "portrait" else (1200, 750)
                capture(page, folder, name, *size, pose)
        assert not errors, errors
        browser.close()
        server.shutdown()


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    output = parser.add_mutually_exclusive_group()
    output.add_argument("--hardware-out", type=Path)
    output.add_argument("--comparison-out", type=Path)
    args = parser.parse_args()
    check(args.hardware_out, args.comparison_out)
