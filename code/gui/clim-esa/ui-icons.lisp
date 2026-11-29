;;;; ui-icons.lisp --- 界面里共用的一套 16×16 线稿图标
;;;;
;;;; 面板里原本每个地方各画各的：底部状态栏的文档图标、聊天输入框上的 ↑/↓ 字符、
;;;; 权限盾牌、聊天过程行的一整族 SVG 线稿。字符做出来的箭头大小、粗细跟着字体走，
;;;; 和线稿图标对不上；新加图标又得再抄一遍坐标。
;;;;
;;;; 这里给「界面 chrome 用的小图标」一个统一入口：都在 **16×16 网格**上画（和
;;;; CHAT-ICONS.LISP、AI-STATUS-DRAW-SHIELD 同一套坐标），按 SIZE 等比缩放，线宽
;;;; 跟着缩放走。聊天过程行那一族有填充/挖空的复杂路径，仍留在 CHAT-ICONS.LISP；
;;;; 这里只收线条简单、会被状态栏/输入框/面包屑反复用到的那几个。

(cl:in-package #:eikonal.editor.base)

(defparameter +ui-icon-grid+ 16.0
  "图标坐标系的边长；所有形状都按这个网格写，再由 SIZE 缩放。")

(defparameter +ui-icon-stroke+ 1.15
  "线宽（16 网格单位），和 dsh web 那套 1.19–1.5 的描边取中。")

(defun draw-ui-icon (pane kind x y size &key ink (line-thickness nil))
  "在 (X, Y) 左上、边长 SIZE 的方框里画一个线稿图标 KIND。

KIND 取 `:document :folder :code :terminal :chat :send :arrow-down
:chevron-right :chevron-down :close :check :warning :search :dot`。
墨色由 INK 给（NIL 就用当前画笔）；线宽默认按 SIZE 缩放。

圆角矩形走 `DRAW-ROUNDED-RECTANGLE*`：它由 eikonal.clim 核心加载（包名
EIKONAL.CLIM.EXTENSIONS），不要为它依赖已删掉的 layouts 子系统。"
  (let* ((scale (/ size +ui-icon-grid+))
         (thickness (or line-thickness
                        (max 1 (round (* +ui-icon-stroke+ scale)))))
         (radius (max 1 (min 3 (round (* 2.2 scale))))))
    ;; **LABELS 不是 FLET**：SEG/POLY 要调同一组里的 GX/GY，FLET 的定义体里看不到
    ;; 兄弟函数（运行时报 GX undefined）。
    (labels ((gx (u) (+ x (* u scale)))
             (gy (v) (+ y (* v scale)))
             (seg (u1 v1 u2 v2)
               (eikonal.clim:draw-line* pane (gx u1) (gy v1) (gx u2) (gy v2)))
             (poly (points &key (closed nil))
               (eikonal.clim:draw-polygon*
                pane (loop for (u v) in points append (list (gx u) (gy v)))
                :filled nil :closed closed)))
      (eikonal.clim:with-drawing-options
          (pane :ink ink :line-thickness thickness)
        (ecase kind
          (:document
           (eikonal.clim.extensions:draw-rounded-rectangle*
            pane (gx 2.5) (gy 1) (gx 13.5) (gy 15)
            :radius radius :filled nil)
           (seg 5.5 6 10.5 6)
           (seg 5.5 9 12 9)
           (seg 5.5 12 9 12))
          (:folder
           (poly '((2 13.5) (2 4) (6.5 4) (8 6.5) (14 6.5) (14 13.5))
                 :closed t)
           (seg 2 6.5 14 6.5))
          (:code
           (poly '((6.5 4.5) (3 8) (6.5 11.5)))
           (poly '((9.5 4.5) (13 8) (9.5 11.5)))
           (seg 9.2 3.5 6.8 12.5))
          (:terminal
           (eikonal.clim.extensions:draw-rounded-rectangle*
            pane (gx 1.5) (gy 2.5) (gx 14.5) (gy 13.5)
            :radius radius :filled nil)
           (poly '((5 6) (7.5 8) (5 10)))
           (seg 9 10.5 12 10.5))
          (:chat
           (eikonal.clim.extensions:draw-rounded-rectangle*
            pane (gx 2) (gy 3.5) (gx 14) (gy 10.5)
            :radius (max 1 (min 3 (round (* 2.8 scale)))) :filled nil)
           (poly '((5.5 10.5) (5.5 13.5) (9 10.5))))
          (:send
           (seg 8 14 8 4)
           (poly '((4 8) (8 4) (12 8))))
          (:arrow-down
           (seg 8 2 8 12)
           (poly '((4 8.5) (8 12.5) (12 8.5))))
          (:chevron-right
           (poly '((6 4) (10 8) (6 12))))
          (:chevron-down
           (poly '((4 6) (8 10) (12 6))))
          (:close
           (seg 4 4 12 12)
           (seg 12 4 4 12))
          (:check
           (poly '((3.5 8.5) (6.5 11.5) (12.5 4.5))))
          (:warning
           (poly '((8 2.5) (14 13.5) (2 13.5)) :closed t)
           (seg 8 6 8 9.5)
           (eikonal.clim:draw-circle* pane (gx 8) (gy 11.5)
                                      (max 0.8 (* 0.9 scale))
                                      :filled t))
          (:search
           (eikonal.clim:draw-circle* pane (gx 7) (gy 7)
                                      (max 1 (* 4 scale)) :filled nil)
           (seg 10 10 13.5 13.5))
          (:dot
           (eikonal.clim:draw-circle* pane (gx 8) (gy 8)
                                      (max 1 (* 3 scale)) :filled t)))))
    (values)))
