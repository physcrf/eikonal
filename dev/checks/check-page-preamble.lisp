;;; 检查：PF1.1 四段读与 `(preamble …)` 导言。
;;;
;;;   sbcl --non-interactive --load dev/checks/check-page-preamble.lisp
;;;
;;; PF1.4 之前写端仍产旧 `;;;` 头，所以这里同时钉住「新格式能读」「旧格式暂时
;;; 还能读（PF1.5 删）」。PF1.5 把后两条换成 page-preamble-missing。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "support.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defun load-page-text (text)
  (eikonal.file-io:load-document-from-stream
   (make-string-input-stream text)))

(defun text (&rest lines)
  (format nil "~{~a~%~}" lines))

;;; ---------------------------------------------------------------------------
;;; 1. 新格式：preamble + document
;;; ---------------------------------------------------------------------------

(let* ((page (load-page-text
              (text "(preamble :version 1 :requires ())"
                    "(document (block-page :heading (list \"T\") :attributes (:level 1)))")))
       (block (first (eikonal.page:document-elements page))))
  (check "新格式读成 document"
         (typep page 'eikonal.page:document)
         (format nil "~s" page))
  (check "新格式不是只读"
         (not (eikonal.page:document-read-only-p page)))
  (check "新格式块属性仍是 (:level 1)"
         (equal '(:level 1) (getf (rest block) :attributes))
         (format nil "~s" (getf (rest block) :attributes))))

;;; 导言字段进 document-fields；:read-only 生效。
(let ((page (load-page-text
             (text "(preamble :version 1 :requires () :style generic"
                   "          :title \"T\" :read-only t)"
                   "(document \"body\")"))))
  (check "导言 :style/:title 进 document-fields（alist，与旧页头同一接缝）"
         (let ((fields (eikonal.page:document-fields page)))
           (and (equal "generic" (cdr (assoc "style" fields :test #'string=)))
                (equal "T" (cdr (assoc "title" fields :test #'string=)))))
         (format nil "~s" (eikonal.page:document-fields page)))
  (check "导言 :read-only t 让页面只读"
         (eikonal.page:document-read-only-p page)))

;;; ---------------------------------------------------------------------------
;;; 2. 段顺序任意、definitions / pagedata 可省可先
;;; ---------------------------------------------------------------------------

(let ((page (load-page-text
             (text "(preamble :version 1 :requires ())"
                   "(pagedata)"
                   "(document \"正文\")"
                   "(definitions)"))))
  (check "段顺序任意（pagedata/document/definitions）"
         (and (typep page 'eikonal.page:document)
              (not (eikonal.page:document-read-only-p page)))
         (format nil "~s" page)))

;;; 注释在 preamble 前也允许。
(let ((page (load-page-text
             (text ";; 一个页面"
                   "(preamble :version 1 :requires ())"
                   "(document \"正文\")"))))
  (check "preamble 前的注释不影响读取"
         (typep page 'eikonal.page:document)
         (format nil "~s" page)))

;;; ---------------------------------------------------------------------------
;;; 3. 错误：缺 preamble、版本、重复段
;;; ---------------------------------------------------------------------------

(check "第一个形式不是 preamble -> page-preamble-missing"
       (handler-case
           (progn (load-page-text (text "(document \"x\")")) nil)
         (eikonal.page:page-preamble-missing () t)
         (error () nil)))

(check "版本不是 1 -> page-version-unsupported"
       (handler-case
           (progn (load-page-text
                   (text "(preamble :version 2 :requires ())" "(document \"x\")"))
                  nil)
         (eikonal.page:page-version-unsupported (condition)
           (eql 2 (eikonal.page:page-version-unsupported-version condition)))
         (error () nil)))

(check "两个 document 段 -> 页面错误"
       (handler-case
           (progn (load-page-text
                   (text "(preamble :version 1 :requires ())"
                         "(document \"a\")"
                         "(document \"b\")"))
                  nil)
         (eikonal.page:page-form-error () t)
         (error () nil)))

(check "缺少 document 段 -> 页面错误"
       (handler-case
           (progn (load-page-text
                   (text "(preamble :version 1 :requires ())" "(definitions)"))
                  nil)
         (eikonal.page:page-form-error () t)
         (error () nil)))

;;; ---------------------------------------------------------------------------
;;; 4. PF1.5：旧 `;;;` 头不再被读路径接受
;;; ---------------------------------------------------------------------------

(check "旧 ;;; 头 -> page-preamble-missing"
       (handler-case
           (progn
             (load-page-text
              (text ";;; eikonal-version: 1"
                    ";;; eikonal-requires: "
                    "(eikonal.page:document \"旧\")"))
             nil)
         (eikonal.page:page-preamble-missing () t)
         (error () nil)))

;;; ---------------------------------------------------------------------------
;;; 5. 写端（PF1.4）：preamble + document，两次写出字节相同
;;; ---------------------------------------------------------------------------

(defun write-buffer-text (buffer)
  (with-output-to-string (out)
    (eikonal.file-io:write-document-to-stream buffer out)))

(let* ((buffer (eikonal.base:make-text-buffer-from-string "hello"))
       (written (write-buffer-text buffer))
       (again (write-buffer-text buffer))
       (page (load-page-text written)))
  (check "写端产出 (preamble …) + (document …)"
         (and (search "(preamble :version 1" written)
              (search "(document" written)
              (not (search ";;; eikonal-version" written)))
         (format nil "~a" (subseq written 0 (min 120 (length written)))))
  (check "同一正文两次写出字节相同"
         (string= written again))
  (check "写出的新格式能读回"
         (and (typep page 'eikonal.page:document)
              (equal '("hello") (eikonal.page:document-elements page)))
         (format nil "~s" (eikonal.page:document-elements page)))
  ;; RF1.5：通用 buffer 写端不写页面字段（见 WRITE-DOCUMENT-TO-STREAM 的
  ;; docstring）；带 title/style 的页面必须走 eikon-document-save。
  (check "通用 buffer 写端不写 :fields（没有 title/style 可言）"
         (not (search ":title" written))
         (format nil "~a" (subseq written 0 (min 120 (length written))))))

(report-audit :label "页面导言")
(unless *check-runner-active*
  (uiop:quit (if (zerop *failures*) 0 1)))
