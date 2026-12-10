;;; check-line-prefix.lisp --- 一次性探针：行首**生成前缀**（列表圆点/节号）的位置语义。
;;;
;;;   sbcl --non-interactive --load dev/probes/check-line-prefix.lisp
;;;
;;; 行首前缀（`%PREFIX-BLOCK-LINE`）不是文档文字：它在行里占宽、参与绘制，但任何文档位置
;;; 都不该解析到它。以前它的 `PATH`/`NODE-INDEX` 借用后面那段文字，于是标题第一个字
;;; 的偏移命中了前缀盒：光标画在节号上、方块里是标题首字（用户 2026-12-09 报
;;; 「把编号 1 完全遮住」）。这里用列表圆点（同一段代码）检查四条不变量：
;;;
;;;   1. 前缀盒带 `SOURCE :LINE-PREFIX`、`PATH #()`、`NODE-INDEX -1`；
;;;   2. 文字起点（offset = 文字盒的 START）的光标 x 是**文字盒**的 X，不是前缀的 0；
;;;   3. `LAYOUT-PATH-LINE-PREFIX` 能按位置找回前缀，几何与盒子一致；
;;;   4. 点在前缀上命中的是文字（扁平版 `LAYOUT-POSITION-AT` 给文字起点，块版
;;;      `LAYOUT-PATH-AT` 给块路径），不是 `#()` 那条假路径。
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.markdown" :silent t)
  (ql:quickload "eikonal.clim.raster-image" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok
    (incf *failures*)
    (format t "~&@@@ 失败 ~a~@[  ~a~]~%" name detail))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defun finish (tag)
  (format t "~&@@@ 检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
  (if (zerop *failures*)
      (progn (format t "~&@@@ ~a-OK~%" tag) (uiop:quit 0))
      (progn (format t "~&@@@ ~a-FAILED~%" tag) (uiop:quit 1))))

(eikonal.clim.extensions:with-output-to-drawing-stream
    (stream :raster :pattern :width 600 :height 400)
  (let* ((document
           (eikonal.markdown:make-markdown-tree-document "- 项目一~%- 项目二~%"))
         (eikonal.editor.surface:*document-surface-style-stream* stream)
         (eikonal.editor.surface:*document-surface-style-base-context*
           (eikonal.typesetting.clim::make-render-context
            :text-style (eikonal.clim:make-text-style :fix :roman 20)))
         (eikonal.editor.base::*font-size* 20)
         (metrics (eikonal.editor.base:make-clim-metrics stream))
         (layout (eikonal.typesetting:typeset-document
                  document metrics :width 500
                  :style-context #'eikonal.editor.surface:document-surface-style-context
                  :paragraph-style
                  #'eikonal.editor.surface:document-surface-default-paragraph-style))
         (prefix nil)
         (line nil)
         (first-text nil))
    (eikonal.typesetting:map-box-tree
     layout
     (lambda (box bx by l)
       (declare (ignore bx by))
       (when (and (eikonal.typesetting:text-box-p box)
                  (eikonal.typesetting:text-box-line-prefix-p box)
                  (null prefix))
         (setf prefix box
               line l
               first-text (find-if (lambda (other)
                                     (and (eikonal.typesetting:text-box-p other)
                                          (not (eikonal.typesetting:text-box-line-prefix-p
                                                other))))
                                   (eikonal.typesetting:line-box-boxes l))))))
    (check "行首前缀存在（列表圆点）" (not (null prefix)))
    (check "前缀盒带 SOURCE :LINE-PREFIX"
           (eq :line-prefix (eikonal.typesetting:box-source prefix))
           (format nil "~s" (eikonal.typesetting:box-source prefix)))
    (check "前缀盒的 PATH 是 #()"
           (zerop (length (eikonal.typesetting:text-box-path prefix)))
           (format nil "~s" (eikonal.typesetting:text-box-path prefix)))
    (check "前缀盒的 NODE-INDEX 是 -1"
           (= -1 (eikonal.typesetting:text-box-node-index prefix))
           (format nil "~s" (eikonal.typesetting:text-box-node-index prefix)))
    (check "前缀后面有真文字盒" (not (null first-text)))
    (when (and prefix line first-text)
      (let* ((path (eikonal.typesetting:text-box-path first-text))
             (start (eikonal.typesetting:text-box-start first-text))
             (position (eikonal.document:make-document-position-path path start))
             (prefix-x (eikonal.typesetting:box-x prefix))
             (prefix-width (eikonal.typesetting:box-width prefix))
             (text-x (eikonal.typesetting:box-x first-text)))
        (check "前缀占宽（>0）" (plusp prefix-width) (format nil "~s" prefix-width))
        (check "文字起点 = 前缀右缘" (= text-x (+ prefix-x prefix-width))
               (format nil "前缀 ~s + ~s vs 文字 ~s" prefix-x prefix-width text-x))
        ;; 两个 x 都是版面绝对坐标（行可能被缩进/右对齐整体挪过），所以只比较相对关系：
        ;; 前缀左缘 + 前缀宽 = 文字起点的光标 x。
        (check "文字起点的光标 x 在前缀右边（不是前缀的 0）"
               (= (eikonal.typesetting:layout-path-caret layout path start)
                  (+ (nth-value 2 (eikonal.typesetting:layout-path-line-prefix layout path start))
                     prefix-width))
               (format nil "~s vs ~s" (eikonal.typesetting:layout-path-caret layout path start)
                       (+ (nth-value 2 (eikonal.typesetting:layout-path-line-prefix layout path start))
                          prefix-width)))
        (multiple-value-bind (box found-line x y ascent descent first)
            (eikonal.typesetting:layout-path-line-prefix layout path start)
          (declare (ignore ascent descent))
          (check "按位置找回前缀盒" (eq box prefix))
          (check "找回的行盒是同一行" (eq found-line line))
          (check "前缀几何 x = 文字光标 x - 前缀宽"
                 (= x (- (eikonal.typesetting:layout-path-caret layout path start)
                         prefix-width))
                 (format nil "~s vs ~s" x
                         (- (eikonal.typesetting:layout-path-caret layout path start)
                            prefix-width)))
          (check "前缀几何 y = 行顶" (= y (eikonal.typesetting:line-box-y line))
                 (format nil "~s vs ~s" y (eikonal.typesetting:line-box-y line)))
          (check "FIRST-TEXT 是这一行第一个真文字盒" (eq first first-text)))
        ;; 点在圆点上：扁平版给文字起点，块版给块路径（都不是 #()）。
        (multiple-value-bind (index offset)
            (eikonal.typesetting:layout-position-at
             layout (+ prefix-x 2) (+ (eikonal.typesetting:line-box-y line) 8))
          (check "点在前缀上 → 扁平位置落在文字起点"
                 (and (= index (eikonal.typesetting:text-box-node-index first-text))
                      (= offset start))
                 (format nil "~s/~s" index offset)))
        (multiple-value-bind (hit-path hit-offset)
            (eikonal.typesetting:layout-path-at
             layout (+ prefix-x 2) (+ (eikonal.typesetting:line-box-y line) 8))
          (check "点在前缀上 → 路径版给块路径、偏移 0"
                 (and hit-path (plusp (length hit-path)) (zerop hit-offset))
                 (format nil "~s/~s" hit-path hit-offset)))))))

(finish "LINE-PREFIX")
