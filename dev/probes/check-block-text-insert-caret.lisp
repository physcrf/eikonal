;;; check-block-text-insert-caret.lisp --- 块内连打文字不再反序。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-block-text-insert-caret.lisp
;;;
;;; 用户 2026-12-25：在 derivations.eikon 的列表项里（有行内公式、文字带尾随空格）
;;; 连打 "sa" 显示成 "as"。
;;;
;;; 原因：%TREE-BLOCK-EDIT-RUN 的纯文字分支把返回的「插入后位置」写成了
;;; (+ (offset start) 0)——插入的字符数被换成 0（d5179561 里从 length (%nodes-text nodes)
;;; 改来的）。光标停在插入的字符前面，下一次按键又插在同一处，字序反了。
;;;
;;; 契约：
;;;   * 块里同一 run 内插一个字符，返回的位置在插入字符之后（offset + 长度）；
;;;   * 连打 s、a 得到 "sa"；
;;;   * 多子 run（列表项/带行内对象的块）同样；
;;;   * 退格删掉一个字符后光标回到删除点，不多退一格。

(cl:in-package #:cl-user)

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.eikon" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name (and (not ok) detail))
  (finish-output)
  ok)

(defun doc-position (path offset)
  (eikonal.document:make-document-position-path (coerce path 'vector) offset))

(defun doc-range (start end)
  (eikonal.document:make-document-range start end))

(defun make-session (nodes)
  (let* ((document (eikonal.document:make-simple-document :nodes nodes))
         (session (eikonal.base:make-document-session
                   document :backend :tree
                   :mode (eikonal.base:find-mode 'eikonal.eikon:eikon-mode))))
    (values document session)))

(defun plain (document)
  (eikonal.document:document-plain-text document))

(defun caret (session)
  (eikonal.base:view-state-caret (eikonal.base:session-view-state session)))

(defun set-caret (session position)
  (eikonal.base::%session-note-caret session position))

(defun type-char (session character)
  "模拟按键：在光标处以空区间 :insert-text 插一个字符（和 GUI 输入同一条路）。"
  (let ((position (caret session)))
    (eikonal.base:session-edit
     session :insert-text
     :range (doc-range position position)
     :nodes (string character))))

(defun caret-offset (session)
  (eikonal.document:document-position-offset (caret session)))

;;; ---------------------------------------------------------------------------
;;; 1. 单 run 的段落块：连打 s、a
;;; ---------------------------------------------------------------------------

(multiple-value-bind (document session)
    (make-session
     (list (eikonal.document:make-block
            :paragraph (list (eikonal.document:make-text-run "written ")))))
  (set-caret session (doc-position #(0 0) 7))
  (type-char session #\s)
  (check "插入一个字符后光标落在它后面"
         (and (string= (plain document) "writtens ")
              (= (caret-offset session) 8))
         (format nil "text=~s offset=~s" (plain document) (caret-offset session)))
  (type-char session #\a)
  (check "连打 s、a 得到正序 writtensa"
         (string= (plain document) "writtensa ")
         (format nil "text=~s" (plain document)))
  ;; 退格：删掉刚插入的 a，光标回到插入点
  (let ((position (caret session)))
    (eikonal.base:session-edit
     session :delete-text
     :range (doc-range (doc-position #(0 0) (1- (caret-offset session))) position)))
  (check "退格后光标回到删除点（不多退一格）"
         (and (string= (plain document) "writtens ")
              (= (caret-offset session) 8))
         (format nil "text=~s offset=~s" (plain document) (caret-offset session))))

;;; ---------------------------------------------------------------------------
;;; 2. 多子 run 的列表项块（像 derivations.eikon 的 "(ordered t :indent 2)" 项）：
;;;    最后一个文字 run 前后都有别的子节点
;;; ---------------------------------------------------------------------------

(multiple-value-bind (document session)
    (make-session
     (list (eikonal.document:make-block
            :list-item (list (eikonal.document:make-text-run " A point on ")
                             (eikonal.document:make-text-run "the contour time ")
                             (eikonal.document:make-text-run "; real time is also written "))
            :attributes '(:ordered t :indent 2))))
  (set-caret session (doc-position #(0 2) 27))
  (type-char session #\s)
  (type-char session #\a)
  (check "列表项块里连打 s、a 也是正序"
         (string= (plain document)
                  " A point on the contour time ; real time is also writtensa ")
         (format nil "text=~s" (plain document)))
  (check "列表项块里光标跟到最后一个字符之后"
         (let ((position (caret session)))
           (and (equalp (eikonal.document:document-position-path position) #(0 2))
                (= (eikonal.document:document-position-offset position) 29)))
         (format nil "path=~s offset=~s"
                 (eikonal.document:document-position-path (caret session))
                 (caret-offset session))))

(format t "~&@@@ 块内连打文字光标探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(format t "~&@@@ ~:[BLOCK-TEXT-INSERT-FAILED~;BLOCK-TEXT-INSERT-OK~]~%" (zerop *failures*))
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
