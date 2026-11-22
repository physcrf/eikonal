;;; 审计：UD2 往返稳定 —— scratch → `.eikon` → 重开 → 再存，字节级稳定。
;;;
;;; 覆盖任务 §2 项 3 的四类内容：
;;;   * 行首/行尾空行（页面里就是开头/结尾的 `:LINE`）；
;;;   * 行内对象（公式）；
;;;   * 块（只有 tree 后端合法；scratch 装不下块，由 check-document-shape 断言拒绝）；
;;;   * 只读 header（`;;; eikonal-read-only: t`）。
;;;
;;; 另外顺带断言：scratch 存出来的页面用 tree 后端重开，形状与 scratch 自己相同
;;; （与 check-document-shape 同一条投影）。
;;;
;;;   sbcl --non-interactive --load check-eikon-roundtrip.lisp
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.eikon" :silent t))

;;; ---------------------------------------------------------------------------
;;; 工具
;;; ---------------------------------------------------------------------------

(defparameter *dir* (merge-pathnames "eikonal-eikon-roundtrip/"
                                     (uiop:temporary-directory)))

(when (uiop:directory-exists-p *dir*)
  (uiop:delete-directory-tree *dir* :validate t))
(ensure-directories-exist *dir*)

(defun file-text (path)
  (with-open-file (in path :direction :input :external-format :utf-8)
    (let ((text (make-string (file-length in))))
      (subseq text 0 (read-sequence text in)))))

(defun state-path (name)
  (merge-pathnames name *dir*))

(defun eikon-mode ()
  (eikonal.base:find-mode 'eikonal.eikon:eikon-mode))

(defun scratch-buffer ()
  (eikonal.base:make-scratch-buffer :mode (eikon-mode)))

(defun page (&rest elements)
  (apply #'eikonal.base:document elements))

(defun formula (&rest form)
  (apply #'eikonal.math:make-math-formula form))

(defun shape (document)
  (eikonal.document:document-shape document))

;;; ---------------------------------------------------------------------------
;;; 1. scratch（buffer 后端）→ .eikon → 重开（tree 后端）→ 再存
;;; ---------------------------------------------------------------------------

(defparameter *scratch-page*
  (list :line :line
        "leading blank lines above"
        :line
        "text with an object: "
        (formula '(+ x 1))
        " and more text"
        :line
        :line
        "trailing blank lines below"
        :line))

(let* ((source (scratch-buffer))
       (first (state-path "scratch-1.eikon"))
       (second (state-path "scratch-2.eikon")))
  (eikonal.editor.base:insert-document source *scratch-page*)
  (let ((shape-before (shape source)))
    (eikonal.base:document-save source first)
    (check "scratch 存成 .eikon 时写的是页面形式"
           (search "(eikonal.base:document" (file-text first))
           (file-text first))
    (check "scratch 页面保留行首/行尾空行"
           (and (search "(eikonal.base:document :line :line" (file-text first))
                (search ":line)" (file-text first)))
           (file-text first))
    (let ((reopened (eikonal.eikon:eikon-document-load first)))
      (check "重开的 tree 页面与 scratch 形状相同"
             (equal shape-before (shape reopened))
             (format nil "scratch=~s tree=~s" shape-before (shape reopened)))
      (check "重开的页面带公式对象"
             (loop for index below (eikonal.document:document-node-count reopened)
                   thereis (let ((node (eikonal.document:document-node-at
                                        reopened index)))
                             (and (eq (eikonal.document:node-kind node)
                                      :inline-object)
                                  (typep (eikonal.document:node-object node)
                                         'eikonal.math:formula)))))
      (eikonal.base:document-save reopened second)
      (check "重开后再存：字节级稳定"
             (string= (file-text first) (file-text second))
             (format nil "~a~%---~%~a" (file-text first) (file-text second)))
      (check "第三次重开形状仍不变"
             (equal shape-before
                    (shape (eikonal.eikon:eikon-document-load second)))))))

;; 没有对象的纯文本 scratch 也要稳定，且不能被写成空文件。
(let* ((source (scratch-buffer))
       (first (state-path "plain-1.eikon"))
       (second (state-path "plain-2.eikon")))
  (eikonal.editor.base:insert-document source (list :line "plain" :line))
  (eikonal.base:document-save source first)
  (eikonal.base:document-save (eikonal.eikon:eikon-document-load first) second)
  (check "纯文本 scratch 往返字节稳定"
         (string= (file-text first) (file-text second))))

;;; ---------------------------------------------------------------------------
;;; 2. 块页面（只有 tree 后端合法）
;;; ---------------------------------------------------------------------------

(defparameter *block-page*
  (page (eikonal.base:make-block-page
         :paragraph (list "paragraph" :line "with two lines"))
        (eikonal.base:make-block-page
         :quote (list "quoted " (formula 'x)))
        :line
        "after the blocks"))

(let* ((document (eikonal.eikon:eikon-document-from-page *block-page*))
       (first (state-path "block-1.eikon"))
       (second (state-path "block-2.eikon")))
  (eikonal.base:document-save document first)
  (check "块页面用 make-block-page 写出块"
         (and (search "MAKE-BLOCK-PAGE" (string-upcase (file-text first)))
              (search ":PARAGRAPH" (string-upcase (file-text first)))
              (search ":QUOTE" (string-upcase (file-text first))))
         (file-text first))
  (let ((reopened (eikonal.eikon:eikon-document-load first)))
    (check "重开的页面保留块形状"
           (equal (shape document) (shape reopened))
           (format nil "before=~s after=~s" (shape document) (shape reopened)))
    (eikonal.base:document-save reopened second)
    (check "块页面重开后再存：字节级稳定"
           (string= (file-text first) (file-text second))
           (format nil "~a~%---~%~a" (file-text first) (file-text second)))))

;;; ---------------------------------------------------------------------------
;;; 2b. 只读 header：buffer 存出 → tree 读回仍是只读 → 序列化字节不变
;;; ---------------------------------------------------------------------------
;;;
;;; tree 后端拒绝保存只读页面（`TREE-DOCUMENT-SAVE` 的只读门），所以「再存一次」这一
;;; 步用 codec 的 writer 直接写字符串：验的是读 → 写不丢 header、不改页面形式。

(let* ((source (scratch-buffer))
       (path (state-path "read-only.eikon")))
  (eikonal.editor.base:insert-document source (list "read-only page" :line
                                                    (formula '(= y 3))))
  (setf (eikonal.base:document-read-only source) t)
  (eikonal.base:document-save source path)
  (check "只读缓冲区存出只读 header"
         (search ";;; eikonal-read-only: t" (file-text path))
         (file-text path))
  (let ((reopened (eikonal.eikon:eikon-document-load path)))
    (check "重开的 tree 页面仍是只读"
           (eikonal.base:document-read-only reopened))
    (check "只读页面的内容与源缓冲区同形"
           (equal (shape reopened) (shape source))
           (format nil "tree=~s buffer=~s" (shape reopened) (shape source)))
    (let ((again (with-output-to-string (out)
                   (eikonal.eikon:write-eikon-document-to-stream reopened out))))
      (check "只读页面序列化后字节不变（header 与正文都在）"
             (string= (file-text path) again)
             (format nil "~a~%---~%~a" (file-text path) again)))))

;;; ---------------------------------------------------------------------------
;;; 3. 页面开头的空行（tree 后端直接写）
;;; ---------------------------------------------------------------------------

(let* ((page (page :line :line "first text" :line "last text" :line))
       (document (eikonal.eikon:eikon-document-from-page page))
       (first (state-path "page-1.eikon"))
       (second (state-path "page-2.eikon")))
  (eikonal.base:document-save document first)
  (eikonal.base:document-save (eikonal.eikon:eikon-document-load first) second)
  (check "开头/结尾空行的页面往返字节稳定"
         (string= (file-text first) (file-text second))
         (format nil "~a~%---~%~a" (file-text first) (file-text second)))
  (check "开头空行没有被 codec 吃掉"
         (search "(eikonal.base:document :line :line" (file-text first))
         (file-text first)))

(report-audit :label "eikon 页面往返（UD2）")
(if (zerop *failures*)
    (progn (format t "~&@@@ EIKON-ROUNDTRIP-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ EIKON-ROUNDTRIP-FAILED~%") (uiop:quit 1)))
