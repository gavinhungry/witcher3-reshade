ReShade shaders
===============

These two shaders for The Witcher 3 add animated film grain and zoom
storybook recaps to fit ultrawide displays. You can use either shader
on its own or enable both.

Installation
------------

1. Install [ReShade](https://reshade.me/) for the `witcher3.exe` you
   use to launch the game. Include the standard effects package for
   `ReShade.fxh`.
2. Copy the `.fx` files you want from [reshade-shaders](reshade-shaders/)
   into ReShade's shader folder, usually `reshade-shaders/Shaders`
   next to `witcher3.exe`.
3. Launch the game and open the ReShade overlay (**Home** by default).
   Enable `FineFilmGrain`, `UltrawideStorybook` or both.

Configuration
-------------

Adjust each shader's settings in the ReShade overlay.

### Fine Film Grain

Use **Intensity** and **Grain size** to control how visible the grain
is. Set **Coarse grain mix** to `0` for fine grain only. Lower
**Animation rate** for slower changes or set it to `0` to freeze the
pattern.

### Ultrawide Storybook

Leave **Recap zoom** on **Automatic** to detect black bars during
recaps. **Force zoom** affects the entire game, so switch back to
**Automatic** after testing.

At 3440×1440, set **Zoom adjustment (%)** to `0` to fill the width or
`-2` to keep nearly the full picture height. If dark gameplay triggers
the zoom, lower **Black bar threshold**. If gray borders go undetected,
raise it slightly.

Uninstallation
--------------

Close the game and delete `FineFilmGrain.fx` and `UltrawideStorybook.fx`
from ReShade's shader folder if installed.
