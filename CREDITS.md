# Credits

The scene ships three material scans released under [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/).

| Local file | Asset and creators | Adaptation |
| --- | --- | --- |
| `site/assets/sand.jpg` | [Coast Sand 02](https://polyhaven.com/a/coast_sand_02) · Rob Tuytel | 1K diffuse scan |
| `site/assets/stone.jpg` | [Rock Boulder Dry](https://polyhaven.com/a/rock_boulder_dry) · Dimitrios Savva and Rico Cilliers | 1K diffuse scan |
| `site/assets/damp-sand.jpg` | [Damp Beach Sand](https://polyhaven.com/a/damp_beach_sand) · Dimitrios Savva | Packed the tangent-space normal XY and diffuse luminance into one texture |

The shoreline geometry, surface noise atlas, atmospheric scattering, procedural cloud volume, foam, shaders, interface and synthesized audio are original work under the [repository MIT license](LICENSE). The browser provides WebGPU and Web Audio. The original bubble-cell and grain atlas can be rebuilt with [its generator](scripts/make-surface-atlas.py), which uses [NumPy](https://numpy.org/doc/stable/license.html) (BSD-3-Clause) and [Pillow](https://pillow.readthedocs.io/en/stable/about.html#license) (HPND). The comparison photographs retain their individual licenses and credits in [reference/SOURCES.md](reference/SOURCES.md).

The browser integration check uses [Microsoft Playwright](https://github.com/microsoft/playwright-python) (Apache License 2.0). The Pages workflow uses GitHub's [configure-pages](https://github.com/actions/configure-pages), [upload-pages-artifact](https://github.com/actions/upload-pages-artifact) and [deploy-pages](https://github.com/actions/deploy-pages) actions (MIT).
