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
;;; PF1.1 只做读：版本校验、requires 列表校验、已知/未知键保留。读端仍暂时接受
;;; 旧 `;;;` 头（PF1.5 删），所以旧页面在写端切到新格式之前还能打开。
(cl:in-package #:eikonal.page)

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
                            (&key version requires read-only-p fields)))
  "一个 `.eikon` 的导言；REQUIRES 是 provider 名字符串表。"
  version
  (requires '())
  (read-only-p nil)
  ;; 除 :VERSION / :REQUIRES 之外的键，按文件顺序（:STYLE / :TITLE / 未知键）。
  (fields '()))

(defun page-preamble-field (preamble name &optional default)
  "导言字段 NAME（关键字）的值；没有给 DEFAULT。"
  (getf (page-preamble-fields preamble) name default))

;;; ---------------------------------------------------------------------------
;;; 段名
;;; ---------------------------------------------------------------------------

(defparameter +page-format-vocabulary+
  '(preamble definitions document pagedata definition data-ref)
  "页面格式自带的词汇：预置进页面命名空间，正文不必写包前缀。")

(defparameter +page-section-symbols+
  '(definitions document pagedata)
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
    (let* ((fields (loop for (key value) on plist by #'cddr
                         unless (member key '(:version :requires) :test #'eq)
                           append (list key value)))
           ;; `:style generic` 里的 GENERIC 读在页面包里；规范成关键字，写端/主题
           ;; 查询才不会依赖某次读取的包身份。
           (style (getf fields :style))
           (style (if (and style (symbolp style) (not (keywordp style)))
                      (intern (string-upcase (symbol-name style)) :keyword)
                      style)))
      (when style (setf (getf fields :style) style))
      (%make-page-preamble
       :version (getf plist :version)
       :requires (copy-list (getf plist :requires '()))
       :read-only-p (getf plist :read-only nil)
       :fields fields))))
