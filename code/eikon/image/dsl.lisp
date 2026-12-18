;;;; DSL 代码绘图：数据解析 → 校验 → 编译 SVG。
;;;;
;;;; IMG-R4。DSL 是数据，不是 Lisp：READ-FROM-STRING 绑定 *READ-EVAL* NIL，只接受
;;;; 白名单形状与属性，限制尺寸/数量/长度；非法输入变成 IMAGE-OBJECT 的占位与失败
;;;; 原因，绝不执行任意代码。屏幕与导出都复用 SVG provider。
(cl:in-package #:eikonal.image)

(defpackage #:eikonal.image.dsl-reader
  (:use)
  (:documentation "只用来 READ DSL 的临时包；符号不落到 EIKONAL.IMAGE。"))

(defparameter +drawing-max-source-bytes+ (* 64 1024))
(defparameter +drawing-max-shapes+ 500)
(defparameter +drawing-max-depth+ 8)
(defparameter +drawing-max-points+ 1000)
(defparameter +drawing-max-path-length+ 20000)
(defparameter +drawing-max-text-length+ 2000)
(defparameter +drawing-default-width+ 400)
(defparameter +drawing-default-height+ 300)
(defparameter +drawing-max-dimension+ 100000)

(define-condition drawing-error (error)
  ((message :initarg :message :initform "" :reader drawing-error-message))
  (:report (lambda (condition stream)
             (format stream "绘图 DSL 错误：~a" (drawing-error-message condition)))))

(defparameter +drawing-shapes+
  '("drawing" "rect" "circle" "ellipse" "line" "polyline" "polygon"
    "path" "text" "group"))

(defparameter +common-shape-attributes+
  '(:fill :stroke :stroke-width :stroke-dasharray :opacity :transform))

(defparameter +shape-attribute-table+
  '(("rect" :x :y :width :height :rx :ry :fill :stroke :stroke-width :stroke-dasharray :opacity :transform)
    ("circle" :cx :cy :r :fill :stroke :stroke-width :stroke-dasharray :opacity :transform)
    ("ellipse" :cx :cy :rx :ry :fill :stroke :stroke-width :stroke-dasharray :opacity :transform)
    ("line" :x1 :y1 :x2 :y2 :stroke :stroke-width :stroke-dasharray :opacity :transform)
    ("polyline" :points :fill :stroke :stroke-width :stroke-dasharray :opacity :transform)
    ("polygon" :points :fill :stroke :stroke-width :stroke-dasharray :opacity :transform)
    ("path" :d :fill :stroke :stroke-width :stroke-dasharray :opacity :transform)
    ("text" :x :y :text :font-size :font-family :text-anchor :fill :stroke
     :stroke-width :opacity :transform)
    ("group" :transform)))

(defun %drawing-error (format-control &rest arguments)
  (error 'drawing-error :message (apply #'format nil format-control arguments)))

(defun %drawing-name (thing)
  (when (symbolp thing)
    (string-downcase (symbol-name thing))))

(defun %drawing-shape-p (thing)
  (and (consp thing)
       (member (%drawing-name (first thing)) +drawing-shapes+ :test #'string=)
       t))

(defun %drawing-attribute-names (name)
  (rest (assoc name +shape-attribute-table+ :test #'string=)))

(defun %drawing-finite-number-p (value)
  (and (realp value)
       (handler-case
           (<= (abs (coerce value 'double-float)) 1d6)
         (error () nil))))

(defun %drawing-check-number (value where)
  (unless (%drawing-finite-number-p value)
    (%drawing-error "~a 需要有限数字，得到 ~s" where value))
  value)

(defun %drawing-check-color (value where)
  (cond
    ((null value) nil)
    ;; 显式 :NONE 必须保留成 :NONE：NIL 表示“没写这个属性”，发射器会跳过；
    ;; 若把两者混为一谈，`:fill :none` 会被整条丢弃，SVG 默认填充黑色。
    ((eq value :none) :none)
    ((and (stringp value)
          (plusp (length value))
          (<= (length value) 64)
          (not (find-if (lambda (character)
                          (or (member character '(#\< #\> #\& #\" #\' #\Newline #\Return))
                              (< (char-code character) 32)))
                        value)))
     value)
    (t (%drawing-error "~a 需要颜色字符串或 :NONE，得到 ~s" where value))))

(defun %drawing-check-transform (value where)
  (when value
    (unless (and (stringp value)
                 (plusp (length value))
                 (<= (length value) 200)
                 (every (lambda (character)
                          (or (alphanumericp character)
                              (member character '(#\Space #\, #\. #\- #\+ #\( #\) #\% #\#))))
                        value))
      (%drawing-error "~a 的 transform 只允许平移/旋转/缩放等 SVG 变换文本" where)))
  value)

(defun %drawing-check-text (value where)
  (unless (and (stringp value)
               (<= (length value) +drawing-max-text-length+))
    (%drawing-error "~a 需要不超过 ~d 字符的字符串"
                    where +drawing-max-text-length+))
  value)

(defun %drawing-check-path (value where)
  (unless (and (stringp value)
               (plusp (length value))
               (<= (length value) +drawing-max-path-length+)
               (every (lambda (character)
                        (or (alphanumericp character)
                            (member character '(#\Space #\, #\. #\- #\+ #\e #\E
                                                #\# #\( #\) #\%))))
                      value))
    (%drawing-error "~a 的 path 数据不合法或过长" where))
  value)

(defun %drawing-parse-number-token (token)
  (handler-case
      (let ((*read-eval* nil))
        (multiple-value-bind (value position)
            (read-from-string token nil nil)
          (when (and (numberp value) (= position (length token)))
            value)))
    (error () nil)))

(defun %drawing-parse-points (value where)
  "POINTS 是数字列表或 \"x,y x,y ...\" 字符串；返回 number 列表。"
  (let ((numbers
          (cond
            ((stringp value)
             (let ((tokens '())
                   (start 0))
               (loop for index from 0 to (length value)
                     for character = (and (< index (length value))
                                          (char value index))
                     do (when (or (null character)
                                  (member character '(#\Space #\, #\Tab #\Newline #\Return)))
                          (let ((token (subseq value start index)))
                            (unless (string= token "")
                              (push (%drawing-parse-number-token token) tokens))
                            (setf start (1+ index)))))
               (nreverse tokens)))
            ((listp value) value)
            (t (%drawing-error "~a 需要点列表或坐标字符串" where)))))
    (when (or (null numbers)
              (some #'null numbers)
              (oddp (length numbers))
              (> (length numbers) +drawing-max-points+))
      (%drawing-error "~a 的点必须是偶数个且不超过 ~d 个坐标"
                      where +drawing-max-points+))
    (mapcar (lambda (number) (%drawing-check-number number where)) numbers)))

(defun %drawing-read-source (source)
  (unless (and (stringp source) (<= (length source) +drawing-max-source-bytes+))
    (%drawing-error "源码必须是不超过 ~d 字节的字符串"
                    +drawing-max-source-bytes+))
  (let ((*read-eval* nil)
        (*package* (find-package "EIKONAL.IMAGE.DSL-READER")))
    (handler-case
        (multiple-value-bind (form position)
            (read-from-string source nil :eof)
          (when (eq form :eof)
            (%drawing-error "源码为空"))
          (unless (loop for index from position below (length source)
                        always (member (char source index)
                                       '(#\Space #\Tab #\Newline #\Return)))
            (%drawing-error "源码在第一个 form 之后还有内容"))
          form)
      (drawing-error (condition) (error condition))
      (error (condition)
        (%drawing-error "读不出来：~a" condition)))))

(defun %drawing-attribute-value (key value where)
  (case key
    (:fill (%drawing-check-color value where))
    (:stroke (%drawing-check-color value where))
    (:stroke-width (%drawing-check-number value where))
    (:stroke-dasharray
     (unless (and (stringp value)
                  (plusp (length value))
                  (<= (length value) 64)
                  (every (lambda (character)
                           (or (digit-char-p character)
                               (member character '(#\Space #\, #\.))))
                         value))
       (%drawing-error "~a 的 stroke-dasharray 只能是非负数字、空格和逗号" where))
     value)
    (:opacity
     (let ((number (%drawing-check-number value where)))
       (unless (<= 0 number 1)
         (%drawing-error "~a 的 opacity 必须在 0–1" where))
       number))
    (:transform (%drawing-check-transform value where))
    (:font-size (%drawing-check-number value where))
    (:font-family
     (unless (and (stringp value) (<= (length value) 100))
       (%drawing-error "~a 的 font-family 不合法" where))
     value)
    (:text-anchor
     (unless (member value '("start" "middle" "end") :test #'string=)
       (%drawing-error "~a 的 text-anchor 只能是 start/middle/end" where))
     value)
    (:d (%drawing-check-path value where))
    (:points (%drawing-parse-points value where))
    (:text (%drawing-check-text value where))
    (t (%drawing-check-number value where))))

(defun %validate-shape (form depth)
  (unless (%drawing-shape-p form)
    (%drawing-error "不是白名单形状：~s" (and (consp form) (first form))))
  (when (> depth +drawing-max-depth+)
    (%drawing-error "嵌套超过 ~d 层" +drawing-max-depth+))
  (let* ((name (%drawing-name (first form)))
         (arguments (rest form))
         (allowed (%drawing-attribute-names name))
         (attributes '())
         (children '()))
    (loop while (and arguments (keywordp (first arguments)))
          do (unless (rest arguments)
               (%drawing-error "~a 的属性 ~s 缺值" name (first arguments)))
             (let ((key (pop arguments))
                   (value (pop arguments)))
               (unless (member key allowed :test #'eq)
                 (%drawing-error "~a 不接受属性 ~s" name key))
               (push key attributes)
               (push (%drawing-attribute-value key value
                                               (format nil "~a ~s" name key))
                     attributes)))
    (setf attributes (nreverse attributes))
    (when (and (string-equal name "text")
               (stringp (first arguments))
               (null (getf attributes :text)))
      (setf (getf attributes :text) (pop arguments)))
    (cond
      ((string-equal name "group")
       (when (> (length arguments) +drawing-max-shapes+)
         (%drawing-error "group 子形状超过 ~d 个" +drawing-max-shapes+))
       (dolist (child arguments)
         (push (%validate-shape child (1+ depth)) children))
       (setf children (nreverse children)))
      (t
       (when arguments
         (%drawing-error "~a 在属性之后还有多余参数：~s" name arguments))))
    ;; 必填尺寸/坐标。
    (dolist (required (case (intern (string-upcase name) :keyword)
                        (:rect '(:x :y :width :height))
                        (:circle '(:cx :cy :r))
                        (:ellipse '(:cx :cy :rx :ry))
                        (:line '(:x1 :y1 :x2 :y2))
                        ((:polyline :polygon) '(:points))
                        (:path '(:d))
                        (:text '(:x :y :text))
                        (t '())))
      (unless (getf attributes required)
        (%drawing-error "~a 缺少属性 ~s" name required)))
    (when (string-equal name "rect")
      (dolist (key '(:width :height))
        (when (<= (getf attributes key) 0)
          (%drawing-error "rect 的 ~s 必须是正数" key))))
    (when (string-equal name "circle")
      (when (<= (getf attributes :r) 0)
        (%drawing-error "circle 的半径必须是正数")))
    (when (string-equal name "ellipse")
      (dolist (key '(:rx :ry))
        (when (<= (getf attributes key) 0)
          (%drawing-error "ellipse 的 ~s 必须是正数" key))))
    (list :name name :attributes attributes :children children)))

(defun parse-drawing (source)
  "解析/校验 DSL 源码，返回 (:WIDTH W :HEIGHT H :BACKGROUND C :SHAPES (...))。"
  (let* ((form (%drawing-read-source source)))
    (unless (and (consp form) (string-equal (%drawing-name (first form)) "drawing"))
      (%drawing-error "顶层必须是 (drawing ...) 形式"))
    (let ((arguments (rest form))
          (width +drawing-default-width+)
          (height +drawing-default-height+)
          (background nil)
          (shapes '()))
      (loop while (and arguments (keywordp (first arguments)))
            do (unless (rest arguments)
                 (%drawing-error "drawing 的属性 ~s 缺值" (first arguments)))
               (let ((key (pop arguments))
                     (value (pop arguments)))
                 (case key
                   (:width (setf width (%drawing-check-number value "drawing width")))
                   (:height (setf height (%drawing-check-number value "drawing height")))
                   (:background (setf background (%drawing-check-color value "drawing background")))
                   (t (%drawing-error "drawing 不接受属性 ~s" key)))))
      (unless (and (plusp width) (plusp height)
                   (<= width +drawing-max-dimension+)
                   (<= height +drawing-max-dimension+))
        (%drawing-error "画布尺寸必须在 0–~d 像素之间" +drawing-max-dimension+))
      (when (> (length arguments) +drawing-max-shapes+)
        (%drawing-error "形状超过 ~d 个" +drawing-max-shapes+))
      (dolist (shape arguments)
        (push (%validate-shape shape 0) shapes))
      (list :width width :height height :background background
            :shapes (nreverse shapes)))))

(defun %xml-escape (string &key attribute)
  (with-output-to-string (out)
    (loop for character across string
          do (case character
               (#\& (write-string "&amp;" out))
               (#\< (write-string "&lt;" out))
               (#\> (write-string "&gt;" out))
               (#\" (if attribute (write-string "&quot;" out) (write-char character out)))
               (t (write-char character out))))))

(defun %drawing-svg-number (number)
  (let* ((text (format nil "~,4f" (coerce number 'double-float)))
         (trimmed (string-right-trim "0" text)))
    (if (char= (char trimmed (1- (length trimmed))) #\.)
        (subseq trimmed 0 (1- (length trimmed)))
        trimmed)))

(defun %svg-attribute-name (key)
  (string-downcase (symbol-name key)))

(defun %emit-svg-attributes (attributes stream &key skip)
  (loop for (key value) on attributes by #'cddr
        unless (eq key skip)
          do (unless (null value)
               (format stream " ~a=\"~a\"" (%svg-attribute-name key)
                       (cond
                         ((eq key :points)
                          (format nil "~{~a~^ ~}" (mapcar #'%drawing-svg-number value)))
                         ((numberp value) (%drawing-svg-number value))
                         ((eq value :none) "none")
                         (t (%xml-escape (princ-to-string value) :attribute t)))))))

(defparameter +drawing-math-font-families+
  '("Latin Modern Math" "STIX Two Math" "XITS Math" "TeX Gyre Pagella Math"
    "TeX Gyre Termes Math" "DejaVu Math TeX Gyre" "Asana Math" "MathJax_Math")
  "font-family 写 \"math\" 时按这个顺序挑系统里装着的数学字体（用户 2026-12-17：
  图里的字应该可以用数学字体）。文案里的数学字母用 Unicode 数学区字符
  （𝑡、𝐺、𝛾 …），普通 ASCII 在数学字体里是直立体。")

(defun drawing-math-font-family ()
  "图里 :font-family \"math\" 用的族名：优先 eikon 文档数学引擎自带的 Latin
  Modern Math（页面公式就是它画的），没带就退回系统里已装的数学字体，一个都没有
  给 NIL。结果缓存。"
  (when (eq *drawing-math-font-family* :unknown)
    (setf *drawing-math-font-family*
          (or (and (svg-math-fonts-directory) "Latin Modern Math")
              (handler-case
                  (let ((listing (uiop:run-program '("fc-list" ":" "family")
                                                   :output :string
                                                   :error-output nil
                                                   :ignore-error-status t)))
                    (or (loop for family in +drawing-math-font-families+
                              when (search family listing :test #'char-equal)
                                return family)
                        :none))
                (error () :none)))))
  (and (not (eq *drawing-math-font-family* :none)) *drawing-math-font-family*))

(defun %drawing-math-italic-char (char)
  "数学模式下单个字符：字母换成 Unicode 数学斜体（Latin Modern Math 的数学斜体字母，
  和 eikonal 文档公式里一样）；数字、下标等保持原样（数学里数字是直立体）。"
  (let ((code (char-code char)))
    (code-char
     (cond
       ((<= #x41 code #x5A) (+ #x1D434 (- code #x41)))
       ((<= #x61 code #x7A)
        (if (= code #x68) #x210E (+ #x1D44E (- code #x61))))
       ((<= #x3B1 code #x3C9) (+ #x1D6FC (- code #x3B1)))
       ((<= #x391 code #x3A1) (+ #x1D6E2 (- code #x391)))
       ((<= #x3A3 code #x3A9) (+ #x1D6F4 (- code #x3A3)))
       (t code)))))

(defun %drawing-math-italic-text (text)
  (map 'string #'%drawing-math-italic-char text))

(defun %drawing-resolve-attributes (name attributes)
  "text 的 font-family 写 \"math\" 时换成本机的数学字体族名，并把字母写成数学斜体
  （和文档公式一致）；别的族名原样放行。"
  (let ((family (getf attributes :font-family)))
    (if (and (string-equal name "text")
             (stringp family)
             (string-equal family "math"))
        (let ((resolved (drawing-math-font-family)))
          (if resolved
              (let ((copy (copy-list attributes)))
                (setf (getf copy :font-family) resolved)
                (let ((text (getf copy :text)))
                  (when (stringp text)
                    (setf (getf copy :text) (%drawing-math-italic-text text))))
                copy)
              attributes))
        attributes)))

(defun %emit-shape (shape stream)
  (let* ((name (getf shape :name))
         (attributes (%drawing-resolve-attributes
                      name (getf shape :attributes)))
         (children (getf shape :children)))
    (cond
      ((string-equal name "group")
       (format stream "<g")
       (%emit-svg-attributes attributes stream)
       (format stream ">")
       (dolist (child children)
         (%emit-shape child stream))
       (format stream "</g>"))
      (t
       (format stream "<~a" name)
       (%emit-svg-attributes attributes stream :skip :text)
       (if (string-equal name "text")
           (format stream ">~a</text>"
                   (%xml-escape (or (getf attributes :text) "")))
           (format stream "/>"))))))

(defun drawing->svg (source)
  "把 DSL 源码编译成 SVG 字符串；非法输入报 DRAWING-ERROR。"
  (let* ((drawing (parse-drawing source))
         (width (getf drawing :width))
         (height (getf drawing :height))
         (background (getf drawing :background)))
    (with-output-to-string (out)
      (format out "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"~a\" height=\"~a\" viewBox=\"0 0 ~a ~a\">"
              (%drawing-svg-number width) (%drawing-svg-number height)
              (%drawing-svg-number width) (%drawing-svg-number height))
      (when (and background (not (eq background :none)))
        (format out "<rect x=\"0\" y=\"0\" width=\"~a\" height=\"~a\" fill=\"~a\"/>"
                (%drawing-svg-number width) (%drawing-svg-number height)
                (%xml-escape background :attribute t)))
      (dolist (shape (getf drawing :shapes))
        (%emit-shape shape out))
      (format out "</svg>"))))

(defun drawing-source->svg (source)
  "IMAGE.LISP 的导出钩子：DSL 源码 → SVG 字符串。"
  (drawing->svg source))

;;; ---------------------------------------------------------------------------
;;; IMAGE-OBJECT 的 DSL provider
;;; ---------------------------------------------------------------------------

(defun drawing-object-intrinsic-size (object)
  (let ((drawing (parse-drawing (image-object-source object))))
    (values (getf drawing :width) (getf drawing :height))))

(defun drawing-object-pattern (object)
  (let* ((source (image-object-source object))
         (drawing (parse-drawing source))
         (natural-width (getf drawing :width))
         (natural-height (getf drawing :height)))
    (multiple-value-bind (target-width)
        (image-display-size-for
         natural-width natural-height
         (image-object-width object)
         (image-object-max-width object))
      ;; 代际进键：源码没变但渲染实现变了（例如 math 字体/发射器），旧键不可复用。
      (let ((key (list :dsl (%fnv1a-64-string source) target-width
                       *drawing-render-generation*)))
        (setf (%cache-key object) key)
        (or (cached-image-pattern-by-key key)
            (cache-image-pattern-by-key
             key
             (svg-pattern-from-string (drawing->svg source) target-width)))))))

(defun drawing-object-export-spec (object)
  (list :format :dsl
        :source (image-object-source object)
        :width (image-object-width object)
        :max-width (image-object-max-width object)
        :alt (image-object-alt object)))

(register-image-format-provider
 :dsl
 :name "dsl"
 :package "eikonal.image"
 :intrinsic-size #'drawing-object-intrinsic-size
 :render-screen #'drawing-object-pattern
 :export-spec #'drawing-object-export-spec)

(defun drawing-object-at-point (&optional (buffer (api:current-buffer)))
  "BUFFER 光标处的 DSL 绘图对象，或 NIL。"
  (let ((object (image-object-at-point buffer)))
    (and object
         (eq (image-object-format object) :dsl)
         object)))

(api:define-user-command (insert-drawing
                           :name "Insert a code drawing"
                           :command-table api:global-table) ()
  "读一段 DSL 源码，插到光标处；不 eval 源码。"
  (let* ((source (eikonal.clim:accept 'string :prompt "Drawing DSL" :default ""))
         (object (handler-case (make-drawing source)
                   (drawing-error (condition)
                     (eikonal.clim.esa.minibuffer:display-message
                      "~a" (drawing-error-message condition))
                     nil))))
    (if (null object)
        nil
        (progn
          (api:insert-document-object (api:current-buffer)
                                      (api:point (api:current-buffer))
                                      object)
          (api:refresh-current-pane eikonal.clim:*application-frame*)
          (eikonal.clim.esa.minibuffer:display-message "已插入绘图。")
          object))))

(api:define-user-command (edit-drawing-at-point
                           :name "Edit the code drawing at point"
                           :command-table api:global-table) ()
  "改光标处 DSL 绘图的源码；校验通过才替换，撤销进 document 事务。"
  (let ((object (drawing-object-at-point)))
    (if (null object)
        (progn
          (eikonal.clim.esa.minibuffer:display-message "光标处没有代码绘图。")
          nil)
        (let* ((before (image-object-source object))
               (new-source (eikonal.clim:accept
                            'string :prompt "Drawing DSL" :default before))
               (document (api:current-buffer)))
          (handler-case (parse-drawing new-source)
            (drawing-error (condition)
              (eikonal.clim.esa.minibuffer:display-message
               "~a" (drawing-error-message condition))
              (return-from edit-drawing-at-point nil)))
          (unless (string= before new-source)
            (setf (image-object-source object) new-source)
            (when document
              (api:note-document-object-edit
               document
               (lambda () (setf (image-object-source object) before))
               (lambda () (setf (image-object-source object) new-source))))
            (api:refresh-current-pane eikonal.clim:*application-frame*))
          object))))

(api:define-user-command (reload-drawing-at-point
                           :name "Reload the code drawing at point"
                           :command-table api:global-table) ()
  "清掉光标处代码绘图的解码/缓存并重画。"
  (let ((object (drawing-object-at-point)))
    (if (null object)
        (progn
          (eikonal.clim.esa.minibuffer:display-message "光标处没有代码绘图。")
          nil)
        (progn
          (refresh-image-object object)
          (api:refresh-current-pane eikonal.clim:*application-frame*)
          object))))

(api:define-user-command (reload-all-drawings
                           :name "Reload all code drawings"
                           :command-table api:global-table) ()
  "渲染代码/字体配置热更新后，清缓存并重画当前窗格里的所有代码绘图（不重启）。"
  (invalidate-drawing-render-cache)
  (api:refresh-current-pane eikonal.clim:*application-frame*)
  (eikonal.clim.esa.minibuffer:display-message "已重载代码绘图。")
  t)

(defun make-drawing (source &key width max-width alt)
  "用内置 DSL 源码 SOURCE 造一张绘图对象；不 eval 源码。

SOURCE 必须是 `(drawing ...)` 形式；屏幕/导出都编译成 SVG 后复用 SVG provider。"
  (parse-drawing source)
  (make-image source :format :dsl :width width :max-width max-width :alt alt))

(defun drawing (source &key width max-width alt)
  "MAKE-DRAWING 的短别名：`.eikon` 页面与文档里写 DSL 绘图用这个。

`MAKE-DRAWING` 仍是 Lisp 构造器，但不再是页面操作符：旧页面写 `make-drawing` 会得到占位，
读入时打一次退役告警；迁移脚本见 `tools/migrate-page-dialect.py`。
"
  (make-drawing source :width width :max-width max-width :alt alt))

(eikonal.page:define-page-operator 'drawing
                                   :provider :eikonal.image
                                   :documentation "用内置 DSL 造一张绘图对象。")
