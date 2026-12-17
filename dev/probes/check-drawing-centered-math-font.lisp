;;; check-drawing-centered-math-font.lisp --- 图独占一段要居中，图里的字能指定数学字体
;;;
;;;   sbcl --non-interactive --load dev/probes/check-drawing-centered-math-font.lisp
;;;
;;; 用户 2026-12-17 报：「mnd.eikon 里面的图应该可以用数学字体，另外图应该居中」。
;;;
;;; 判据（纯类型层，确定性）：
;;;   A. 单独一段的 image 对象样式带 :align :center、:align-width = 版心宽。
;;;   B. 端到端排版：图片行盒 x ≈ (width - 行宽)/2 > 0；正文行 x = 0。
;;;   C. text 的 :font-family "math" 换成系统里装着的数学字体族名（不再是字面 "math"）。
;;;   D. 显式族名原样保留（不误伤）。
;;;
;;; 手动探针，不进 make test。
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(format t "~&@@@ 载入系统…~%")
(finish-output)
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t)
  (ql:quickload "eikonal.eikon" :silent t)
  (ql:quickload "eikonal.image" :silent t))
(format t "~&@@@ 系统载入完成~%")
(finish-output)

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defun probe-split-paragraphs (nodes)
  "按 :LINE-BREAK 分段，和排版引擎的 %PARAGRAPHS 同规矩。"
  (let ((paragraphs '())
        (current '()))
    (dolist (node nodes)
      (if (eq (eikonal.document:node-kind node) :line-break)
          (when current
            (push (nreverse current) paragraphs)
            (setf current '()))
          (push node current)))
    (when current (push (nreverse current) paragraphs))
    (nreverse paragraphs)))

(defmethod eikonal.typesetting.clim:inline-object-typeset-box
    ((object eikonal.image:image-object) &key &allow-other-keys)
  "探针里给图片对象一个固定内禀盒（真机上尺寸来自 CLIM 度量），纯排版层
  才好算图所在行的居中位置。"
  (declare (ignore object))
  (eikonal.typesetting::make-box :width 200 :height 80 :depth 0))

(defun probe-node-line (nodes lines node)
  (let ((index (position node nodes)))
    (and (integerp index)
         (find-if (lambda (line)
                    (let ((first (ignore-errors
                                   (eikonal.typesetting::line-box-node-first line)))
                          (last (ignore-errors
                                  (eikonal.typesetting::line-box-node-last line))))
                      (and (integerp first) (integerp last)
                           (<= first index last))))
                  lines))))

(defun probe-drawing-centered ()
  (let* ((mode (eikonal.editor.api:find-mode-for-pathname
                #p"probe-drawing.eikon"))
         (source (format nil "(PREAMBLE :VERSION 1 :REQUIRES (\"eikonal.image\") :TITLE ~s)~%(DOCUMENT \"Intro line\" :LINE (image ~s) :LINE \"Tail line\")"
                         "Probe"
                         "(drawing :width 200 :height 80 (rect :x 0 :y 0 :width 10 :height 10))"))
         (document (eikonal.mode:mode-parse-document mode source
                                                     :path #p"probe-drawing.eikon"))
         (nodes (eikonal.document:document-nodes document))
         (paragraphs (probe-split-paragraphs nodes))
         (image-node (find-if (lambda (node)
                                (and (eq (eikonal.document:node-kind node)
                                         :inline-object)
                                     (typep (eikonal.document:node-object node)
                                            'eikonal.image:image-object)))
                              nodes))
         (image-paragraph (and image-node
                               (find-if (lambda (paragraph)
                                          (member image-node paragraph))
                                        paragraphs)))
         (intro (find-if (lambda (paragraph)
                           (some (lambda (node)
                                   (let ((text (ignore-errors
                                                 (eikonal.document:node-text node))))
                                     (and (stringp text)
                                          (search "Intro" text))))
                                 paragraph))
                         paragraphs)))
    (check "图节点解析成 image-object 且单独一段"
           (and image-node image-paragraph (= (length image-paragraph) 1))
           (format nil "image=~a paragraph-nodes=~a"
                   (and image-node (type-of (eikonal.document:node-object image-node)))
                   (length image-paragraph)))
    (when image-paragraph
      (let ((style (eikonal.editor.surface::document-surface-default-paragraph-style
                    image-paragraph 400))
            (intro-style (and intro
                              (eikonal.editor.surface::document-surface-default-paragraph-style
                               intro 400))))
        (check "图段样式居中"
               (and (eq (getf style :align) :center)
                    (eql (getf style :align-width) 400))
               (format nil "style=~s" style))
        (check "正文段样式不居中"
               (null (getf intro-style :align))
               (format nil "intro-style=~s" intro-style))))
    (let* ((layout (eikonal.typesetting:typeset-document
                    document (eikonal.typesetting::make-fixed-metrics)
                    :width 400
                    :paragraph-style
                    #'eikonal.editor.surface::document-surface-default-paragraph-style))
           (lines (eikonal.typesetting::layout-lines layout))
           (image-line (and image-node (probe-node-line nodes lines image-node)))
           (intro-line (and intro (probe-node-line nodes lines (first intro)))))
      (let* ((x (and image-line (eikonal.typesetting::box-x image-line)))
             (w (and image-line (eikonal.typesetting::box-width image-line)))
             (expected (and w (/ (- 400 w) 2)))
             (intro-x (and intro-line (eikonal.typesetting::box-x intro-line))))
        (check "图行盒水平居中"
               (and (numberp x) (numberp w) (> x 0) (<= (abs (- x expected)) 1))
               (format nil "x=~a width=~a expected=~a" x w expected))
        (check "正文行盒仍左对齐"
               (and (numberp intro-x) (<= (abs intro-x) 1))
               (format nil "intro-x=~a" intro-x))))))

(defun probe-file-bytes (path)
  (with-open-file (in path :element-type '(unsigned-byte 8))
    (let ((bytes (make-array (file-length in) :element-type '(unsigned-byte 8))))
      (read-sequence bytes in)
      bytes)))

(defun probe-rasterized-drawing (source)
  "把绘图 DSL 栅格化成 PNG 字节（走 rsvg-convert，和屏幕同一条路）。"
  (let* ((svg (eikonal.image:drawing->svg source))
         (png (merge-pathnames
               (format nil "eikonal-probe-~d-~d.png"
                       (get-universal-time) (random 1000000))
               (uiop:temporary-directory))))
    (unwind-protect
         (progn
           (eikonal.image::svg-source->png svg png :width 160)
           (probe-file-bytes png))
      (ignore-errors (delete-file png)))))

(defun probe-math-font ()
  (let* ((drawing "(drawing :width 100 :height 40 (text :x 10 :y 30 :text \"t₁\" :font-size 20 :font-family \"math\"))")
         (resolved (eikonal.image::drawing-math-font-family))
         (svg (eikonal.image:drawing->svg drawing))
         (explicit (eikonal.image:drawing->svg
                    "(drawing :width 100 :height 40 (text :x 10 :y 30 :text \"t₁\" :font-size 20 :font-family \"DejaVu Serif\"))"))
         (fonts (eikonal.image::svg-math-fonts-directory))
         (config (eikonal.image::svg-fontconfig-file))
         (match (and config
                     (handler-case
                         (uiop:run-program
                          '("fc-match" "-f" "%{file}" "Latin Modern Math")
                          :output :string :error-output nil
                          :environment (list (format nil "FONTCONFIG_FILE=~a" config)))
                       (error () nil)))))
    (check "eikonal 自带数学字体目录存在"
           (and fonts (probe-file (merge-pathnames "latinmodern-math.otf" fonts)))
           (format nil "fonts=~a" fonts))
    (check "font-family \"math\" 解析成文档数学字体 Latin Modern Math"
           (equal resolved "Latin Modern Math")
           (format nil "resolved=~s" resolved))
    (check "SVG 里写的是 Latin Modern Math"
           (and (search "font-family=\"Latin Modern Math\"" svg)
                (null (search "font-family=\"math\"" svg)))
           "font-family=\"Latin Modern Math\"")
    (check "数学模式下字母写成数学斜体（𝑡₁），下标保持"
           (and (search (format nil ">~a~a</text>" (code-char #x1D461) (code-char #x2081)) svg)
                (null (search ">t₁</text>" svg)))
           (format nil "italic-t=~a" (and (search (string (code-char #x1D461)) svg) t)))
    (check "fontconfig 配置把 Latin Modern Math 指到自带 OTF"
           (and (stringp match) (search "latinmodern-math.otf" match))
           (format nil "match=~s" match))
    (check "显式族名原样保留"
           (and (search "font-family=\"DejaVu Serif\"" explicit) t)
           "DejaVu Serif")
    (let* ((math-png (probe-rasterized-drawing drawing))
           (latin-png (probe-rasterized-drawing
                       "(drawing :width 100 :height 40 (text :x 10 :y 30 :text \"𝑡₁\" :font-size 20 :font-family \"Latin Modern Math\"))"))
           (upright-png (probe-rasterized-drawing
                         "(drawing :width 100 :height 40 (text :x 10 :y 30 :text \"t₁\" :font-size 20 :font-family \"Latin Modern Math\"))"))
           (bogus-png (probe-rasterized-drawing
                       "(drawing :width 100 :height 40 (text :x 10 :y 30 :text \"t₁\" :font-size 20 :font-family \"NoSuchFontFamilyZZ\"))")))
      (check "栅格化后 math 与显式 Latin Modern Math 一致"
             (and math-png latin-png (equalp math-png latin-png))
             (format nil "bytes=~a/~a" (length math-png) (length latin-png)))
      (check "栅格化后 math 是斜体（不等于直立 t₁）"
             (and math-png upright-png (not (equalp math-png upright-png)))
             (format nil "italic=~a upright=~a" (length math-png) (length upright-png)))
      (check "栅格化后 math 不是回退字体（与未知族名不同）"
             (and math-png bogus-png (not (equalp math-png bogus-png)))
             (format nil "math=~a bogus=~a" (length math-png) (length bogus-png))))))

(handler-case (probe-drawing-centered)
  (error (condition)
    (check "图居中探针无错误" nil (princ-to-string condition))))
(handler-case (probe-math-font)
  (error (condition)
    (check "数学字体探针无错误" nil (princ-to-string condition))))

(format t "~&@@@ 图居中 + 数学字体探针：检查数 = ~d，失败数 = ~d~%"
        *checks* *failures*)
(format t "~&@@@ ~:[DRAWING-CENTERED-MATH-FONT-FAILED~;DRAWING-CENTERED-MATH-FONT-OK~]~%"
        (zerop *failures*))
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
