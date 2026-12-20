# Credits

The scene ships seven photo-derived textures released under [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/).

| Local file | Asset and creators | Adaptation |
| --- | --- | --- |
| `site/assets/sky.jpg` | [Qwantani Sunset (Pure Sky)](https://polyhaven.com/a/qwantani_sunset_puresky) · Greg Zaal and Jarod Guest | Tone-mapped RGBE panorama, cropped to the upper hemisphere |
| `site/assets/cirrus.jpg` | [Kloppenheim 06 (Pure Sky)](https://polyhaven.com/a/kloppenheim_06_puresky) · Greg Zaal and Jarod Guest | Tone-mapped the partly cloudy sky hemisphere and aligned its sun direction |
| `site/assets/clouds.jpg` | [Industrial Sunset (Pure Sky)](https://polyhaven.com/a/industrial_sunset_puresky) · Sergej Majboroda and Jarod Guest | Same conversion |
| `site/assets/sand.jpg` | [Coast Sand 02](https://polyhaven.com/a/coast_sand_02) · Rob Tuytel | 1K diffuse scan |
| `site/assets/stone.jpg` | [Rock Boulder Dry](https://polyhaven.com/a/rock_boulder_dry) · Dimitrios Savva and Rico Cilliers | 1K diffuse scan |
| `site/assets/damp-sand.jpg` | [Damp Beach Sand](https://polyhaven.com/a/damp_beach_sand) · Dimitrios Savva | Packed the tangent-space normal XY and diffuse luminance into one texture |
| `site/assets/sea-foam.jpg` | [Wave Receding on the Sand](https://commons.wikimedia.org/wiki/File:Wave_Receding_on_the_Sand.jpg) · Alabama Extension (Justin Miller) | Rectified a patch of foam, isolated its coverage and blended the tile borders |

The shoreline geometry, surface noise atlas, shaders, interface and synthesized audio are original work under the [repository MIT license](LICENSE). The browser provides WebGPU and Web Audio. The comparison photographs retain their individual licenses and credits in [reference/SOURCES.md](reference/SOURCES.md).

The browser integration check uses [Microsoft Playwright](https://github.com/microsoft/playwright-python) (Apache License 2.0). The Pages workflow uses GitHub's [configure-pages](https://github.com/actions/configure-pages), [upload-pages-artifact](https://github.com/actions/upload-pages-artifact) and [deploy-pages](https://github.com/actions/deploy-pages) actions (MIT).
