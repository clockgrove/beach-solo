# Malibu

A live WebGPU shoreline at golden hour. Watch a set arrive, follow the foam up the beach, then crouch to catch the sky reflected in the retreating wash.

![Frame rendered by the shoreline shader showing the low sun, breaking surf, rocks and wet sand](docs/shoreline.jpg)

## Visit the shoreline

[Open the live shoreline on GitHub Pages](https://clockgrove.github.io/beach-solo/). To run the same scene locally, start a static server from the repository root, then open **http://localhost:3000** in a WebGPU-capable browser with graphics acceleration.

```sh
python3 -m http.server 3000 --directory site
```

Drag to look. Walk with **WASD** or the **arrow keys**. On a touchscreen, hold the arrow buttons to walk along the waterline. Press **C** or use **Crouch** to lower your eye to the wash. **Sound** starts the break, hiss and pebble wash. In **Conditions**, change the sun, cloud cover, wind or render quality. The panel reports the actual resolution and frame rate.

## How it works

The renderer intersects camera rays with a moving wave field and a sloping beach measured in metres. The incoming crest, shallow sheet, foam and stranded wet line share shore coordinates. Recently flooded sand retains its reflection as it drains. Instanced stones intersect the same depth buffer as the water, and short-lived spray follows the crests downwind. A pair of photographed sky hemispheres supplies the sky and its reflection. All assets ship with the site.

Adaptive quality adjusts the number of pixels drawn. All quality settings use the same geometry, materials and animation. Surf audio is synthesized in the browser and follows the phase of the wash.

## Rendering checks and deployment

CI runs `python scripts/check-scene.py` with Playwright and Chrome installed. It reads pixels from two animated frames, exercises weather, sound and crouch controls, then checks a portrait render. The README image is a WebGPU color-buffer capture. For hardware captures on a machine with the repository GPU service, run:

```sh
node scripts/gpu-capture.mjs --out shots --ready "document.querySelector('canvas')?.dataset.ready" "/site/@1920x1080" "/site/@390x844"
```

The first publication serves the root of `gh-pages`. For subsequent releases from `main`, select **GitHub Actions** in the repository’s Pages settings. The included workflow deploys only `site/` and has read-only access to repository contents.

[Creative brief](docs/BRIEF.md) · [Asset credits](CREDITS.md) · [Reference photographs](reference/SOURCES.md) · [MIT license](LICENSE)
