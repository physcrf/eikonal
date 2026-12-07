;;; 2026-11-02 LF1：本文件保留文件头、基础窗口谓词与 REPLACE-CHILD；布局、
;;; 窗格树、分/关窗、命令与事件分别在 WINDOWS-LAYOUT / TREE / OPS / COMMANDS /
;;; EVENTS.LISP。
;;; 窗口分区：在 frame 的布局里手工摆放/重排各编辑窗格分组，并实现按行/列方向
;;; 分窗（split-window）、关窗、只留一个等命令。
(cl:in-package #:eikonal.editor.base)

;;; 窗口分区：一个 frame 里放多块编辑窗格。
;;;
;;; 布局里那层 rack（`FRAME-SPLIT-RACK`，装着各「分组」）是**可变**的：这个文件里的命令
;;; 往它里面加/减孩子。分区用的是「嵌套」——把当前窗格换成一个装着「它 + 新窗格」的
;;; rack，所以左右分和上下分可以任意组合（Emacs 的 C-x 2 / C-x 3 就是这样长出来的）。
;;;
;;; 每块窗格都是 document surface（T8d 起没有视图层）：同一块缓冲区可以开在多块窗格里，
;;; 各自的 session/view-state 记光标、选区和滚动。eikonal.esclados.frame:windows 按 frame 的窗格表回答。
;;;
;;; **一个不变量：换掉一个孩子时要保住它在父里的位置**（REPLACE-CHILD）。父是
;;; frame 的 `VERTICALLY` 时，孩子顺序就是各块的 y ✗ —— 顺序错了整块文本区会跑到
;;; info / minibuffer 下面去（实测 rel y=150 而不是 54）。

(defun window-buffer (window)
  "WINDOW（document surface）现在显示的缓冲区。

T8d-3：语法视图层已删，只剩 surface 这一条路。"
  (when (typep window 'eikonal.editor.surface:document-surface-pane)
    (buffer-of-pane window)))

;; T8d-3：MAKE-WINDOW（text-pane + gutter + 分隔 + scroller 的分组）已删除；分窗走
;; SPLIT-SURFACE-WINDOW。

(defun rack-direction (rack)
  "RACK 是横着排还是竖着排。"
  (if (typep rack 'eikonal.clim:vrack-pane) :vertical :horizontal))

(defun layout-frame-with-current-size (frame)
  "按 FRAME 当前尺寸重排一次，**不碰窗口大小**。

CLIM 的 LAYOUT-FRAME 是 (frame &optional width height)：要么都不给（按 frame 自己的
大小），要么两个都给。

**不要再用「先按 (1+ 宽) 排一次、再按原宽排一次」那一手**：CLIM 的 `%LAYOUT-SHEET`
在尺寸没变时走的是 `ALLOCATE-SPACE`，而这棵树里 box/rack 的 allocate-space 会
逐级 `LAYOUT-CHILD`（见 CLIM 的 PANES/COMPOSITION.LISP），同尺寸也会真重排。
旧注释说的「尺寸一样就直接返回、布局引擎不跑」在当前 fork 上不成立 —— 实测把
宽度 +1 再改回来，每次都真的触发两条 `SDL_SetWindowSize`（1600→1601→1600），
平铺窗口管理器还会跟着回弹。"
  (multiple-value-bind (width height) (frame-window-dimensions frame)
    (eikonal.clim:layout-frame frame width height)))


(defun replace-child (parent old new)
  "把 PARENT 里的 OLD 换成 NEW，**位置不变**。

**位置为什么要紧**：`SHEET-ADOPT-CHILD` 把新孩子放到孩子列表的一端，而 `VERTICALLY`
那类 box 布局是**按孩子顺序**摆的（frame 的 `:LAYOUTS` 就是 VRACK：顺序一变，每块的
y 跟着变）。原来这里是「摘掉 OLD、再 adopt NEW」✗ —— 换方向分区时新造的外层 rack 于是
排到了**最后** ✗，整块文本区被摆到 info / minibuffer **下面**（实测 rel y=150 而不是 54，
正好多出 96 像素 ✗，下面那块还盖住了 info ✗）。收成一块之后同样错 ✗（实测
`(0 183 1588 1159)`，本该 `(12 83 1576 1163)`）。所以换完要用 `REORDER-SHEETS` 把
顺序摆回去 ✓。

`SUBSTITUTE` 用的是 `EQL` 同一性，和 `SHEET-CHILDREN` 里的对象是同一批 ✓。"
  (let ((order (substitute new old (eikonal.clim:sheet-children parent))))
    (eikonal.clim:sheet-disown-child parent old)
    (eikonal.clim:sheet-adopt-child parent new)
    (eikonal.clim:reorder-sheets parent order)))
