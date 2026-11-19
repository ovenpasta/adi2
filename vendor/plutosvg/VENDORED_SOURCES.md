Vendored upstream sources

- `plutosvg/source/*` copied from plutosvg v0.0.8:
  - https://github.com/sammycage/plutosvg/tree/fd8a080b3d0bccc41f1ae708d3785e7f08398a58/source
- `plutosvg/plutovg/source/*` and `plutosvg/plutovg/include/*` copied from:
  - https://github.com/sammycage/plutovg/tree/1a8412d0574c4345dd7ef8a91ce7b58c7dcfe253/source
  - https://github.com/sammycage/plutovg/tree/1a8412d0574c4345dd7ef8a91ce7b58c7dcfe253/include

Local patches:

- `source/plutosvg.c`: `render_use` counts each `<use>` toward
  `MAX_RENDER_DEPTH` (256), as `render_children` counts nesting, and
  draws nothing past it; the define moves ahead of `render_use`.
  Upstream a chain of `<use>` each naming the next recursed without
  bound: a page's SVG of 20,000 took 3.4 MiB of stack.

License files:
- `plutosvg/LICENSE.plutosvg`
- `plutosvg/plutovg/LICENSE`
