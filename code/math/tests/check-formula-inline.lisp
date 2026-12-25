;;; 审计：行内公式在 typeset 版面里的集成（K1c-2b / T8d 之后）。
;;;
;;;   sbcl --non-interactive --load check-formula-inline.lisp
;;;
;;; T8d-2 删掉了 fundamental 渲染器，旧的「行缓存 layout/segment」检查不再适用；
;;; 这里改成验新链路：
;;;   * 公式作为行内对象进 document，typeset 出行、盒与子盒树；
;;;   * 子盒带 BOX-SOURCE 路径，`INLINE-OBJECT-SUB-BOX-SOURCE-AT` 能按局部像素
;;;     命中子式；
;;;   * 公式盒比正文行高、分式比普通公式更高（几何来自 TeX 盒）。
(cl:in-package #:cl-user)

(defparameter *tests-directory*
  (uiop:pathname-directory-pathname *load-truename*))
(defparameter *root*
  (uiop:pathname-parent-directory-pathname *tests-directory*))

(load (merge-pathnames "load-system.lisp" *tests-directory*))
(asdf:load-asd (merge-pathnames "eikonal.math.asd" *root*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.clim.raster-image" :silent t)
  (asdf:load-system "eikonal.math"))


(eikonal.editor.api:define-mode formula-inline-layout-mode
    (:description "Formula inline layout" :lighter "FIL")
  nil)

(defmethod eikonal.editor.api:mode-document-capabilities
    ((mode formula-inline-layout-mode))
  (declare (ignore mode))
  '(:text.edit :inline.object :object.edit :selection :copy))

;; TeX 盒的距离单位是 1/65536 pt；测试里用小缩放，避免像素太大。
(defparameter *scale* 2/65536)

(defparameter *plain* (eikonal.math:make-math-formula (eikonal.math:sup (eikonal.math:var "x") 2) :scale *scale*))
(defparameter *fraction* (eikonal.math:make-math-formula (eikonal.math:frac (eikonal.math:var "a") (eikonal.math:var "b")) :scale *scale*))

(defun formula-document (formula)
  "「正文 + 公式 + 正文」的 document，用来验行内对象进排版。"
  (eikonal.document:make-simple-document
   :nodes (list (eikonal.document:make-text-run "before ")
                (eikonal.document:make-inline-object formula)
                (eikonal.document:make-text-run " after"))))

(defun object-boxes (layout)
  "LAYOUT 里所有 typeset 对象盒。"
  (loop for line across (eikonal.typesetting:layout-lines layout)
        append (remove-if-not
                (lambda (box) (typep box 'eikonal.editor.api:typeset-object-box))
                (coerce (eikonal.typesetting:line-box-boxes line) 'list))))

(eikonal.clim.raster-image:with-output-to-rgba-pattern
    (stream :width 500 :height 200)
  (let* ((metrics (eikonal.editor.api:make-clim-metrics stream))
         (layout (eikonal.typesetting:typeset-document
                  (formula-document *plain*) metrics :width 500))
         (boxes (object-boxes layout)))
    (check "公式在版面里生成对象盒" (= 1 (length boxes))
           (format nil "~d" (length boxes)))
    (when boxes
      (let* ((box (first boxes))
             (children (eikonal.editor.api:typeset-object-box-children box)))
        (check "对象盒宽度为正"
               (plusp (eikonal.typesetting:box-width box)))
        (check "对象盒带子盒（x^2 的底/上标）"
               (plusp (length children))
               (format nil "~d 子盒" (length children)))
        (check "子盒带 BOX-SOURCE 路径"
               (every (lambda (child)
                        (not (null (eikonal.typesetting:box-source child))))
                      children))
        ;; 命中：按第一个子盒的几何取中心，再问对象要路径。
        (when children
          (let* ((child (first children))
                 ;; 子盒命中按**基线坐标**：y 向上为正（top=height, bottom=-depth）。
                 (local-x (+ (eikonal.typesetting:box-x child)
                             (/ (eikonal.typesetting:box-width child) 2)))
                 (local-y (+ (eikonal.typesetting:box-depth child)
                             (/ (eikonal.typesetting:box-height child) 2)))
                 (path (eikonal.editor.api:inline-object-sub-box-source-at
                        *plain* local-x local-y :stream stream :width 500)))
            (check "子盒命中给出路径" (not (null path))
                   (format nil "~s" path))))))))

;; 原地重排后段落缓存不能复用旧盒：object-edit epoch 必须进段落键，否则
;; 公式变宽/变窄但版面宽度还是旧的。
(eikonal.clim.raster-image:with-output-to-rgba-pattern
    (stream :width 800 :height 200)
  (let* ((metrics (eikonal.editor.api:make-clim-metrics stream))
         (formula (eikonal.math:make-math-formula (eikonal.math:sup (eikonal.math:var "x") 2) :scale *scale*))
         (document (formula-document formula))
         (first (eikonal.typesetting:typeset-document document metrics :width 500))
         (first-width (eikonal.typesetting:layout-width first)))
    (eikonal.math:retypeset-formula formula (apply #'eikonal.math:plus (loop repeat 12 collect (eikonal.math:var "x"))))
    (eikonal.document:with-document-transaction (document)
      (eikonal.document:note-document-object-edit
       document (lambda () nil) (lambda () nil) :key formula))
    (let* ((second (eikonal.typesetting:typeset-document document metrics :width 500))
           (second-width (eikonal.typesetting:layout-width second)))
      (check "公式原地重排后版面宽度跟着变（不复用旧段）"
             (> second-width first-width)
             (format nil "~a -> ~a" first-width second-width)))))

;; 两条公式各占一段：只改 A 时，B 的段盒必须复用。
(defun paragraph-cache-entry-for-node (layout node)
  "LAYOUT 的段落缓存里覆盖 NODE 的条目（key . value），没有给 NIL。

盒对象自身在克隆时会被复制（2026-12-11 起禁止共享几何），所以「段缓存复用」
用缓存值对象身份验证，而不是拿版面里克隆出来的盒比较。
%PARAGRAPH-KEY 现为 (width first-indent style-context nodes base ...)，节点表在
第四项（2026-12-25 ME1 修旧 helper）。"
  (loop for key being the hash-keys of
          (eikonal.typesetting:layout-paragraph-cache layout)
        using (hash-value value)
        when (and (consp key) (member node (fourth key)))
          return (cons key value)))

(eikonal.clim.raster-image:with-output-to-rgba-pattern
    (stream :width 800 :height 300)
  (let* ((a (eikonal.math:make-math-formula (eikonal.math:empty) :scale *scale*))
         (b (eikonal.math:make-math-formula (eikonal.math:sup (eikonal.math:var "x") 2) :scale *scale*))
         (document (eikonal.document:make-simple-document
                    :nodes (list (eikonal.editor.api:make-inline-object a)
                                 (eikonal.document:make-line-break)
                                 (eikonal.editor.api:make-inline-object b))))
         (session (eikonal.editor.api:make-document-session
                   document :mode (eikonal.editor.api:find-mode
                                   "formula-inline-layout-mode")
                   :backend :tree))
         (state (eikonal.math:ensure-formula-edit-state
                 (eikonal.editor.api:session-view-state session)))
         (metrics (eikonal.editor.api:make-clim-metrics stream))
         (layout1 (eikonal.typesetting:typeset-document
                   document metrics :width 800))
         (lines1 (eikonal.typesetting:layout-lines layout1))
         (a-box1 (first (eikonal.typesetting:line-box-boxes (aref lines1 0))))
         (b-node (eikonal.document:document-node-at document 2))
         (b-entry1 (paragraph-cache-entry-for-node layout1 b-node)))
    (setf (eikonal.math:formula-edit-state-formula state) a
          (eikonal.math:formula-edit-state-node-index state) 0
          (eikonal.math:formula-edit-state-path state) nil)
    (let ((eikonal.math::*formula-edit-document* document))
      ;; 焦点解析也要看见 document；否则 activate 会把 node-index 清成 NIL，
      ;; 后续 object-edit 走文档级 epoch，B 段缓存必然 miss。
      (eikonal.math:formula-editor-focus state a nil)
      (eikonal.document:call-with-document-command-transaction
       document
       (lambda ()
         (eikonal.math:formula-editor-type-character state #\a))
       :amalgamate t :owner session))
    (let* ((layout2 (eikonal.typesetting:typeset-document
                     document metrics :width 800))
           (lines2 (eikonal.typesetting:layout-lines layout2))
           (a-box2 (first (eikonal.typesetting:line-box-boxes (aref lines2 0))))
           (b-entry2 (paragraph-cache-entry-for-node layout2 b-node)))
      (check "只改公式 A 时 B 的段缓存复用"
             (and b-entry1 b-entry2
                  (eq (cdr b-entry1) (cdr b-entry2)))
             (format nil "~s / ~s" (and b-entry1 t) (and b-entry2 t)))
      (check "公式 A 的段盒确实重排" (not (eq a-box1 a-box2))))))

;; 分式比普通公式高：几何确实来自 TeX 盒而不是占位。;; 分式比普通公式高：几何确实来自 TeX 盒而不是占位。用盒的 height+depth 比，
;; FORMULA-SIZE 是宽度（含斜体修正），不适合当高度用。
(let ((plain-box (eikonal.editor.api:inline-object-typeset-box *plain*))
      (fraction-box (eikonal.editor.api:inline-object-typeset-box *fraction*)))
  (let ((plain-height (+ (eikonal.typesetting:box-height plain-box)
                         (eikonal.typesetting:box-depth plain-box)))
        (fraction-height (+ (eikonal.typesetting:box-height fraction-box)
                            (eikonal.typesetting:box-depth fraction-box))))
    (check "分式公式比普通公式高"
           (> fraction-height plain-height)
           (format nil "~a > ~a" fraction-height plain-height))))

(report-audit :label "行内公式集成检查")
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
