"""Render using the installed Chrome. Set CHROME_BIN to choose another binary."""
import functools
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


def check():
    handler = functools.partial(http.server.SimpleHTTPRequestHandler, directory=ROOT / "site")
    with http.server.ThreadingHTTPServer(("127.0.0.1", 0), handler) as server, sync_playwright() as pw:
        threading.Thread(target=server.serve_forever, daemon=True).start()
        chrome = os.getenv("CHROME_BIN") or shutil.which("google-chrome") or shutil.which("chromium")
        icds = [Path("/usr/lib/chromium/vk_swiftshader_icd.json")]
        if chrome:
            icds.append(Path(chrome).resolve().parent / "vk_swiftshader_icd.json")
        for icd in icds:
            if icd.exists():
                os.environ.setdefault("VK_ICD_FILENAMES", str(icd))
                break
        browser = pw.chromium.launch(executable_path=chrome, env=dict(os.environ), args=[
            "--enable-features=Vulkan", "--use-angle=swiftshader", "--disable-vulkan-surface",
            "--enable-unsafe-webgpu", "--enable-unsafe-swiftshader", "--disable-gpu-watchdog",
        ])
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
        assert not errors, errors
        browser.close()
        server.shutdown()


if __name__ == "__main__":
    check()
