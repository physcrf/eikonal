;;; check-cross-run-block-span.lisp --- 块内有行内对象时的跨 run 单字符删除。
;;;
;;; 用户 2026-12-25：列表项里两个相邻文字 run 之间按退格，minibuffer 显示
;;; 「跨 run 编辑只支持扁平的块」，退格无效。块里的行内公式该原样保留，
;;; 不能因为「块不扁平」就拒绝这一次单字符删除。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-cross-run-block-span.lisp

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-case
    (handler-bind ((warning #'muffle-warning))
      (ql:quickload "eikonal.editor" :silent t)
      (ql:quickload "eikonal.eikon" :silent t)
      (ql:quickload "eikonal.math" :silent t))
  (error (e)
    (format t "~&@@@ ERROR-LOAD: ~a~%"
            (substitute #\Space #\Newline (princ-to-string e)))
    (uiop:quit 1)))
(format t "~&@@@ 环境就绪~%") (finish-output)

(defvar *checks* 0)
(defvar *failures* 0)
(defvar *failed* nil)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok
    (incf *failures*)
    (push (list name detail) *failed*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name (and (not ok) detail)))

;;; 1. 列表项（:list-item）里有行内公式，两个相邻文字 run 之间删一个字符。
(let* ((formula (eikonal.math:make-math-formula (eikonal.math:var "x")))
       (doc (eikonal.document:make-simple-document)))
  (eikonal.document:document-insert
   doc (eikonal.document:make-document-position 0 0)
   (list (eikonal.document:make-text-run "intro")
         (eikonal.document:make-block
          :list-item
          (list (eikonal.document:make-text-run "ab")
                (eikonal.document:make-inline-object formula)
                (eikonal.document:make-text-run "cd")
                (eikonal.document:make-text-run "ef")))))
  (let* ((session (eikonal.editor.api:make-document-session
                   doc :mode (eikonal.editor.api:find-mode "eikon-mode")))
         (start (eikonal.document:document-position-from-path doc #(1 2) 1))
         (end (eikonal.document:document-position-from-path doc #(1 3) 0))
         (range (eikonal.document:make-document-range start end))
         (err nil))
    (handler-case
        (eikonal.base:session-edit session :delete-text :range range)
      (error (e) (setf err (format nil "~a" (substitute #\Space #\Newline
                                                        (princ-to-string e))))))
    (let* ((block (eikonal.document:document-node-at doc 1))
           (kids (eikonal.document:node-children block))
           (kinds (mapcar #'eikonal.document:node-kind kids)))
      (check "列表项内跨两个文字 run 的退格删除（块里有行内公式）"
             (and (null err)
                  (equal kinds '(:text :inline-object :text :text))
                  (string= "ab" (eikonal.document:node-text (first kids)))
                  (string= "c" (eikonal.document:node-text (third kids)))
                  (string= "ef" (eikonal.document:node-text (fourth kids)))
                  (string= "abcef" (eikonal.document:node-plain-text block))
                  (string= "intro"
                           (eikonal.document:node-text
                            (eikonal.document:document-node-at doc 0))))
             (format nil "err=~s kinds=~s texts=~s"
                     err kinds
                     (mapcar (lambda (k)
                               (if (eq (eikonal.document:node-kind k) :text)
                                   (eikonal.document:node-text k)
                                   :object))
                             kids))))))

;;; 2. 对照：块里没有行内对象（纯文字列表项）照旧能跨 run 删。
(let* ((doc (eikonal.document:make-simple-document)))
  (eikonal.document:document-insert
   doc (eikonal.document:make-document-position 0 0)
   (list (eikonal.document:make-text-run "intro")
         (eikonal.document:make-block
          :list-item
          (list (eikonal.document:make-text-run "cd")
                (eikonal.document:make-text-run "ef")))))
  (let* ((session (eikonal.editor.api:make-document-session
                   doc :mode (eikonal.editor.api:find-mode "eikon-mode")))
         (start (eikonal.document:document-position-from-path doc #(1 0) 1))
         (end (eikonal.document:document-position-from-path doc #(1 1) 0))
         (range (eikonal.document:make-document-range start end))
         (err nil))
    (handler-case
        (eikonal.base:session-edit session :delete-text :range range)
      (error (e) (setf err (format nil "~a" (princ-to-string e)))))
    (let* ((block (eikonal.document:document-node-at doc 1))
           (kids (eikonal.document:node-children block)))
      (check "纯文字列表项跨 run 删除（对照）"
             (and (null err)
                  (string= "cef" (eikonal.document:node-plain-text block)))
             (format nil "err=~s kids=~d text=~s"
                     err (length kids)
                     (eikonal.document:node-plain-text block))))))

(format t "~&@@@ 检查 ~d 项，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ CROSS-RUN-BLOCK-SPAN-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ CROSS-RUN-BLOCK-SPAN-FAILED~%") (uiop:quit 1)))
