;;; check-paragraph-first-indent.lisp --- 段首缩进两字符（\parindent）。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-paragraph-first-indent.lisp
;;;
;;; 用户 2026-12-17 报「段首缩进两个字符」：正文段落的第一行缩进 2em、续行回左边距；
;;; 版头（题名/作者/单位/摘要，即第一个标题块之前）不缩；块与居中行不缩。
;;;
;;; 属性归页面 style：numeric style 的 :page 写 :paragraph-first-indent 2，
;;; generic/plain 不写（默认 0，不缩进）。本探针同时验引擎的行断行与 style→layout 桥。
(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.math" :silent t)
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.eikon" :silent t)
  (ql:quickload "eikonal.eikon.generic" :silent t)
  (ql:quickload "eikonal.clim.raster-image" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*) (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  (finish-output)
  ok)

(defun probe-lines (document metrics width indent line-break)
  "用 :FIRST-INDENT=INDENT 的段落样式排一遍，取回最终布局里的行盒。"
  (let ((layout
          (eikonal.typesetting:typeset-document
           document metrics :width width :style-context (constantly nil)
           :line-break line-break
           :paragraph-style (lambda (nodes w base)
                              (declare (ignore nodes w base))
                              (list :first-indent indent)))))
    (coerce (eikonal.typesetting:layout-lines layout) 'list)))

(defun probe-body ()
  (let* ((text (format nil "~{~a ~}" (loop repeat 80 collect "word")))
         (document (eikonal.base:document-from-page (eikonal.base:document text)))
         (metrics (eikonal.typesetting:make-fixed-metrics))
         (width 400)
         (indent 20))
    ;; 引擎的贪心/最优两条断行路都要认首行缩进。
    (dolist (break '(:greedy :optimal))
      (let* ((lines (probe-lines document metrics width indent break))
             (first (first lines))
             (second (second lines))
             (label (string-downcase (symbol-name break)))
             (right (and first
                         (+ (eikonal.typesetting:box-x first)
                            (eikonal.typesetting:box-width first)))))
        (check (format nil "~a 断行：段落有多行" label)
               (>= (length lines) 3) (format nil "lines=~d" (length lines)))
        (check (format nil "~a 断行：第一行整体右移 FIRST-INDENT" label)
               (and first (< (abs (- (eikonal.typesetting:box-x first) indent)) 0.01))
               (format nil "x=~s" (and first (eikonal.typesetting:box-x first))))
        (check (format nil "~a 断行：续行从左边距起排" label)
               (and second (< (abs (eikonal.typesetting:box-x second)) 0.01))
               (format nil "x=~s" (and second (eikonal.typesetting:box-x second))))
        (check (format nil "~a 断行：第一行按 WIDTH-FIRST-INDENT 断（不越右沿）" label)
               (and right (<= right (+ (- width indent) 0.01)))
               (format nil "right=~s limit=~s" right (- width indent))))))
  ;; Style 数据 → layout 读取的桥：numeric 有属性，generic 没有。
  (let* ((numeric (eikonal.eikon:find-eikon-style "numeric"))
         (generic (eikonal.eikon:find-eikon-style "generic"))
         (numeric-page (and numeric (eikonal.eikon:eikon-style-page numeric)))
         (generic-page (and generic (eikonal.eikon:eikon-style-page generic)))
         (numeric-doc (eikonal.eikon:make-eikon-document
                       :nodes (list (eikonal.document:make-text-run "Body."))
                       :fields (list (cons "style" "numeric"))
                       :style numeric
                       :style-name "numeric"))
         (generic-doc (eikonal.eikon:make-eikon-document
                       :nodes (list (eikonal.document:make-text-run "Body."))
                       :fields (list (cons "style" "generic"))
                       :style generic
                       :style-name "generic")))
    (check "numeric style 已登记并带 :paragraph-first-indent=2"
           (and numeric-page
                (eql 2 (getf numeric-page :paragraph-first-indent)))
           (format nil "page=~s" numeric-page))
    (check "generic style 不设 :paragraph-first-indent"
           (null (getf generic-page :paragraph-first-indent))
           (format nil "page=~s" generic-page))
    (check "numeric eikonal 页面解析出缩进 2"
           (eql 2 (eikonal.editor.surface::document-surface-page-paragraph-first-indent
                   numeric-doc)))
    (check "generic eikonal 页面解析出缩进 0"
           (zerop (eikonal.editor.surface::document-surface-page-paragraph-first-indent
                   generic-doc))))
  ;; 默认段落样式：页面 style 缩进为 0 时不加 :first-indent；为 2 时加 2×字号；
  ;; 版头（BASE 小于正文起点）即使有缩进也不加。
  (eikonal.clim.extensions:with-output-to-drawing-stream
      (stream :raster :pattern :width 400 :height 60 :recording-p t)
    (let* ((eikonal.editor.surface:*document-surface-style-stream* stream)
           (text "Some prose paragraph text.")
           (document (eikonal.base:document-from-page (eikonal.base:document text)))
           (nodes (eikonal.document:document-nodes document))
           (paragraph (list (first nodes)))
           (size (eikonal.editor.surface::document-surface-body-font-size))
           (no-indent
             (let ((eikonal.editor.surface::*document-first-line-indent-chars* 0.0))
               (eikonal.editor.surface:document-surface-default-paragraph-style
                paragraph 400 0)))
           (indented
             (let ((eikonal.editor.surface::*document-first-line-indent-chars* 2.0))
               (eikonal.editor.surface:document-surface-default-paragraph-style
                paragraph 400 0)))
           (front-style
             (let ((eikonal.editor.surface::*document-first-line-indent-chars* 2.0)
                   (eikonal.editor.surface::*document-first-line-indent-start* 5))
               (eikonal.editor.surface:document-surface-default-paragraph-style
                paragraph 400 0))))
      (check "缩进为 0 时默认段落样式不带 :first-indent"
             (null (getf no-indent :first-indent))
             (format nil "style=~s" no-indent))
      (check "缩进为 2 字号时正文段落带 :first-indent = 2 × 字号"
             (and size (getf indented :first-indent)
                  (< (abs (- (getf indented :first-indent) (* 2 size))) 0.01))
             (format nil "size=~s style=~s" size indented))
      (check "版头（BASE 小于正文起点）不缩进"
             (null (getf front-style :first-indent))
             (format nil "style=~s" front-style)))))

(handler-case (probe-body)
  (error (c)
    (format t "~&@@@ 错误 ~a~%" c)
    (finish-output)
    (let ((*debug-io* *standard-output*))
      (sb-debug:print-backtrace :count 12))
    (finish-output)
    (uiop:quit 2)))

(format t "~&@@@ 检查 ~d 项，失败 ~d 项~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
