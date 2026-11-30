;;; 审计：块内上下移动 —— 目录（:toc）、引用、代码卡在版面里是**顶层一整行**，
;;; 光标进块之后按「下」必须逐行走完块，而不是一步跳到块后面的正文。
;;;
;;;   sbcl --non-interactive --load check-block-motion.lisp
;;;
;;; 背景（2026-11-30 用户报「光标没法在目录里面移动」）：`LAYOUT-LINES` 是顶层行表，
;;; 整个 TOC 只是一行（一个 782px 高的 block-box）。`%DOCUMENT-SURFACE-MOVE-DISPLAY-
;;; ROW` 按这张表走，于是块内光标的 y 对不上任何一行，函数返回 NIL，调用方退回按节点
;;; 移动 —— 「下」直接落到下一段正文。修法见 `%DOCUMENT-SURFACE-MOVE-BLOCK-ROW`：
;;; 光标在块里时先按块自己的行盒走，走不动才离开块。
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defun text (string) (eikonal.document:make-text-run string))
(defun brk () (eikonal.document:make-line-break))

(defparameter *document*
  (eikonal.document:make-simple-document
   :nodes (list (eikonal.document:make-block
                 :quote
                 (list (text "first line of the block") (brk)
                       (text "second line of the block") (brk)
                       (text "third line of the block")))
                (text "a paragraph after the block"))))

(defparameter *layout*
  (eikonal.typesetting:typeset-document
   *document* (eikonal.typesetting:make-fixed-metrics) :width 800))

(defun caret-y (path offset)
  (multiple-value-bind (x y)
      (eikonal.typesetting:layout-path-caret *layout* path offset)
    (values x y)))

(defun move (path offset direction)
  "在 PATH/OFFSET 处按 DIRECTION，回答 (VALUES NEW-PATH NEW-OFFSET)；走不动给 NIL。

  Y 的取法和生产代码一致：进了块用 LAYOUT-PATH-CARET，停在块**起点**（路径长度 1）
  用 LAYOUT-CARET —— 后者给的是整条顶层行（块）的 y，前者对块路径可能没有行。
"
  (multiple-value-bind (x y)
      (if (> (length path) 1)
          (eikonal.typesetting:layout-path-caret *layout* path offset)
          (eikonal.typesetting:layout-caret
           *layout* (eikonal.document:make-document-position (aref path 0) offset)))
    (multiple-value-bind (new-path new-offset)
        (unless (null y)
          (eikonal.editor.base::%document-surface-move-block-row
           *layout* path y x direction))
      (values new-path new-offset))))

(let* ((block-lines (loop for line across (eikonal.typesetting:layout-lines *layout*)
                          count (some (lambda (box)
                                        (typep box 'eikonal.typesetting:block-box))
                                      (eikonal.typesetting:line-box-boxes line)))))
  (format t "~&@@@ BLOCK-MOTION top-level-lines=~d block-lines=~d~%"
          (length (eikonal.typesetting:layout-lines *layout*)) block-lines)
  (check "块在顶层行表里只有一行（这就是问题的来源）"
         (= 1 block-lines)
         (format nil "~d" block-lines)))

(let ((first-path #(0 0))
      (second-path #(0 2))
      (last-path #(0 4)))
  (multiple-value-bind (path offset) (move first-path 0 :down)
    (check "块内第一行按「下」进到第二行"
           (and path (equalp path second-path))
           (format nil "~s ~s" path offset)))
  (multiple-value-bind (path offset) (move second-path 0 :up)
    (check "块内第二行按「上」回到第一行"
           (and path (equalp path first-path))
           (format nil "~s ~s" path offset)))
  (multiple-value-bind (path offset) (move last-path 3 :down)
    (check "块的最后一行按「下」交还给顶层（走不动）"
           (null path)
           (format nil "~s ~s" path offset)))
  (multiple-value-bind (path offset) (move first-path 0 :up)
    (check "块的第一行按「上」交还给顶层（走不动）"
           (null path)
           (format nil "~s ~s" path offset)))
  ;; 光标停在块**起点**（路径长度 1，点目录左边的空白就是这样）：第一下「下」必须进块。
  ;; 光标停在块**起点**（路径长度 1，点目录左边的空白就是这样）时它算在**第一行**上，
  ;; 所以「下」走到第二行 —— 与从 `#(0 0)` 起步一致；修之前这里整块跳过、落到块后面。
  (multiple-value-bind (path offset) (move #(0) 0 :down)
    (check "光标在块起点时按「下」进入块"
           (and path (equalp path #(0 2)))
           (format nil "~s ~s" path offset)))
  ;; 目标列保持：第二行第 10 列往下，落到第三行不是行首。
  (multiple-value-bind (path offset) (move second-path 10 :down)
    (check "块内逐行移动保持横向列"
           (and path (equalp path #(0 4)) (> offset 0))
           (format nil "~s ~s" path offset))))

;;; 块下面不该再按块高比例空出一截（用户 2026-11-30 报「目录下面的空行太多」）：
;;; 目录 30 行 782px，行距按块高算就是 259px 的空白。
(let* ((lines (eikonal.typesetting:layout-lines *layout*))
       (gap (- (eikonal.typesetting:line-box-y (aref lines 1))
               (+ (eikonal.typesetting:line-box-y (aref lines 0))
                  (eikonal.typesetting:box-height (aref lines 0))))))
  (format t "~&@@@ BLOCK-MOTION gap-after-block=~,1f~%" gap)
  (check "块后面的空白不是按块高算出来的"
         (< gap (* 2 (eikonal.typesetting:box-height (aref lines 1))))
         (format nil "~,1fpx" gap)))

;;; 块里的链接（生成的目录条目）：光标在块内时 LINK-VALUE-AT-POSITION 必须按路径找节点。
;;; 只按顶层下标找的话拿到的是块节点（kind :BLOCK），于是 C-c C-o 和 Enter 都当「没有
;;; 链接」—— 用户 2026-11-30 报「目录按 Enter 不跳转」就是这个。
(let* ((linked (eikonal.document:make-text-run
                "1  Chapter one" :attributes (list :link "#chapter-one")))
       (document (eikonal.document:make-simple-document
                  :nodes (list (eikonal.document:make-block :toc (list linked)))))
       (position (eikonal.document:make-document-position-path #(0 0) 3))
       (plain (eikonal.document:make-simple-document
               :nodes (list (eikonal.document:make-text-run "no link here")))))
  (check "块里的 text-run 能取到 :link"
         (equal (eikonal.editor.base::link-value-at-position document position)
                "#chapter-one")
         (format nil "~s" (eikonal.editor.base::link-value-at-position
                           document position)))
  (check "没有链接的文字给 NIL"
         (null (eikonal.editor.base::link-value-at-position
                plain (eikonal.document:make-document-position 0 2)))
         nil))

(unless (report-audit :label "块内移动与块内链接")
  (uiop:quit 1))
