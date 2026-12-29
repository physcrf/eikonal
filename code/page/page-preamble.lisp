;;; `.eikon` 导言（PF1.1）：第一个顶层形式是 `(preamble …)`。
;;;
;;;   (preamble :version 1
;;;             :requires ("eikonal.image" "eikonal.math")
;;;             :style generic
;;;             :title "First-Order Parquet Calculation")
;;;
;;; 它取代旧的三行 `;;;` 注释头：`;;;` 头不可校验、不可重写，手写注释一存就没。
;;; 导言是**托管区**：读的时候认手写，存的时候按规范形式重写（PF1.4）。
;;;
;;; PF1.1 只做读：版本校验、requires 列表校验、已知/未知键保留。
;;; PF1.5 起旧 `;;;` 头已删；读端只认 `(preamble …)`。
(cl:in-package #:eikonal.page)

(defparameter +page-format-version+ 1
  "`.eikon` 页面格式的当前版本；导言的 :VERSION 必须是它。")

;;; ---------------------------------------------------------------------------
;;; 条件
;;; ---------------------------------------------------------------------------

(define-condition page-preamble-missing (page-error)
  ()
  (:report (lambda (condition stream)
             (format stream
                     "这不是一个 v1 页面：缺少页头（preamble）。第一个形式必须是 ~
                      (preamble :version 1 :requires (\"…\"))。~@
                      （~a）"
                     (or (page-form-error-form condition) "没有读到 preamble")))))

;;; ---------------------------------------------------------------------------
;;; 结构
;;; ---------------------------------------------------------------------------

(defstruct (page-preamble (:constructor %make-page-preamble
                            (&key version requires read-only-p fields commands)))
  "一个 `.eikon` 的导言；REQUIRES 是 provider 名字符串表。"
  version
  (requires '())
  (read-only-p nil)
  ;; 除 :VERSION / :REQUIRES 之外的键，按文件顺序（:STYLE / :TITLE / 未知键）。
  (fields '())
  ;; :COMMANDS 的解析结果（PAGE-COMMAND 列表）；原样字段仍留在 FIELDS 里写回。
  (commands '()))

(defun page-preamble-field (preamble name &optional default)
  "导言字段 NAME（关键字）的值；没有给 DEFAULT。"
  (getf (page-preamble-fields preamble) name default))

;;; ---------------------------------------------------------------------------
;;; 段名
;;; ---------------------------------------------------------------------------

(defparameter +page-format-vocabulary+
  '(preamble definitions document pagedata annotations definition data-ref)
  "页面格式自带的词汇：预置进页面命名空间，正文不必写包前缀。")

(defparameter +page-section-symbols+
  '(definitions document pagedata annotations)
  "除 preamble 之外三个段的名字；document 恰好一个，其余至多一个。")

(defun page-section-p (name)
  (and (member name +page-section-symbols+ :test #'eq) t))

;;; ---------------------------------------------------------------------------
;;; 读
;;; ---------------------------------------------------------------------------

(defun read-page-preamble (form)
  "把 `(preamble …)` FORM 读成 PAGE-PREAMBLE；不合法时发页面错误。"
  (unless (and (consp form) (eq (first form) 'preamble))
    (error 'page-preamble-missing :form form))
  (let ((plist (rest form)))
    (unless (evenp (length plist))
      (error 'page-form-error :form form))
    (let ((version (getf plist :version :missing)))
      (when (eq version :missing)
        (error 'page-preamble-missing :form form))
      (unless (eql version +page-format-version+)
        (error 'page-version-unsupported :version version)))
    (let ((requires (getf plist :requires '())))
      (unless (and (listp requires) (every #'stringp requires))
        (error 'page-form-error :form form)))
    (let ((fields
            ;; 与旧页头同一个接缝：document-fields 是 `(小写字符串 . 值)` 的 alist。
            (loop for (key value) on plist by #'cddr
                  unless (member key '(:version :requires :read-only) :test #'eq)
                    collect (cons (string-downcase (symbol-name key))
                                  (if (eq key :style)
                                      (string-downcase
                                       (if (symbolp value)
                                           (symbol-name value)
                                           (string value)))
                                      value)))))
      (%make-page-preamble
       :version (getf plist :version)
       :requires (copy-list (getf plist :requires '()))
       :read-only-p (getf plist :read-only nil)
       :fields fields
       :commands (parse-page-commands (getf plist :commands '()))))))


;;; ---------------------------------------------------------------------------
;;; 写（PF1.4）
;;; ---------------------------------------------------------------------------

(defparameter +page-preamble-known-fields+
  '(:style :title :commands)
  "已知的导言字段；其余字段按原顺序写回（键名转关键字）。")

(defun write-page-preamble (stream &key requires fields read-only-p)
  "把规范形式的 `(preamble …)` 写进 STREAM。

REQUIRES 是 provider 字符串表（会排序，保证同一内容同一字节）；FIELDS 是
`(:style :generic :title "…")` 这样的 plist，未知键也写回。"
  (let* ((requires (sort (remove-duplicates (copy-list requires)
                                            :test #'string-equal)
                         #'string-lessp))
         (fields (copy-list fields)))
    (format stream "(preamble :version ~d :requires (~{~s~^ ~})"
            +page-format-version+ requires)
    ;; 已知字段按固定顺序；未知字段保持 plist 顺序。
    ;; 值走 WRITE-PAGE-FORM：字符写 `#\\σ` 而不是 SBCL 的 `#\\GREEK_SMALL_LETTER_SIGMA`，
    ;; 与块段同一套 Unicode 写法（:commands 里的命令就是字符表）。
    (flet ((write-field (key value)
             (format stream " ~s " key)
             (write-page-form value stream)))
      (dolist (key +page-preamble-known-fields+)
        (let ((value (getf fields key)))
          (when value
            (write-field key value))))
      (loop for (key value) on fields by #'cddr
            unless (member key +page-preamble-known-fields+ :test #'eq)
              do (write-field key value)))
    (when read-only-p
      (format stream " :read-only t"))
    (format stream ")~%")
    (values)))
