# eikonal.buffer（PB1 Phase C）

缓冲区协议从 `eikonal.base` 拆出的第一个包：`buffer` 基类、槽访问器、只读/本地
值协议。具体存储（text-buffer/text-document）仍由 `eikonal.base` 提供，并在加载时
从这里导入符号。

见 `documentation/archive/2026-11-archive-batch3.tar.gz` 的 `2026-11-PB1-package-boundary.md` Phase C。
