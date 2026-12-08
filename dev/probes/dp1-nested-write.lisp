;;; DP1.1：嵌套写路径的端到端探针（复制块内文字 -> 粘回块内 -> 一条撤销）。
;;;
;;;   sbcl --non-interactive --load dev/probes/dp1-nested-write.lisp
;;;
;;; 手动探针，不是门禁；它回答 DP1.1 的验收：嵌套注解可加、fragment 取块内范围、
;;; 块内粘贴把正文与注解放在同一条撤销里。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail))
(defun report-probe (label)
  (format t "~&@@@ ~a：检查数 = ~d，失败数 = ~d~%" label *checks* *failures*))

(defun pos (path offset) (eikonal.document:make-document-position-path path offset))
(defun text-of (document) (eikonal.document:document-plain-text document))

(deftype fragment-p () 'eikonal.document:document-fragment)

;;; --- 1. 块内范围取 fragment -------------------------------------------------

(let* ((document (eikonal.base:make-tree-document
                  :nodes (list (eikonal.document:make-block
                                :paragraph
                                (list (eikonal.document:make-text-run "hello world"))))))
       (range (eikonal.document:make-document-range (pos #(0 0) 0) (pos #(0 0) 5)))
       (fragment (eikonal.editor.surface:document-copy-fragment-for-range
                  document range)))
  (check "块内部分文字复制返回 fragment（不再报错）"
         (typep fragment 'fragment-p)
         (format nil "~s" (type-of fragment)))
  (check "fragment 文本是选中的 5 个字符"
         (equal "hello" (eikonal.document:document-fragment-plain-text fragment))
         (eikonal.document:document-fragment-plain-text fragment)))

;;; --- 2. 粘回块内：正文 + 注解，一条撤销 --------------------------------------

(let* ((document (eikonal.base:make-tree-document
                  :nodes (list (eikonal.document:make-block
                                :paragraph
                                (list (eikonal.document:make-text-run "hello world"))))))
       (session (eikonal.base:make-document-session document :backend :tree))
       (range (eikonal.document:make-document-range (pos #(0 0) 0) (pos #(0 0) 5)))
       (annotation (eikonal.document:make-annotation
                    (pos #(0 0) 0) (pos #(0 0) 5) '(:text-style :strong)))
       (document (progn (eikonal.document:document-add-annotation document annotation)
                        document))
       (fragment (eikonal.document:document-fragment document range))
       (caret (pos #(0 0) 11)))
  (check "fragment 带一条注解"
         (= 1 (length (eikonal.document:document-fragment-annotations fragment))))
  (eikonal.editor.surface:yank-fragment-into-session session fragment :position caret)
  (check "粘回后正文追加"
         (equal "hello worldhello" (text-of document))
         (text-of document))
  (check "粘回后注解数量=2（原注解 + 粘贴带来的）"
         (= 2 (length (eikonal.document:document-annotations document)))
         (format nil "~d" (length (eikonal.document:document-annotations document))))
  (let ((newest (first (eikonal.document:document-annotations document))))
    (check "粘贴带来的注解落在块内路径上"
           (> (length (eikonal.document:document-position-path
                       (eikonal.document:annotation-start newest)))
              1)
           (format nil "~s" (eikonal.document:document-position-path
                             (eikonal.document:annotation-start newest)))))
  (let ((before-annotations (length (eikonal.document:document-annotations document))))
    (eikonal.base:session-undo session)
    (check "一次撤销同时撤掉粘贴的正文与注解"
           (and (equal "hello world" (text-of document))
                (= 1 (length (eikonal.document:document-annotations document))))
           (format nil "text=~s annotations=~d -> ~d"
                   (text-of document) before-annotations
                   (length (eikonal.document:document-annotations document))))))

;;; --- 3. 块内注解随编辑平移，undo/redo 回到/再前移 ---------------------------

(let* ((document (eikonal.base:make-tree-document
                  :nodes (list (eikonal.document:make-block
                                :paragraph
                                (list (eikonal.document:make-text-run "abcd"))))))
       (session (eikonal.base:make-document-session document :backend :tree))
       (annotation (eikonal.document:make-annotation
                    (pos #(0 0) 1) (pos #(0 0) 3) '(:text-style :strong)))
       (caret (pos #(0 0) 2)))
  (eikonal.document:document-add-annotation document annotation)
  (eikonal.base:session-edit
   session :insert-text
   :range (eikonal.document:make-document-range caret caret)
   :nodes "XY")
  (flet ((endpoints ()
           (let ((annotation (first (eikonal.document:document-annotations document))))
             (list (eikonal.document:document-position-offset
                    (eikonal.document:annotation-start annotation))
                   (eikonal.document:document-position-offset
                    (eikonal.document:annotation-end annotation))))))
    (check "块内插入后正文与注解端点一起平移"
           (and (equal "abXYcd" (text-of document))
                (equal '(1 5) (endpoints)))
           (format nil "text=~s ann=~s" (text-of document) (endpoints)))
    (eikonal.base:session-undo session)
    (check "undo 回到原正文与原注解端点"
           (and (equal "abcd" (text-of document))
                (equal '(1 3) (endpoints)))
           (format nil "text=~s ann=~s" (text-of document) (endpoints)))
    (eikonal.base:session-redo session)
    (check "redo 再前移"
           (and (equal "abXYcd" (text-of document))
                (equal '(1 5) (endpoints)))
           (format nil "text=~s ann=~s" (text-of document) (endpoints)))))

(report-probe "DP1.1/DP1.2 嵌套写路径")
(uiop:quit (if (zerop *failures*) 0 1))
