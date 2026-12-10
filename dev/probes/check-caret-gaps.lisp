;;; CM3 T3：退格/Delete 的缝隙范围（surface 层，无需窗口）。
;;;
;;;   sbcl --non-interactive --load dev/probes/check-caret-gaps.lisp
;;;
;;; 覆盖：文字内、行尾、换行两侧、对象左右、块首/块尾（跨容器应给 NIL）。
(cl:in-package #:cl-user)

(defparameter *failures* 0)
(defun check (name condition &optional detail)
  (if condition
      (format t "~&@@@ 通过 ~a~%" name)
      (progn (incf *failures*)
             (format t "~&@@@ 失败 ~a~@[（~a）~]~%" name detail))))

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defun p (slot &optional (offset 0))
  (eikonal.document:make-document-position-path (vector 0 slot) offset))

(defun range-p (range start end)
  (and range
       (eikonal.document:position= (eikonal.document:document-range-start range) start)
       (eikonal.document:position= (eikonal.document:document-range-end range) end)))

(let* ((document (eikonal.document:make-simple-document
                  :nodes (list (eikonal.document:make-block
                                :quote
                                (list (eikonal.document:make-text-run "ab")
                                      (eikonal.document:make-inline-object
                                       (list :object))
                                      (eikonal.document:make-text-run "cd")
                                      (eikonal.document:make-line-break)
                                      (eikonal.document:make-text-run "ef")))))))
  (check "文字内退格：删前一个字符"
         (range-p (eikonal.editor.surface:document-surface-backspace-range
                   document (p 0 1))
                  (p 0 0) (p 0 1)))
  (check "文字内 Delete：删后一个字符"
         (range-p (eikonal.editor.surface:document-surface-delete-range-after
                   document (p 0 0))
                  (p 0 0) (p 0 1)))
  (check "对象位置 Delete：删对象本身"
         (range-p (eikonal.editor.surface:document-surface-delete-range-after
                   document (p 1 0))
                  (p 1 0) (p 2 0)))
  (check "对象位置退格：删前一个原子"
         (range-p (eikonal.editor.surface:document-surface-backspace-range
                   document (p 1 0))
                  (p 0 1) (p 1 0)))
  (check "对象之后退格：删对象"
         (range-p (eikonal.editor.surface:document-surface-backspace-range
                   document (p 2 0))
                  (p 1 0) (p 2 0)))
  (check "下一行行首退格：删换行（两行拼接）"
         (range-p (eikonal.editor.surface:document-surface-backspace-range
                   document (p 4 0))
                  (p 3 0) (p 4 0)))
  (check "换行位置 Delete：删换行"
         (range-p (eikonal.editor.surface:document-surface-delete-range-after
                   document (p 3 0))
                  (p 3 0) (p 4 0)))
  (check "块首退格：跨容器给 NIL"
         (null (eikonal.editor.surface:document-surface-backspace-range
                document (p 0 0))))
  (check "块尾 Delete：跨容器给 NIL"
         (null (eikonal.editor.surface:document-surface-delete-range-after
                document (p 5 0))))
  (check "块路径向右进入第一个叶子缝隙"
         (eikonal.document:position=
          (eikonal.document:document-gap-next
           document (eikonal.document:make-document-position-path #(0) 0))
          (p 0 0))))

(format t "~&@@@ caret gaps 探针：失败 ~d~%" *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
