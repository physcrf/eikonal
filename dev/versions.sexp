;;; 工具链版本快照（Q1-B4）。**记录值**，不是判据：`check-versions` 只把当前值
;;; 和这里比一比、报出差异，环境不对时能一眼定位，不因为升级了 SBCL 就红门禁。
;;;
;;; 什么时候更新：换机器、升级 SBCL/Quicklisp/SDL2/fcitx 之后，手动重跑一遍
;;; `dev/audits/check-versions.sh` 打印出来的实际值，把这里改成新值并改 :recorded。
;;;
;;; 字段：
;;;   :recorded      这份快照的采样日期（YYYY-MM-DD）
;;;   :os / :kernel  发行版与内核
;;;   :sbcl          `sbcl --version`
;;;   :quicklisp-dist distinfo.txt 的 version（升级 dist 才变）
;;;   :sdl2          `sdl2-config --version`（eikonal.clim 的 SDL2 绑定用系统库）
;;;   :fcitx         输入法框架版本（中文输入依赖它）
;;;   :fonts         正文/代码字体族的实际来源（字体不对时全是对齐与度量问题）

((:recorded "2026-11-04")
 (:os "Ubuntu 26.04.1 LTS")
 (:kernel "7.0.0-42-generic")
 (:sbcl "2.6.0.debian")
 (:quicklisp-dist "2026-01-01")
 (:sdl2 "2.32.10")
 (:fcitx "5.1.19")
 (:fonts "Lato（界面）+ Noto Sans CJK（中文回退）；fontconfig 见 fc-match"))
