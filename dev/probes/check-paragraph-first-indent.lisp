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
      ;; 用户 2026-12-17：「段首缩进只要两个英文字符」——宽度是实测的两个 `n`，
      ;; 不是 2 × 字号（字号 14px 时 28px ≈ 四个多字符）。
      (let* ((base-style (eikonal.editor.surface::document-surface-base-text-style stream))
             (nn (eikonal.clim:with-drawing-options (stream :text-style base-style)
                   (eikonal.clim:stream-string-width stream "nn"))))
        (check "缩进为 2 时 :first-indent = 两个英文字符（nn）的实测宽"
               (and size nn (getf indented :first-indent)
                    (< (abs (- (getf indented :first-indent) nn)) 0.01)
                    (< (getf indented :first-indent) (* 2 size)))
               (format nil "nn=~s size=~s style=~s" nn size indented)))
      (check "版头（BASE 小于正文起点）不缩进"
             (null (getf front-style :first-indent))
             (format nil "style=~s" front-style))))
  ;; 段内 display 公式后面的那半段不是新段落，不缩首行（用户 2026-12-17）。
  (eikonal.clim.extensions:with-output-to-drawing-stream
      (stream :raster :pattern :width 400 :height 200 :recording-p t)
    (let* ((eikonal.editor.surface:*document-surface-style-stream* stream)
           (eikonal.editor.surface::*document-first-line-indent-chars* 2.0)
           (eikonal.editor.surface::*document-first-line-indent-start* 0)
           (metrics (eikonal.typesetting:make-fixed-metrics))
           (formula (eikonal.math:make-math-formula
                     (eikonal.math:seq #\x #\= 1) :style :display))
           (document (eikonal.file-io:make-tree-document
                      :nodes (list (eikonal.document:make-text-run "Before the formula.")
                                   (eikonal.document:make-inline-object formula)
                                   (eikonal.document:make-text-run "After the formula."))))
           (layout (eikonal.typesetting:typeset-document
                    document metrics :width 400
                    :style-context (constantly nil)
                    :paragraph-style
                    #'eikonal.editor.surface:document-surface-default-paragraph-style))
           (lines (coerce (eikonal.typesetting:layout-lines layout) 'list))
           (indent (eikonal.editor.surface::document-surface-first-line-indent-px
                    (eikonal.editor.surface::document-surface-body-font-size)))
           (first-line (first lines))
           (after-line (third lines)))
      (check "段内公式：段落有三行（前半段 / 公式 / 后半段）"
             (= 3 (length lines)) (format nil "lines=~d" (length lines)))
      (check "段内公式：前半段缩首行（:first-indent）"
             (and first-line indent
                  (< (abs (- (eikonal.typesetting:box-x first-line) indent)) 0.01))
             (format nil "x=~s indent=~s"
                     (and first-line (eikonal.typesetting:box-x first-line)) indent))
      (check "段内公式：后半段不缩首行"
             (and after-line
                  (< (abs (eikonal.typesetting:box-x after-line)) 0.01))
             (format nil "x=~s"
                     (and after-line (eikonal.typesetting:box-x after-line)))))))

(handler-bind ((error (lambda (c)
                        (format t "~&@@@ 错误 ~a~%" c)
                        (finish-output)
                        (sb-debug:print-backtrace :count 24 :stream *standard-output*)
                        (finish-output)
                        (uiop:quit 2))))
  (probe-body))

(format t "~&@@@ 检查 ~d 项，失败 ~d 项~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
