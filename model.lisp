;;;; 页面模型与错误条件（EX1.2 §5/§6）。
;;;;
;;;; 单位统一是 **pt**（A4 = 595×842）；PNG 的像素 = pt × dpi/72，SVG 的用户坐标
;;;; 就是 pt。页面模型只描述「一张纸 + 页边距 + 这段 layout 在本页的纵向范围」，
;;;; 不认识任何格式。
(cl:in-package #:eikonal.export)

;;; ---------------------------------------------------------------------------
;;; 条件
;;; ---------------------------------------------------------------------------

(define-condition export-error (error)
  ((message :initarg :message :initform nil :reader export-error-message))
  (:report (lambda (condition stream)
             (format stream "导出失败~@[：~a~]" (export-error-message condition))))
  (:documentation "所有导出错误的基类。"))

(defvar *export-backends* (make-hash-table :test #'eq)
  "格式关键字 -> 后端实例；后端在各自的系统加载时登记。")

(defun list-export-backends ()
  "已登记的后端，按名字排序。"
  (sort (loop for backend being the hash-values of *export-backends*
              collect backend)
        #'string< :key #'export-backend-name))

(define-condition export-unsupported-format (export-error)
  ((format :initarg :format :reader export-format))
  (:default-initargs :message nil)
  (:report (lambda (condition stream)
             (format stream "不支持的导出格式：~s（可用：~{~s~^、~}）"
                     (export-format condition)
                     (mapcar #'export-backend-name (list-export-backends)))))
  (:documentation "格式没有对应后端，或后端系统没有加载。"))

(define-condition export-page-range-error (export-error)
  ((index :initarg :index :reader export-page-index)
   (count :initarg :count :reader export-page-count))
  (:report (lambda (condition stream)
             (format stream "页号 ~d 超出范围（共 ~d 页，页码从 1 开始）"
                     (export-page-index condition)
                     (export-page-count condition))))
  (:documentation "请求的单页不存在。"))

(define-condition export-latex-error (export-error)
  ()
  (:documentation "LaTeX 投影无法表示这个文档（未知节点/缺上下文）。"))

;;; ---------------------------------------------------------------------------
;;; 页面尺寸
;;; ---------------------------------------------------------------------------

(defparameter +page-sizes+
  '((:a3 842 1191)
    (:a4 595 842)
    (:a5 420 595)
    (:b5 499 709)
    (:letter 612 792)
    (:legal 612 1008))
  "常用纸张的 (关键字 宽 高)，单位 pt（1pt = 1/72 in）。")

(defparameter *default-page-size* :a4)

(defparameter *default-margins* '(56 56 56 56)
  "默认页边距 (上 右 下 左)，单位 pt。")

(defparameter *default-dpi* 96
  "PNG 默认 dpi；device scale = dpi/72，所以 A4@96dpi = 793×1123。")

(defun page-size (size)
  "SIZE（关键字或 (宽 高)）→ (values 宽 高)，单位 pt。

关键字不区分大小写，也接受字符串（命令行/文件名来的）。"
  (etypecase size
    (cons
     (destructuring-bind (width height) size
       (unless (and (realp width) (plusp width)
                    (realp height) (plusp height))
         (error 'export-error
                :message (format nil "页面尺寸必须是正数对，得到 ~s" size)))
       (values width height)))
    ((or keyword symbol string)
     (let* ((key (intern (string-upcase (string size)) :keyword))
            (entry (assoc key +page-sizes+)))
       (unless entry
         (error 'export-error
                :message (format nil "未知纸张 ~s（可用：~{~s~^、~}）"
                                 size (mapcar #'first +page-sizes+))))
       (values (second entry) (third entry))))))

(defun normalize-margins (margins)
  "页边距统一成 4 个非负数 (上 右 下 左)。"
  (let ((margins (or margins *default-margins*)))
    (unless (and (listp margins) (= 4 (length margins))
                 (every (lambda (x) (and (realp x) (>= x 0))) margins))
      (error 'export-error
             :message (format nil "页边距必须是 4 个非负数 (上 右 下 左)，得到 ~s"
                              margins)))
    (copy-list margins)))

;;; ---------------------------------------------------------------------------
;;; 页面
;;; ---------------------------------------------------------------------------

(defstruct (page (:constructor %make-page))
  "一张纸：尺寸/边距 + 本页在 LAYOUT 里的纵向范围 [Y0, Y1)。"
  (index 0 :type integer)
  (width 595 :type real)
  (height 842 :type real)
  (margins *default-margins* :type list)
  (layout nil)
  (y0 0 :type real)
  (y1 0 :type real)
  (document nil))

(defun make-page (&key (index 0) (width 595) (height 842) margins layout
                       (y0 0) (y1 0) document)
  (unless (and (integerp index) (>= index 0))
    (error 'export-error :message (format nil "页索引必须是非负整数，得到 ~s" index)))
  (%make-page :index index
              :width width :height height
              :margins (normalize-margins margins)
              :layout layout :y0 y0 :y1 y1 :document document))

(defun page-margin-top (page) (first (page-margins page)))
(defun page-margin-right (page) (second (page-margins page)))
(defun page-margin-bottom (page) (third (page-margins page)))
(defun page-margin-left (page) (fourth (page-margins page)))

(defun page-content-width (page)
  (- (page-width page) (page-margin-left page) (page-margin-right page)))

(defun page-content-height (page)
  (- (page-height page) (page-margin-top page) (page-margin-bottom page)))

(defun page-content-x (page)
  (page-margin-left page))

(defun page-content-y (page)
  (page-margin-top page))

(defun page-count (pages)
  (length pages))

(defun normalize-export-format (format)
  "把 :PNG / \"png\" 之类统一成关键字。"
  (intern (string-upcase (string format)) :keyword))
