;;; `.eikon` 文件头：版本、provider 声明与只读标志。
;;;
;;; 头部是页面的一部分，不是可选的注释：
;;;
;;;   ;;; eikonal-version: 1
;;;   ;;; eikonal-requires: eikonal.math eikonal.hyperlink
;;;   ;;; eikonal-read-only: nil
;;;
;;; 没有头部、版本不是 1、或缺 eikonal-requires 都不算页面（EF1 §3.1）。
;;; 写入端从内容推导 requires（见 COLLECT-PAGE-PROVIDERS），所以两处共用这一个文件。
(cl:in-package #:eikonal.page)

(defparameter +page-format-version+ 1
  "`.eikon` 页面格式的当前版本；v1 不保留任何 legacy 读取分支。")

(defstruct (page-header (:constructor make-page-header
                                      (&key version requires use read-only-p fields
                                            body-start)))
  version
  (requires '())
  (use '())
  (read-only-p nil)
  ;; 所有 `;;; eikonal-<名>: <值>` 字段，按文件顺序；已知字段同时也进上面的槽。
  ;; 未知字段原样保留、保存时写回（BK1 P1）；见 PAGE-HEADER-FIELD。
  (fields '())
  body-start)

(defun page-header-field (header name &optional default)
  "页头字段 NAME（字符串，大小写不敏感）的值；没有给 DEFAULT。"
  (let ((entry (assoc (string-downcase (string name))
                      (page-header-fields header) :test #'string=)))
    (if entry (cdr entry) default)))

(defun %header-line-p (line)
  "LINE 是不是页头注释行（以三个分号开头）。"
  (and (>= (length line) 3)
       (string= ";;;" line :end1 3 :end2 3)))

(defun %parse-header-line (line)
  "把 `;;; key: value` 拆成 (values 小写 key value)，不成 key/value 就给 NIL。"
  (let* ((text (subseq line 3))
         (colon (position #\: text)))
    (when colon
      (values (string-downcase (string-trim '(#\Space #\Tab)
                                            (subseq text 0 colon)))
              (string-trim '(#\Space #\Tab)
                           (subseq text (1+ colon)))))))

(defun %parse-read-only (text)
  "头部的布尔值；读不懂就 warning 并按 NIL。"
  (cond ((member text '("t" "true" "yes" "1") :test #'string-equal) t)
        ((member text '("nil" "false" "no" "0") :test #'string-equal) nil)
        (t (warn "eikonal-read-only 的值 ~s 读不懂，按 NIL 处理。" text)
           nil)))

(defun read-page-header (stream)
  "读 STREAM 开头连续的 `;;;` 头部，返回 PAGE-HEADER；失败时发页面错误。

读之前记下文件位置，返回时把流复位到页面正文起点（HEADER 的 BODY-START），
这样调用者可以接着读形式。头部结束的标志是第一个非 `;;;` 行；允许 UTF-8 BOM。
"
  (let ((start (file-position stream))
        (success-p nil))
    (unless start
      (error 'page-header-missing :form "这个流不支持 FILE-POSITION，无法定位页面正文。"))
    (unwind-protect
         (progn
           (file-position stream start)
           (let ((version nil)
                 (version-seen-p nil)
                 (requires nil)
                 (requires-seen-p nil)
                 (use nil)
                 (read-only-p nil)
                 (fields '())
                 (lines '())
                 (body-start nil))
             (loop
               (let ((line-start (file-position stream)))
                 (multiple-value-bind (line missing-newline-p)
                     (read-line stream nil nil)
                   (declare (ignore missing-newline-p))
                   (cond
                     ((null line)
                      (setf body-start (file-position stream))
                      (return))
                     ((and (null lines) (plusp (length line))
                           (char= (char line 0) #\uFEFF))
                      ;; BOM 只在第一行开头出现一次；去掉后重新判断是不是头部。
                      (let ((clean (subseq line 1)))
                        (if (%header-line-p clean)
                            (push clean lines)
                            (progn (setf body-start line-start) (return)))))
                     ((%header-line-p line)
                      (push line lines))
                     (t
                      (setf body-start line-start)
                      (return))))))
             (when (null lines)
               (error 'page-header-missing :form "文件开头没有 ;;; 页头。"))
             (dolist (line (nreverse lines))
               (multiple-value-bind (key value) (%parse-header-line line)
                 (cond
                   ((null key)
                    (if (and line (search "eikonal-autosave" line))
                        ;; 自动保存快照的第一行是快照头，不是页面头；当页面打开时
                        ;; 不要只 warn 然后继续（会把快照头当正文，且提示很含糊）。
                        (error "这是 eikonal 自动保存快照（~a），请用 M-x recover-autosave 恢复，不要当页面打开。"
                               line)
                        (warn "页头行读不懂，忽略：~s" line)))
                   ((string= key "eikonal-version")
                    (setf version-seen-p t
                          version (ignore-errors (parse-integer value)))) ; swallow-ok: bad version is a page error
                   ((string= key "eikonal-requires")
                    (setf requires-seen-p t
                          requires (if (zerop (length value))
                                       '()
                                       (uiop:split-string value
                                                          :separator '(#\Space #\Tab)))))
                   ((string= key "eikonal-use")
                    (setf use (if (zerop (length value))
                                  '()
                                  (mapcar #'string-downcase
                                          (uiop:split-string
                                           value :separator '(#\Space #\Tab))))))
                   ((string= key "eikonal-read-only")
                    (setf read-only-p (%parse-read-only value)))
                   (t
                    ;; 未知 `eikonal-*` 字段：保留，保存时写回；不是错误（BK1 P1）。
                    nil))
                 (when key
                   (push (cons key value) fields))))
             (unless version-seen-p
               (error 'page-header-missing
                      :form "页头缺少 ;;; eikonal-version: 1。"))
             (unless requires-seen-p
               (error 'page-header-missing
                      :form "页头缺少 ;;; eikonal-requires:（可以是空行）。"))
             (unless (eql version +page-format-version+)
               (error 'page-version-unsupported :version version))
             (let ((header (make-page-header
                            :version version
                            :requires (mapcar #'string-downcase requires)
                            :use use
                            :read-only-p read-only-p
                            :fields (nreverse fields)
                            :body-start (or body-start (file-position stream)))))
               (file-position stream (page-header-body-start header))
               (setf success-p t)
               header)))
      ;; 出错时复位，调用者才能从开头重新读；成功时停在正文起点。
      (unless success-p
        (ignore-errors (file-position stream start)))))) ; swallow-ok: best-effort reset

(defun read-page-header-from-string (string)
  "STRING 的开头读 PAGE-HEADER；正文起点以 BODY-START 为准。"
  (with-input-from-string (stream string)
    (read-page-header stream)))

(defparameter +managed-page-header-fields+
  '("eikonal-version" "eikonal-requires" "eikonal-use" "eikonal-read-only")
  "由核心槽管理的页头键；FIELDS 里的这些键不重复写。")

(defun write-page-header (stream &key elements requires use read-only-p fields)
  "把 v1 页头写进 STREAM。

ELEMENTS 是页面元素序列，用来推导 `eikonal-requires`；也可以直接给 REQUIRES
（小写字符串表）。FIELDS 是额外的 `(名 . 值)` 表（已有顺序），除了核心管理的
version/requires/use/read-only 之外原样写回；未知字段因此不丢（BK1 P1）。"
  (let ((requires (or requires (collect-page-providers elements))))
    (format stream ";;; eikonal-version: ~d~%" +page-format-version+)
    (format stream ";;; eikonal-requires: ~{~a~^ ~}~%" requires)
    (when use
      (format stream ";;; eikonal-use: ~{~a~^ ~}~%" use))
    (dolist (entry fields)
      (unless (member (car entry) +managed-page-header-fields+ :test #'string-equal)
        (format stream ";;; ~a: ~a~%" (car entry) (cdr entry))))
    (when read-only-p
      (format stream ";;; eikonal-read-only: t~%"))
    (values)))
