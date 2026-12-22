;;;; ui-icons.lisp --- 界面里共用的一套 16×16 线稿图标
;;;;
;;;; 面板里原本每个地方各画各的：底部状态栏的文档图标、聊天输入框上的 ↑/↓ 字符、
;;;; 权限盾牌、聊天过程行的一整族 SVG 线稿。字符做出来的箭头大小、粗细跟着字体走，
;;;; 和线稿图标对不上；新加图标又得再抄一遍坐标。
;;;;
;;;; 这里给「界面 chrome 用的小图标」一个统一入口：都在 **16×16 网格**上画（和
;;;; CHAT-ICONS.LISP、AI-STATUS-DRAW-SHIELD 同一套坐标），按 SIZE 等比缩放，线宽
;;;; 跟着缩放走。聊天过程行那一族有填充/挖空的复杂路径，仍留在 CHAT-ICONS.LISP；
;;;; 这里只收线条简单、会被状态栏/输入框反复用到的那几个。

(cl:in-package #:eikonal.editor.base)

(defparameter +ui-icon-grid+ 16.0
  "图标坐标系的边长；所有形状都按这个网格写，再由 SIZE 缩放。")

(defparameter +ui-icon-stroke+ 1.15
  "线宽（16 网格单位），和 dsh web 那套 1.19–1.5 的描边取中。")

(defvar *ui-icon-pixmap-cache* (make-hash-table :test #'equal)
  "已光栅化的不透明 UI 图标（键含图标、尺寸、线宽、墨色、背景与 port）。

状态栏每次光标移动都会重画；线稿图标里的圆角矩形会反复走抗锯齿 stroke 路径，
实测每步约 1 MiB 分配，GC 成为滚动 p95 的尖峰来源（RD5.1）。背景已知且不透明时
把图标连背景画进位图一次，之后整块拷贝：与直接画在相同背景上的像素一致。")

(defvar *ui-icon-pixmap-cache-building-p* nil
  "正在把图标画进 pixmap；防止缓存构建递归进缓存。")

(defun %ui-icon-image-scale (pane)
  "PANE 所在镜像的图像像素比例（物理像素 / 逻辑坐标）。"
  (let ((mirror (eikonal.clim:sheet-mirror pane)))
    (or (and mirror
             (eikonal.clim.render:mirror-image-scale mirror))
        1.0)))

(defun %ui-icon-pixmap (pane kind size thickness ink background scale)
  "取/建 (KIND SIZE THICKNESS INK BACKGROUND SCALE PORT) 的图标位图；失败给 NIL。

背景必须先填成调用处真正的底色；这样位图不透明，整块拷贝与逐笔画的
alpha 合成结果一致。按镜像的物理像素比例绘制，HiDPI 下位图是 2× 尺寸，
拷贝方法也按同一比例放到目标；缓存键里的 PORT 保证跨端口不复用错误的 drawable。"
  (let* ((device-size (ceiling (* size scale)))
         (key (list kind size thickness ink background
                    (round (* scale 1000)) (eikonal.clim:port pane))))
    (or (gethash key *ui-icon-pixmap-cache*)
        (handler-case
            (let ((pixmap
                    (eikonal.clim:with-output-to-pixmap
                        (medium pane :width device-size :height device-size)
                      (setf (eikonal.clim:medium-background medium) background)
                      (eikonal.clim:medium-clear-area medium 0 0 device-size device-size)
                      (let ((*ui-icon-pixmap-cache-building-p* t))
                        (%draw-ui-icon-vector medium kind 0 0
                                              (* size scale) (* thickness scale)
                                              ink)))))
              (setf (gethash key *ui-icon-pixmap-cache*) pixmap))
          ;; swallow-ok: 图标缓存失败退回矢量绘制；状态栏不因此报错。
          (error () nil)))))

(defun draw-ui-icon (pane kind x y size &key ink (line-thickness nil) background)
  "在 (X, Y) 左上、边长 SIZE 的方框里画一个线稿图标 KIND。

KIND 取 `:document :folder :code :terminal :chat :send :arrow-down
:chevron-right :chevron-down :close :check :warning :search :dot`。
墨色由 INK 给（NIL 就用当前画笔）；线宽默认按 SIZE 缩放。

圆角矩形走 `DRAW-ROUNDED-RECTANGLE*`：它由 eikonal.clim 核心加载（包名
EIKONAL.CLIM.EXTENSIONS），不要为它依赖已删掉的 layouts 子系统。

**热点缓存**：BACKGROUND 给出、且墨色/背景都是不透明颜色、坐标与尺寸为整数时，
先把图标连背景光栅化成 pixmap 再整块拷贝，避免每次按键重组抗锯齿 stroke 路径
造成 GC 尖峰。没有可靠背景时仍走矢量路径，像素不变。"
  (let* ((scale (/ size +ui-icon-grid+))
         (thickness (or line-thickness
                        (max 1 (round (* +ui-icon-stroke+ scale)))))
         (image-scale (%ui-icon-image-scale pane))
         (cacheable (and ink background
                         (integerp x) (integerp y)
                         (integerp size) (plusp size)
                         (realp image-scale) (plusp image-scale)
                         (<= (abs (- image-scale (round image-scale))) 1.0e-6)
                         (typep ink 'eikonal.clim:color)
                         (typep background 'eikonal.clim:color)
                         (= 1.0 (eikonal.clim:opacity-value ink))
                         (= 1.0 (eikonal.clim:opacity-value background))
                         (not *ui-icon-pixmap-cache-building-p*))))
    (if cacheable
        (let ((pixmap (%ui-icon-pixmap pane kind size thickness ink background
                                       image-scale)))
          (if pixmap
              (eikonal.clim:medium-copy-area pixmap 0 0 size size pane x y)
              (%draw-ui-icon-vector pane kind x y size thickness ink)))
        (%draw-ui-icon-vector pane kind x y size thickness ink)))
  (values))

(defun %draw-ui-icon-vector (pane kind x y size thickness ink)
  "把 KIND 画成矢量线稿；THICKNESS 已按 SIZE 换算好。"
  (let* ((scale (/ size +ui-icon-grid+))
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
