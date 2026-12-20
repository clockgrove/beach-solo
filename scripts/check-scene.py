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


def capture(page, folder, name, width, height):
    page.set_viewport_size({"width": width, "height": height})
    page.reload()
    page.wait_for_selector("canvas[data-ready=true]", timeout=90000)
    page.evaluate("document.querySelector('#quality').value='1.35'")
    page.wait_for_function("document.querySelector('canvas').width === Math.round(innerWidth * 1.35)")
    page.evaluate("window.exportFrame = true")
    sample(page)
    (folder / name).write_bytes(base64.b64decode(page.evaluate("window.exportedFrame")))


def check(hardware_out=None):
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
        page.set_viewport_size({"width": 280, "height": 400})
        sample(page)
        assert page.locator("canvas").evaluate("(c) => c.height > c.width")
        if hardware_out:
            info = page.evaluate("""async () => {
              const adapter = await navigator.gpu.requestAdapter({powerPreference:'high-performance'});
              return [adapter.info.vendor, adapter.info.architecture, adapter.info.description];
            }""")
            assert "nvidia" in " ".join(info).lower(), info
            hardware_out.mkdir(parents=True, exist_ok=True)
            (hardware_out / "adapter.json").write_text(json.dumps(info))
            capture(page, hardware_out, "desktop.jpg", 1920, 1080)
            capture(page, hardware_out, "portrait.jpg", 390, 844)
        assert not errors, errors
        browser.close()
        server.shutdown()


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--hardware-out", type=Path)
    check(parser.parse_args().hardware_out)
