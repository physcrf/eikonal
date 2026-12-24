;;; check-block-end-gap-edit.lisp --- 块尾缝隙（标题最右边）上的退格与输入。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-block-end-gap-edit.lisp
;;;
;;; 用户 2026-12-24：光标停在 sec1 标题最右边（画在标题文字框外面）时按 Backspace
;;; 没有任何反应。
;;;
;;; `DOCUMENT-POSITION-CANONICAL` 把「run 末尾」折成同层下一个缝隙；对块里最后一个
;;; 文字叶，下一个缝隙就是**块尾缝隙** `(path=(.. n) offset=0)`（n = 孩子数）。这个
;;; 位置合法，但编辑原语按孩子下标取节点时拿到 NIL，于是报「跨行编辑的端点必须落在
;;; 文字上」，外层把错误吞掉，按键看起来毫无反应。
;;;
;;; 契约：
;;;   * 标题文字末尾的规范拼法就是块尾缝隙（前提，失败说明诊断口径变了）；
;;;   * 块尾缝隙上 :delete-text 删掉最后一个字符，光标落在文字上；
;;;   * 块尾缝隙上 :insert-nodes 把文字接在最后一个文字叶后面（留在块内）；
;;;   * 多子节点的块也一样：折到最后一个文字叶的末尾。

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

(defun try-edit (thunk)
  "跑一次编辑；返回 NIL 表示成功，否则返回错误文字。"
  (handler-case (progn (funcall thunk) nil)
    (error (e) (format nil "~a" e))))

;;; ---------------------------------------------------------------------------
;;; 1. 单文字叶的标题块：块尾缝隙上退格、输入
;;; ---------------------------------------------------------------------------

(let* ((text "Heading ABC")
       (len (length text)))
  (multiple-value-bind (document session)
      (make-session
       (list (eikonal.document:make-block
              :heading (list (eikonal.document:make-text-run text)))))
    (let* ((run-end (doc-position #(0 0) len))
           (canonical (eikonal.document:document-position-canonical document run-end)))
      (check "标题文字末尾的规范拼法是块尾缝隙"
             (and (equalp (eikonal.document:document-position-path canonical) #(0 1))
                  (zerop (eikonal.document:document-position-offset canonical)))
             (format nil "path=~s offset=~s"
                     (eikonal.document:document-position-path canonical)
                     (eikonal.document:document-position-offset canonical)))
      ;; 退格：从块尾缝隙删掉最后一个字符
      (let ((err (try-edit
                  (lambda ()
                    (eikonal.base:session-edit
                     session :delete-text
                     :range (doc-range (doc-position #(0 0) (1- len)) canonical))))))
        (check "块尾缝隙上退格删掉最后一个字符"
               (and (null err) (string= (plain document) "Heading AB"))
               (format nil "err=~a text=~s" err (plain document))))
      ;; 输入：在块尾缝隙上插入文字
      (let ((err (try-edit
                  (lambda ()
                    (eikonal.base:session-edit
                     session :insert-nodes
                     :range (doc-range canonical canonical)
                     :nodes (list (eikonal.document:make-text-run "!")))))))
        (check "块尾缝隙上输入接在标题文字后面"
               (and (null err) (string= (plain document) "Heading AB!"))
               (format nil "err=~a text=~s" err (plain document)))))))

;;; ---------------------------------------------------------------------------
;;; 2. 两个文字子的块：块尾缝隙折到最后一个文字叶的末尾
;;; ---------------------------------------------------------------------------

(multiple-value-bind (document session)
    (make-session
     (list (eikonal.document:make-block
            :paragraph (list (eikonal.document:make-text-run "AB")
                             (eikonal.document:make-text-run "CD")))))
  (let* ((end-gap (doc-position #(0 2) 0))
         (err (try-edit
               (lambda ()
                 (eikonal.base:session-edit
                  session :delete-text
                  :range (doc-range (doc-position #(0 1) 1) end-gap))))))
    (check "多子块的块尾缝隙退格删掉最后一个字符"
           (and (null err) (string= (plain document) "ABC"))
           (format nil "err=~a text=~s" err (plain document)))))

(format t "~&@@@ 块尾缝隙编辑：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(format t "~&@@@ ~:[BLOCK-END-GAP-FAILED~;BLOCK-END-GAP-OK~]~%" (zerop *failures*))
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
