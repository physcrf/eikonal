;;; 坐标转换的唯一入口（GB1）。
;;;
;;; 目前统一的是 document surface 的两套坐标：
;;;   * pane 坐标：鼠标/CLIM 给的 x,y，含左/上 12px 留白；
;;;   * layout 坐标：typesetting 的 box/layout 坐标，不含留白，y 已扣滚动。
;;;
;;; 绘制、命中、光标、滚动都只调这里；不再各自写 `(+/- +DOCUMENT-SURFACE-INSET+)`。
;;; 四套坐标的完整 location 协议（line+column / path / internal）后续继续收进来。
(cl:in-package #:eikonal.editor.base)

(defstruct (surface-location (:constructor %make-surface-location))
  "一个已标明坐标系的点。

KIND 是 :PANE 或 :LAYOUT；X/Y 是该坐标系下的值。构造用 PANE-LOCATION /
LAYOUT-LOCATION，转换用 SURFACE-LOCATION-TO-PANE / -TO-LAYOUT。"
  (kind :pane :read-only t)
  (x 0 :read-only t)
  (y 0 :read-only t))

(defun pane-location (x y)
  "pane 坐标（鼠标/CLIM x,y）。"
  (%make-surface-location :kind :pane :x x :y y))

(defun layout-location (x y)
  "layout 坐标（typesetting box/layout x,y）。"
  (%make-surface-location :kind :layout :x x :y y))

(defun surface-location-p (value)
  (typep value 'surface-location))

(defun surface-location= (left right)
  "同坐标系、同 x/y 才算相等；跨坐标系先转，不隐式比较。"
  (and (surface-location-p left)
       (surface-location-p right)
       (eq (surface-location-kind left) (surface-location-kind right))
       (= (surface-location-x left) (surface-location-x right))
       (= (surface-location-y left) (surface-location-y right))))

(defun document-surface-content-origin-x ()
  "layout x=0 在 pane 里的 x（左留白）。"
  +document-surface-inset+)

(defun document-surface-content-origin-y (scroll)
  "layout y=0 在 pane 里的 y（上留白减滚动）。"
  (- +document-surface-inset+ scroll))

(defun document-surface-pane-x->layout-x (x)
  (- x +document-surface-inset+))

(defun document-surface-layout-x->pane-x (x)
  (+ x +document-surface-inset+))

(defun document-surface-pane-y->content-y (y scroll)
  "pane y → 扣掉上留白、加上滚动的内容 y。"
  (- y (- +document-surface-inset+ scroll)))

(defun document-surface-content-y->pane-y (y scroll)
  (+ y (- +document-surface-inset+ scroll)))

(defun document-surface-pane->layout-point (x y scroll)
  "pane (X,Y) → (values layout-x content-y)。"
  (values (document-surface-pane-x->layout-x x)
          (document-surface-pane-y->content-y y scroll)))

(defun surface-location-to-layout (location scroll)
  "把 LOCATION 转成 layout 坐标；SCROLL 只对 pane 坐标有意义。"
  (ecase (surface-location-kind location)
    (:layout (layout-location (surface-location-x location)
                              (surface-location-y location)))
    (:pane (multiple-value-bind (x y)
               (document-surface-pane->layout-point
                (surface-location-x location)
                (surface-location-y location)
                scroll)
             (layout-location x y)))))

(defun surface-location-to-pane (location scroll)
  "把 LOCATION 转成 pane 坐标。"
  (ecase (surface-location-kind location)
    (:pane (pane-location (surface-location-x location)
                          (surface-location-y location)))
    (:layout (pane-location
              (document-surface-layout-x->pane-x
               (surface-location-x location))
              (document-surface-content-y->pane-y
               (surface-location-y location) scroll)))))
