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

A camera-centred mesh places its finest rings in the wash. Each incoming crest drives a bore up the sloping bed. Its depth tapers to zero at the leading edge. The sand records recent inundation, holds a sky reflection and drains as the foam strands. A rectified photograph supplies the structure of the bubble rafts. Breaker foam travels shoreward while the thin sheet stretches and reverses.

The sea, pebbles, rocks, spray and coastal bluffs share a depth buffer. Stone darkens near the waterline and carries rivulets after the crest passes. Three photographed sky hemispheres supply clear, partly cloudy and overcast light. Low quality reduces mesh detail and pixel count. Conditions shows resolution, triangle count and frame rate. The synthesized break and hiss follow the same wave phase as the swash.

## Frames beside the photographs

Each scene frame links to the full WebGPU color-buffer capture. The comparison photographs depict different beaches, camera positions and weather. Their photographers and licenses are listed in [reference/SOURCES.md](reference/SOURCES.md).

| View | Rendered scene | Reference photograph |
| --- | --- | --- |
| Low sun and glitter path | [![Sun reflected in the breaking sea](docs/sun-path.jpg)](docs/sun-path.jpg) | [![Golden sun and its broken reflection at Norderney](reference/open-sea-glitter.jpg)](reference/open-sea-glitter.jpg) |
| Foam on the shallow sheet | [![Close view of open foam and sand](docs/swash.jpg)](docs/swash.jpg) | [![White bubble rafts on the receding swash](reference/swash-foam.jpg)](reference/swash-foam.jpg) |
| Drained sand looking along the shore | [![Clouds reflected on the wet strand](docs/strand.jpg)](docs/strand.jpg) | [![Clouds mirrored on wet sand](reference/wet-sand-sheen.jpg)](reference/wet-sand-sheen.jpg) |

In the sun-facing view, the bright reflection separates into horizontal facets outside the breaker and spreads across the shallow film. The Norderney reference has darker clouds and deeper shadows. In the close view, clear openings interrupt the white swash, with a brighter lip at the moving edge. Looking along the strand puts the sun outside the frame and makes the reflected clouds easier to see. The reference has a wider expanse of smooth wet sand.

[Portrait frame](docs/portrait.jpg) · [Receding wash at the opening viewpoint](docs/receding.jpg)

## Rendering checks and deployment

CI runs `python scripts/check-scene.py` with Playwright and Chrome installed. It reads pixels from two animated frames, exercises weather, sound and crouch controls, then checks a portrait render. The comparison suite fixes the camera, weather and simulation time for each view. To reproduce the desktop and portrait captures using Chromium and SwiftShader, run

```sh
python scripts/check-scene.py --comparison-out shots
```

The hardware workflow uses the same views and records the adapter identity. For a separate capture on a machine with the repository GPU service, run

```sh
node scripts/gpu-capture.mjs --out shots --ready "document.querySelector('canvas')?.dataset.ready" "/site/@1920x1080" "/site/@390x844"
```

The first publication serves the root of `gh-pages`. For subsequent releases from `main`, select **GitHub Actions** in the repository’s Pages settings. The included workflow deploys only `site/` and has read-only access to repository contents.

[Creative brief](docs/BRIEF.md) · [Asset credits](CREDITS.md) · [Reference photographs](reference/SOURCES.md) · [MIT license](LICENSE)
