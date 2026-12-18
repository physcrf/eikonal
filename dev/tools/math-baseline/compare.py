#!/usr/bin/env python3
"""Compile the default-font reference and compare it with eikonal's SVGs.

    MF2_IDS=eq-0062,inl-0045 sbcl --non-interactive \
      --load dev/tools/math-baseline/export-formulas.lisp
    python3 dev/tools/math-baseline/compare.py eq-0062 inl-0045

Each formula is compiled in output/tex with pdflatex, rasterized at 600 dpi,
and compared with eikonal's SVG of the same formula.  The synthetic ref-x
formula supplies the global scale, so the report separates scale from shape.
The comparison always prints raw ratios as well; normalizing cannot hide a
size-only mismatch.
"""
from __future__ import annotations

import json
import re
import shutil
import subprocess
import sys
import concurrent.futures
from pathlib import Path

try:
    import numpy as np
    from PIL import Image, ImageDraw
except ImportError:  # pragma: no cover
    raise SystemExit("需要 Pillow 与 numpy")
try:
    from scipy.signal import fftconvolve
except ImportError:  # pragma: no cover - the direct scan is the fallback
    fftconvolve = None

HERE = Path(__file__).resolve().parent
OUT = HERE / "output"
TEX = OUT / "tex"
BASELINE = OUT / "baseline"
EIKONAL = OUT / "eikonal"
WORK = OUT / "work"
COMPARE = OUT / "compare"
PREAMBLE = TEX / "preamble.tex"
EIKONAL_METRICS = OUT / "eikonal-metrics.tsv"
DPI = 600
PT = 72.0 / DPI
REF_ID = "ref-x"


def run(cmd: list[str], cwd: Path | None = None) -> subprocess.CompletedProcess:
    return subprocess.run(cmd, cwd=cwd, check=True, text=True, capture_output=True)


def manifest_ids() -> list[str]:
    path = OUT / "manifest.json"
    if not path.exists():
        raise SystemExit(f"缺少 {path}；先运行 extract.py")
    manifest = json.loads(path.read_text(encoding="utf-8"))
    return [item["id"] for item in manifest["display"] + manifest["inline"]]


def is_cached(paths: tuple[Path, ...], dependencies: tuple[Path, ...]) -> bool:
    return all(path.exists() for path in paths) and all(
        path.stat().st_mtime >= dependency.stat().st_mtime
        for path in paths for dependency in dependencies)


def compile_baseline(identifier: str, force: bool = False) -> tuple[Path, Path]:
    tex = TEX / f"{identifier}.tex"
    if not tex.exists():
        raise RuntimeError(f"没有 fixture: {tex}")
    pdf = TEX / f"{identifier}.pdf"
    png = BASELINE / f"{identifier}.png"
    dependencies = (tex, PREAMBLE)
    if force or not is_cached((pdf, png), dependencies):
        run(["pdflatex", "-interaction=nonstopmode", "-halt-on-error", tex.name],
            cwd=TEX)
        run(["pdftoppm", "-png", "-r", str(DPI), "-singlefile", str(pdf),
             str(png.with_suffix(""))])
    return pdf, png


def read_eikonal_metrics() -> dict[str, tuple[float, float, float]]:
    if not EIKONAL_METRICS.exists():
        raise SystemExit(
            f"缺少 {EIKONAL_METRICS}；先运行 measure-formulas.lisp")
    metrics = {}
    for line in EIKONAL_METRICS.read_text(encoding="utf-8").splitlines():
        if not line.strip():
            continue
        identifier, width, ascent, descent = line.split()
        metrics[identifier] = (float(width), float(ascent), float(descent))
    return metrics


def baseline_box_metrics(identifier: str) -> tuple[float, float, float]:
    log = TEX / f"{identifier}.log"
    if not log.exists():
        raise RuntimeError(f"没有基准日志: {log}")
    text = log.read_text(encoding="utf-8", errors="ignore")

    def value(name: str) -> float:
        match = re.search(rf"^{name}=([0-9.]+)pt$", text, re.MULTILINE)
        if not match:
            raise RuntimeError(f"{log} 没有 {name}（fixture 是否重新编译过？）")
        return float(match.group(1))

    return value("MF2-WIDTH"), value("MF2-HEIGHT"), value("MF2-DEPTH")


def rasterize_eikonal(identifier: str, force: bool = False) -> tuple[Path, Path]:
    svg = EIKONAL / f"{identifier}.svg"
    if not svg.exists():
        raise RuntimeError(f"没有 eikonal SVG: {svg}")
    pdf = WORK / f"{identifier}-eikonal.pdf"
    png = WORK / f"{identifier}-eikonal.png"
    if force or not is_cached((pdf, png), (svg,)):
        run(["rsvg-convert", "-f", "pdf", "-o", str(pdf), str(svg)])
        run(["pdftoppm", "-png", "-r", str(DPI), "-singlefile", str(pdf),
             str(png.with_suffix(""))])
    return pdf, png


def ink_bbox(path: Path) -> tuple[int, int, int, int]:
    image = np.asarray(Image.open(path).convert("L")) < 170
    rows = np.where(image.any(axis=1))[0]
    cols = np.where(image.any(axis=0))[0]
    if not len(cols) or not len(rows):
        raise RuntimeError(f"{path} 没有墨迹")
    return int(cols[0]), int(rows[0]), int(cols[-1]) + 1, int(rows[-1]) + 1


def crop(path: Path, box: tuple[int, int, int, int]) -> Image.Image:
    return Image.open(path).convert("L").crop(box)


def best_iou(a: np.ndarray, b: np.ndarray, max_shift: int = 24) -> tuple[float, tuple[int, int]]:
    total = int(a.sum() + b.sum())
    if fftconvolve is not None:
        # 2-D cross-correlation evaluates all shifts at once.  The direct
        # nested loop below was minutes per full corpus because the masks are
        # several thousand pixels wide.
        correlation = fftconvolve(a.astype(np.float32),
                                  b[::-1, ::-1].astype(np.float32),
                                  mode="full")
        center_y = a.shape[0] - 1
        center_x = a.shape[1] - 1
        y0 = max(0, center_y - max_shift)
        y1 = min(correlation.shape[0], center_y + max_shift + 1)
        x0 = max(0, center_x - max_shift)
        x1 = min(correlation.shape[1], center_x + max_shift + 1)
        window = correlation[y0:y1, x0:x1]
        row, column = np.unravel_index(int(np.argmax(window)), window.shape)
        intersection = int(round(float(window[row, column])))
        union = total - intersection
        dy = y0 + int(row) - center_y
        dx = x0 + int(column) - center_x
        return (intersection / union if union else 0.0), (dx, dy)
    # Fallback when scipy is unavailable.
    best = 0.0
    best_shift = (0, 0)
    for dy in range(-max_shift, max_shift + 1):
        for dx in range(-max_shift, max_shift + 1):
            ay, by = max(0, dy), max(0, -dy)
            ax, bx = max(0, dx), max(0, -dx)
            h = min(a.shape[0] - ay, b.shape[0] - by)
            w = min(a.shape[1] - ax, b.shape[1] - bx)
            if h <= 0 or w <= 0:
                continue
            sa, sb = a[ay:ay + h, ax:ax + w], b[by:by + h, bx:bx + w]
            inter = int(np.logical_and(sa, sb).sum())
            union = total - inter
            if union and inter / union > best:
                best, best_shift = inter / union, (dx, dy)
    return best, best_shift


def dump_sheet(identifier: str, base: Image.Image, eikon: Image.Image,
               scale: float) -> Path:
    width = max(base.width, eikon.width)
    margin = 24
    label_h = 26
    sheet = Image.new("RGB", (width + 2 * margin,
                              base.height + eikon.height + 3 * margin + 2 * label_h),
                      "white")
    draw = ImageDraw.Draw(sheet)
    draw.text((margin, margin), "baseline (pdflatex default CM)", fill="black")
    sheet.paste(base.convert("RGB"), (margin, margin + label_h))
    y = margin + label_h + base.height + margin
    draw.text((margin, y), f"eikonal (box-scaled x{scale:.4f})", fill="black")
    sheet.paste(eikon.convert("RGB"), (margin, y + label_h))
    path = COMPARE / f"{identifier}.png"
    sheet.save(path)
    return path


def touches_page_edge(path: Path, box: tuple[int, int, int, int]) -> bool:
    width, height = Image.open(path).size
    return box[0] <= 0 or box[1] <= 0 or box[2] >= width or box[3] >= height


def compare_one(identifier: str, scale: float,
                eikonal_metrics: dict[str, tuple[float, float, float]],
                force: bool = False) -> dict:
    base_pdf, base_png = compile_baseline(identifier, force=force)
    eikon_pdf, eikon_png = rasterize_eikonal(identifier, force=force)
    tb = ink_bbox(base_png)
    eb = ink_bbox(eikon_png)
    base_clipped = touches_page_edge(base_png, tb)
    eikon_clipped = touches_page_edge(eikon_png, eb)
    base_box = baseline_box_metrics(identifier)
    if identifier not in eikonal_metrics:
        raise RuntimeError(f"缺少 eikonal metrics: {identifier}")
    eikon_box = eikonal_metrics[identifier]
    base = crop(base_png, tb)
    eikon = crop(eikon_png, eb)
    eikon_scaled = eikon.resize(
        (max(1, round(eikon.width * scale)), max(1, round(eikon.height * scale))),
        Image.LANCZOS,
    )
    a = np.asarray(eikon_scaled) < 170
    b = np.asarray(base) < 170
    ha = max(a.shape[0], b.shape[0])
    wa = max(a.shape[1], b.shape[1])
    aa = np.zeros((ha, wa), dtype=bool)
    bb = np.zeros((ha, wa), dtype=bool)
    aa[:a.shape[0], :a.shape[1]] = a
    bb[:b.shape[0], :b.shape[1]] = b
    iou, shift = best_iou(aa, bb)
    sheet = dump_sheet(identifier, base, eikon_scaled, scale)
    box_width_ratio = eikon_box[0] * scale / base_box[0]
    box_height_ratio = eikon_box[1] * scale / base_box[1]
    box_depth_ratio = (eikon_box[2] * scale / base_box[2]
                       if base_box[2] else None)
    box_total_ratio = ((eikon_box[1] + eikon_box[2]) * scale /
                       (base_box[1] + base_box[2]))
    return {
        "id": identifier,
        "baseline_bbox_px": list(tb),
        "eikonal_bbox_px": list(eb),
        "baseline_width_pt": (tb[2] - tb[0]) * PT,
        "baseline_height_pt": (tb[3] - tb[1]) * PT,
        "eikonal_width_pt": (eb[2] - eb[0]) * PT,
        "eikonal_height_pt": (eb[3] - eb[1]) * PT,
        "width_ratio": (eb[2] - eb[0]) * scale / (tb[2] - tb[0]),
        "height_ratio": (eb[3] - eb[1]) * scale / (tb[3] - tb[1]),
        "baseline_box_width_pt": base_box[0],
        "baseline_box_height_pt": base_box[1],
        "baseline_box_depth_pt": base_box[2],
        "eikonal_box_width": eikon_box[0],
        "eikonal_box_ascent": eikon_box[1],
        "eikonal_box_descent": eikon_box[2],
        "box_width_ratio": box_width_ratio,
        "box_height_ratio": box_height_ratio,
        "box_depth_ratio": box_depth_ratio,
        "box_total_height_ratio": box_total_ratio,
        "iou": iou,
        "shift_px": list(shift),
        "baseline_clipped": base_clipped,
        "eikonal_clipped": eikon_clipped,
        "sheet": str(sheet.relative_to(OUT)),
        "baseline_pdf": str(base_pdf.relative_to(OUT)),
        "eikonal_pdf": str(eikon_pdf.relative_to(OUT)),
    }


def compare_task(identifier, scale, eikonal_metrics, force):
    """Process-pool wrapper; keep one bad formula from cancelling the batch."""
    try:
        return identifier, compare_one(identifier, scale, eikonal_metrics, force), None
    except Exception as error:  # noqa: BLE001 - report and continue
        return identifier, None, str(error)


def main() -> int:
    for tool in ("pdflatex", "pdftoppm", "rsvg-convert", "pdffonts"):
        if not shutil.which(tool):
            raise SystemExit(f"缺少 {tool}")
    for path in (BASELINE, WORK, COMPARE):
        path.mkdir(parents=True, exist_ok=True)
    eikonal_metrics = read_eikonal_metrics()

    arguments = sys.argv[1:]
    force = "--rebuild" in arguments
    jobs = 1
    if "--jobs" in arguments:
        index = arguments.index("--jobs")
        if index + 1 >= len(arguments):
            raise SystemExit("--jobs 需要一个正整数")
        try:
            jobs = int(arguments[index + 1])
        except ValueError:
            raise SystemExit("--jobs 需要一个正整数")
        if jobs < 1:
            raise SystemExit("--jobs 需要一个正整数")
        del arguments[index:index + 2]
    report_path = OUT / "report.json"
    if "--report" in arguments:
        index = arguments.index("--report")
        if index + 1 >= len(arguments):
            raise SystemExit("--report 需要一个输出路径")
        report_path = Path(arguments[index + 1]).expanduser().resolve()
        del arguments[index:index + 2]
    ids = [argument for argument in arguments if not argument.startswith("--")]
    if not ids:
        ids = [identifier for identifier in manifest_ids()
               if (EIKONAL / f"{identifier}.svg").exists()]
    if not ids:
        raise SystemExit("没有可对比的公式；先运行 export-formulas.lisp")

    # Always compile the reference: it anchors both the scale and the
    # "no MnSymbol in the baseline" assertion.
    ref_pdf, ref_png = compile_baseline(REF_ID, force=force)
    _, ref_eikon_png = rasterize_eikonal(REF_ID, force=force)
    fonts = run(["pdffonts", str(ref_pdf)]).stdout
    if "MnSymbol" in fonts:
        raise SystemExit("基准 ref-x 仍嵌入了 MnSymbol；检查 extract.py 的前导剔除")
    ref_base = ink_bbox(ref_png)
    ref_eikon = ink_bbox(ref_eikon_png)
    ink_scale = ((ref_base[2] - ref_base[0]) /
                 (ref_eikon[2] - ref_eikon[0]))
    ref_base_box = baseline_box_metrics(REF_ID)
    ref_eikon_box = eikonal_metrics[REF_ID]
    scale = ref_base_box[0] / ref_eikon_box[0]
    print(f"ref-x box scale eikonal->baseline (width): {scale:.6f}")
    print(f"ref-x ink scale: {ink_scale:.6f}")
    print(fonts.strip())
    print(f"{'formula':10s} {'boxW':>7s} {'boxH':>7s} {'boxD':>7s} "
          f"{'IoU':>6s} {'shift':>8s} {'inkW':>7s} {'inkH':>7s}")
    if force:
        print("（--rebuild：重新编译/光栅化所有基准和 eikonal 输出）")

    report = []
    failures = []

    def record(identifier, row, error):
        if error is not None:
            failures.append({"id": identifier, "error": error})
            print(f"{identifier:10s} FAILED {error}")
            return
        report.append(row)
        if row["baseline_clipped"] or row["eikonal_clipped"]:
            failures.append({
                "id": identifier,
                "error": "ink touches page edge",
                "baseline_clipped": row["baseline_clipped"],
                "eikonal_clipped": row["eikonal_clipped"],
            })
        depth = row["box_depth_ratio"]
        depth_text = f"{depth:7.3f}" if depth is not None else "      -"
        print(f"{identifier:10s} {row['box_width_ratio']:7.3f} "
              f"{row['box_height_ratio']:7.3f} {depth_text} "
              f"{row['iou']:6.3f} "
              f"{row['shift_px'][0]:3d},{row['shift_px'][1]:<3d}"
              f" {row['width_ratio']:7.3f} {row['height_ratio']:7.3f}"
              + (" CLIPPED" if row["baseline_clipped"] or row["eikonal_clipped"]
                 else ""))

    if jobs > 1:
        with concurrent.futures.ProcessPoolExecutor(max_workers=jobs) as executor:
            results = executor.map(
                compare_task,
                ids,
                [scale] * len(ids),
                [eikonal_metrics] * len(ids),
                [force] * len(ids))
            for identifier, row, error in results:
                record(identifier, row, error)
    else:
        for identifier in ids:
            try:
                row = compare_one(identifier, scale, eikonal_metrics, force=force)
            except Exception as error:  # noqa: BLE001 - report and continue
                failures.append({"id": identifier, "error": str(error)})
                print(f"{identifier:10s} FAILED {error}")
                continue
            record(identifier, row, None)

    manifest = json.loads((OUT / "manifest.json").read_text(encoding="utf-8"))
    result = {
        "source": manifest["source"],
        "reference": manifest["reference"],
        "ref_x_scale": scale,
        "ref_x_scale_kind": "box width",
        "ref_x_ink_scale": ink_scale,
        "reference_fonts": fonts.strip().splitlines(),
        "formulas": report,
        "failures": failures,
    }
    report_path.parent.mkdir(parents=True, exist_ok=True)
    report_path.write_text(
        json.dumps(result, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"@@@ MATH-BASELINE-COMPARE compared={len(report)} "
          f"failed={len(failures)} report={report_path}")
    return 0 if not failures else 1


if __name__ == "__main__":
    raise SystemExit(main())
