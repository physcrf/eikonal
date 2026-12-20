;;; hyperlink 的 CLIM 一面：度量、绘制、presentation、插进缓冲区（HX1）。
;;;
;;; 数据在 HYPERLINK-OBJECTS.LISP；这里只回答「一行里占多大、怎么画、怎么落地」。
;;; 颜色走主题的 :LINK face；缺 face 时退回蓝色。
(cl:in-package #:eikonal.hyperlink)

(defmethod eb:inline-object-p ((object hyperlink-object))
  t)

(defmethod eb:inline-object-metrics ((object hyperlink-object) stream)
  (eb:text-render-metrics (hyperlink-label object)
                          stream
                          (clim:medium-text-style stream)))

(defmethod eb:draw-inline-object ((object hyperlink-object) stream x y ascent)
  (declare (ignore ascent))
  (let* ((label (hyperlink-label object))
         (style (clim:medium-text-style stream))
         ; swallow-ok: 超链接渲染的 theme ink 回落；链接文本/命中仍可用
         (ink (or (ignore-errors (eikonal.theme:theme-face-ink :link :foreground nil))
                  clim:+blue+)))
    (clim:draw-text* stream label x y :ink ink :text-style style)
    (clim:draw-line* stream x (+ y 3)
                     (+ x (clim:stream-string-width stream label
                                                    :text-style style))
                     (+ y 3)
                     :ink ink))
  object)

(defmethod eb:inline-object-click ((object hyperlink-object) pane line column x y)
  "只读视图点链接打开；可编辑视图只提示用 C-c C-o（保留放光标语义）。"
  (declare (ignore pane line column x y))
  (let ((session (eb:current-document-session)))
    (if (and session (base:session-read-only-p session))
        (progn (eb:open-link object) t)
        (progn
          (display-message
           "链接：~a（C-c C-o 打开）" (hyperlink-url object))
          nil))))

(defmethod eb:inline-object-presentation-type ((object hyperlink-object))
  (clim:presentation-type-of object))

(defmethod eb:insert-document-object (buffer cursor (object hyperlink-object))
  "Put a HYPERLINK-OBJECT into BUFFER as one inline-object node."
  (base:insert-nodes-at-cursor
   buffer cursor
   (list (make-hyperlink-node (hyperlink-label object)
                              (hyperlink-url object)
                              :title (hyperlink-title object))))
  :object)

;;; ---------------------------------------------------------------------------
;;; HX1.4 follow：可打开目标的统一判定
;;; ---------------------------------------------------------------------------
;;;
;;; hyperlink 与 cross-reference 共用同一套「可打开目标」：hyperlink 的目标是
;;; URL，cross-reference 的目标是文档对象；两者都进同一个历史与 M-n/M-p。
;;; cross-reference 在 eikonal.eikon 里给 FOLLOWABLE-P 加方法。

(defgeneric followable-p (object)
  (:documentation
   "OBJECT 能否作为 follow 目标打开（hyperlink / cross-reference / 包扩展）。")
  (:method ((object t)) nil))

(defmethod followable-p ((object hyperlink-object)) t)

(defun follow-target-of (object)
  "OBJECT 的 follow 值：hyperlink 取 URL，其它 follow 目标取对象本身。"
  (or (hyperlink-target object) object))
