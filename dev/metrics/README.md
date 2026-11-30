# dev/metrics — LD1 的打磨指标

按需工具，不是门禁；数字机器相关。协议见
[`documentation/debugging.md`](../../documentation/debugging.md) §7。

```
baseline.sexp    某台机器/某个 commit 的基准（入库）
polish.sexp      三个 before/after 抛光项的数字（入库）
latest.sexp      `make metrics` 的最新结果（gitignore）
cover/           `make cover` 的 HTML（gitignore）
measure.lisp     warm startup / key p95 / layout p95 / alloc/key / GC
compare.lisp     baseline vs latest，>10% 回归非零退出
polish.lisp      lisp-methods / debug-report 的有界 payload before/after
profile.lisp     sb-sprof（FORM=... MODE=cpu|alloc）
cover.lisp       sb-cover：重编译 document/typesetting 跑纯层套件
snap-diff.py     PNG/PPM 像素 diff（Pillow；容差/区域/最大比例）
```

```sh
make metrics
make metrics-compare
make polish
make profile FORM='(…)' MODE=cpu
make cover
make snap-diff BEFORE=/tmp/a.png AFTER=/tmp/b.png SNAP_ARGS='--max-ratio 0.02'
```

`baseline.sexp` 记录日期、commit、机器、SBCL 版本。换机器或大改后重新生成：

```sh
EIKONAL_METRICS_COMMIT=$(git rev-parse --short HEAD) \
EIKONAL_METRICS_HOST=$(hostname) \
EIKONAL_METRICS_OUT=dev/metrics/baseline.sexp \
  sbcl --non-interactive --disable-debugger --load dev/metrics/measure.lisp
```

判据：至少一项改善，且没有 >10% 回归；没有数字的「感觉快了」不算。
