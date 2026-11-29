# Formula / LaTeX parity

Compare the editor's formula drawing (`DRAW-TEX-BOX`, the same path the panel
and the SVG exporter use) with `pdflatex` for a fixed set of formulas.

```sh
cd eikonal
sbcl --non-interactive --load dev/tools/formula-parity/export-formulas.lisp
python3 dev/tools/formula-parity/compare.py
```

Output: one row per formula with width/height ratios (normalized by the plain
`x` width, which removes the CM10-vs-lmroman17 optical-size factor) and the
best-shift IoU after scaling the editor SVG to the LaTeX x width.  The JSON is
`output/report.json`; the rasters are under `output/work/`.

Requires `pdflatex`, `pdftoppm`, `rsvg-convert`, Pillow and numpy.  The LaTeX
reference is `\displaystyle` at 26pt; the editor formulas are display objects
at the same size.
