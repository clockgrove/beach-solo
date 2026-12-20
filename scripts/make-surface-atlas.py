"""Rebuild the shoreline's periodic grain and bubble-cell material (NumPy, Pillow)."""
import argparse
from pathlib import Path

import numpy as np
from PIL import Image


def build():
    random = np.random.default_rng(311)
    size, cells = 512, 32

    def turbulence(frequency):
        field = (random.random((frequency, frequency)) * 255).astype("uint8")
        tiled = Image.fromarray(np.tile(field, (3, 3)))
        enlarged = tiled.resize((size*3, size*3), Image.Resampling.BICUBIC)
        return np.asarray(enlarged)[size:size*2, size:size*2] / 255

    y, x = np.mgrid[:size, :size] / size * cells
    x += (turbulence(24)-.5)*.83
    y += (turbulence(20)-.5)*.83
    sites = .12 + .76 * random.random((cells, cells, 2))
    ix, iy = np.floor(x).astype(int), np.floor(y).astype(int)
    distances = []
    for dy in range(-2, 3):
        for dx in range(-2, 3):
            cx, cy = ix+dx, iy+dy
            site = sites[cy % cells, cx % cells]
            distances.append(np.hypot(x-cx-site[:, :, 0], y-cy-site[:, :, 1]))
    nearest = np.partition(distances, 1, axis=0)
    # A small difference means two bubble centres share a cell wall here.
    walls = np.clip(nearest[1]-nearest[0], 0, 1)
    grain = .53*turbulence(8) + .26*turbulence(18) + .14*turbulence(40) + .07*turbulence(100)
    channels = np.stack([walls, grain, random.random(x.shape)], axis=2)
    return Image.fromarray((channels*255).astype("uint8"))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path)
    build().save(parser.parse_args().output, quality=97, subsampling=0)
