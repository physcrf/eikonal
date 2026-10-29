;;;; 盒模型。盒子带节点区间和几何，绘制/命中不再回头问 document。
(cl:in-package #:eikonal.typesetting)

(defstruct box
  (x 0 :type real)
  (width 0 :type real)
  (height 0 :type real)
  (depth 0 :type real))

(defstruct (text-box (:include box))
  "一段文字：STRING 是绘制文本，OFFSETS[i] 是第 i 个 item 的 x。

CONTEXT 是样式 plist（:text-style/:ink/:background-ink/:strikethrough/:presentation），
由调用方给的 style-context 解析；STYLE 是其中的 :text-style，供度量与绘制。"
  (string "" :type string)
  (style nil)
  (context nil :read-only t)
  (ink nil)
  (offsets #() :type vector)
  (node-index 0 :type integer)
  (start 0 :type integer)
  (end 0 :type integer))

(defstruct (hbox (:include box))
  (children '() :type list))

(defstruct (vbox (:include box))
  (children '() :type list))

(defstruct (block-box (:include vbox))
  "块盒：子行 + block-kind；padding 先留 0，表格/引用/代码由调用方特化。"
  (block-kind nil)
  (padding 0 :type real)
  (indent 0 :type real)
  (spacing-before 0 :type real)
  (spacing-after 0 :type real)
  (background nil)
  (columns #() :type vector))

(defun block-box-kind (box) (block-box-block-kind box))

(defstruct (glue (:include box))
  (stretch 0 :type real)
  (shrink 0 :type real)
  (stretch-order 0 :type integer)
  (shrink-order 0 :type integer))

(defstruct (kern (:include box)))
(defstruct (rule (:include box)))

(defstruct (line-box (:include box))
  (boxes '() :type list)
  (ascent 0 :type real)
  (descent 0 :type real)
  (y 0 :type real)
  (node-first 0 :type integer)
  (node-last 0 :type integer))

(defstruct (layout (:conc-name layout-))
  (cache-key nil)
  (lines #() :type vector)
  (flows #() :type vector)
  (index #() :type vector)
  (width 0 :type real)
  (height 0 :type real)
  (version 0 :type integer)
  (paragraph-cache (make-hash-table :test #'equal)
                   :type hash-table))
