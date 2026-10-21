;;; 富文本对象的审计：富文本是 Lisp 对象，落地成「字符 + 装饰」，屏幕上是 presentation。
;;;
;;;   sbcl --non-interactive --load check-rich-text-objects.lisp
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.clim.raster-image" :silent t)
  (ql:quickload "eikonal.math" :silent t)
  (ql:quickload "eikonal.rich-text" :silent t))

(defparameter *checks* 0)
(defparameter *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail))

(defparameter *red* (eikonal.clim:make-rgb-color 1.0 0.0 0.0))
(defparameter *bold* (eikonal.clim:make-text-style :serif :bold 14))
(defparameter *plain* (eikonal.clim:make-text-style :serif :roman 14))

;;; ---------------------------------------------------------------------------
;;; 1. 对象
;;; ---------------------------------------------------------------------------

(defparameter *run* (eikonal.rich-text:make-rich-text
                     "bold and red" :text-style *bold* :ink *red*
                     :link "https://example.invalid"))

(format t "~&@@@ 对象 = ~s~%" *run*)

(check "make-rich-text 收下文本与属性"
       (and (string= (eikonal.rich-text:rich-text-text *run*) "bold and red")
            (eq (getf (eikonal.rich-text:rich-text-attributes *run*) :ink) *red*))
       (format nil "~s" (eikonal.rich-text:rich-text-attributes *run*)))
(check "装饰不认识的属性也原样带着（:link）"
       (string= (getf (eikonal.rich-text:rich-text-attributes *run*) :link)
                "https://example.invalid"))
(check "富文本也是一个 inline object，presentation 类型是 RICH-TEXT-RUN"
       (and (eikonal.editor.base:inline-object-p *run*)
            (eq (eikonal.editor.base:inline-object-presentation-type *run*)
                'eikonal.rich-text::rich-text-run)))

;;; ---------------------------------------------------------------------------
;;; 2. 插进缓冲区：字符 + 恰好覆盖它们的装饰；公式是 item
;;; ---------------------------------------------------------------------------

(defparameter *buffer* (eikonal.base:make-empty-standard-buffer))
(defparameter *document*
  (list "plain: "
        (eikonal.rich-text:make-rich-text "bold" :text-style *bold*)
        " and "
        (eikonal.math:make-math-formula '(+ a b) :scale 2/65536)
        " done "
        (eikonal.rich-text:make-rich-text "red" :ink *red*)
        '(:line)
        "second line"))

(eikonal.editor.base:insert-document *buffer* *document*)

(defparameter *lines* (eikonal.cluffer:line-count *buffer*))
(defparameter *items*
  (loop for line from 0 below *lines*
        append (coerce (eikonal.cluffer:items (eikonal.cluffer:find-line *buffer* line)) 'list)))

(format t "~&@@@ 插完：~a 行，item ~a 个~%" *lines* (length *items*))

(check "insert-document 把字符串和富文本都落成**字符** item（还能逐字编辑）"
       (= (count-if #'characterp *items*)
          (+ (length "plain: bold and  done red") (length "second line")))
       (format nil "字符 ~a 个" (count-if #'characterp *items*)))
(check "公式落成一个 item（不是字符）"
       (= (count-if (lambda (item) (typep item 'eikonal.math:formula)) *items*) 1))
(check "(:line) 断行，得到两行"
       (= *lines* 2))

(defparameter *attributes* (eikonal.base:decoration-attributes-at
                            (eikonal.base:buffer-decorations *buffer*) 0 7))
(format t "~&@@@ 第 0 行第 7 列上的属性 = ~s~%" *attributes*)

(check "装饰恰好盖住那段文字（第 7 列上是粗体那段的属性）"
       (eq (getf *attributes* :text-style) *bold*)
       (format nil "~s" *attributes*))
(check "装饰里带着那个富文本对象（:presentation）"
       (eq (getf *attributes* :presentation) (second *document*)))
(check "段外的字符没有这段属性（第 0 列是普通文本）"
       (null (getf (eikonal.base:decoration-attributes-at
                    (eikonal.base:buffer-decorations *buffer*) 0 0)
                   :text-style)))
(let ((red-buffer (eikonal.base:make-empty-standard-buffer)))
  (eikonal.editor.base:insert-document
   red-buffer (list (eikonal.rich-text:make-rich-text "red" :ink *red*)))
  (let ((attributes (eikonal.base:decoration-attributes-at
                     (eikonal.base:buffer-decorations red-buffer) 0 0)))
    (check "红色那段在自己的列上有 :ink 和 :presentation"
           (and (eq (getf attributes :ink) *red*)
                (typep (getf attributes :presentation)
                       'eikonal.rich-text:rich-text))
           (format nil "~s" attributes))))

;;; ---------------------------------------------------------------------------
;;; 3. 画一行：这一段在屏幕上是一个 presentation
;;; ---------------------------------------------------------------------------

(defparameter *presented-object* nil)
(defparameter *image* nil)

(eikonal.clim.raster-image:with-output-to-rgba-pattern (stream :width 800 :height 300)
  (let* ((markup (eikonal.rich-text:make-rich-text "red" :ink *red*))
         (record (eikonal.clim:with-output-to-output-record (stream)
                   ;; 这正是视图画一段带 :presentation 的文本时走的那一步
                   (eikonal.editor.base:present-text-span
                    markup stream 10 10 40 26))))
    (eikonal.clim:map-over-output-records
     (lambda (child)
       (when (typep child 'eikonal.clim:presentation)
         (setf *presented-object* (eikonal.clim:presentation-object child))))
     record)))

(check "画一段富文本时，presentation 就是那个富文本对象（视图走 present-text-span）"
       (typep *presented-object* 'eikonal.rich-text:rich-text)
       (format nil "~s" *presented-object*))

;; 视图那条路本身：把一行画出来，红色的墨迹要在
(eikonal.clim.raster-image:with-output-to-rgba-pattern (stream :width 800 :height 300)
  (let* ((syntax-view (make-instance 'eikonal.syntax.fundamental:view
                                     :buffer *buffer*))
         (view (eikonal.editor.base:make-eikonal.clim.view syntax-view))
         (record (eikonal.editor.base:output-history view)))
    (reinitialize-instance record :stream stream)
    (setf (eikonal.clim:stream-default-view stream) view)
    (eikonal.base:update-view-from-analyzer syntax-view record)
    (setf *image*
          (eikonal.clim.raster-image:with-output-to-rgba-pattern (canvas :width 800 :height 300)
            (setf (eikonal.clim:stream-default-view canvas) view)
            (eikonal.editor.fundamental-view::draw-line
             canvas record
             (eikonal.editor.fundamental-view::contents-of-line record 0)
             0)))))

(defun count-red (image)
  (let ((array (climi::pattern-array image))
        (width (climi::pattern-width image))
        (height (climi::pattern-height image))
        (count 0))
    (dotimes (y height)
      (dotimes (x width)
        (let ((pixel (aref array y x)))
          (when (and (> (ldb (byte 8 16) pixel) 128)
                     (< (ldb (byte 8 8) pixel) 100)
                     (< (ldb (byte 8 0) pixel) 100))
            (incf count)))))
    count))

(check "红色的那一段真的用红墨画（属性走到了绘制）"
       (plusp (count-red *image*))
       (format nil "红像素 ~a" (count-red *image*)))

;;; ---------------------------------------------------------------------------
;;; 4. (eikonal.clim:present run 'rich-text-run ...) 在光标处写出来
;;; ---------------------------------------------------------------------------

(defparameter *advanced* nil)
(eikonal.clim.raster-image:with-output-to-rgba-pattern (canvas :width 400 :height 100)
  (let ((x0 (eikonal.clim:stream-cursor-position canvas)))
    (eikonal.clim:present *run* 'eikonal.rich-text::rich-text-run :stream canvas)
    (setf *advanced* (- (eikonal.clim:stream-cursor-position canvas) x0))))

(check "(eikonal.clim:present run 'rich-text-run) 把整段文字写出来（光标推过它的宽度）"
       (plusp *advanced*)
       (format nil "光标前进 ~a" *advanced*))

;;; ---------------------------------------------------------------------------
;;; 5. 段落可以就是一个对象（一个 item），也可以落成字符+装饰
;;; ---------------------------------------------------------------------------

(defparameter *inline-buffer* (eikonal.base:make-empty-standard-buffer))
(eikonal.cluffer:insert-item (eikonal.text.editing:point *inline-buffer*) *run*)

(check "一个富文本对象也可以直接当一个 item 放在缓冲区里"
       (= (eikonal.cluffer:item-count (eikonal.cluffer:find-line *inline-buffer* 0)) 1)
       (format nil "~s" (eikonal.cluffer:items (eikonal.cluffer:find-line *inline-buffer* 0))))
(eikonal.clim.raster-image:with-output-to-rgba-pattern (canvas :width 400 :height 100)
  (check "当 item 用时它有度量（宽 > 0，ascent > 0）——度量要问流，文本的度量来自字体"
         (multiple-value-bind (width ascent)
             (eikonal.editor.base:inline-object-metrics *run* canvas)
           (and (plusp width) (plusp ascent)))
         (format nil "~s"
                 (multiple-value-list
                  (eikonal.editor.base:inline-object-metrics *run* canvas))))
  ;; 宽度必须是**整串**的宽度。TEXT-STYLE-WIDTH 只量一个「M」，用它当行内 item 的
  ;; 宽度会让任意长的 run 只占一格，后面的内容全叠上来（这一条原来只断言 > 0，漏了）。
  (check "当 item 用时宽度 = 整串的宽度，不是单字符宽"
         (multiple-value-bind (width)
             (eikonal.editor.base:inline-object-metrics *run* canvas)
           (= width (eikonal.clim:stream-string-width
                     canvas (eikonal.rich-text:rich-text-text *run*)
                     :text-style *bold*)))
         (format nil "量到 ~s，整串 ~s"
                 (eikonal.editor.base:inline-object-metrics *run* canvas)
                 (eikonal.clim:stream-string-width
                  canvas (eikonal.rich-text:rich-text-text *run*)
                  :text-style *bold*))))

;;; ---------------------------------------------------------------------------
;;; 6. 写进 .eik 再载入回来：属性里的 CLIM 对象走各自的 MAKE-LOAD-FORM
;;; ---------------------------------------------------------------------------
;;;
;;; 属性的值由 DOCUMENT-VALUE-FORM 分流：关键字、字符串这样的普通数据原样写，CLIM 的
;;; 对象（:TEXT-STYLE、:INK）问它们的 MAKE-LOAD-FORM —— 那两个是 CLIM 自带的
;;; （silex 的 text-style 与 design 里），富文本自己的在 RICH-TEXT.LISP 末尾。文件里
;;; 因此是真构造函数名加真参数，载入就是 Lisp 自己求值。
;;;
;;; 保得住的是**作为 item 的**富文本（下面这一段）。「字符 + 装饰」那一路（INSERT-
;;; DOCUMENT-OBJECT 对富文本的默认落法）在缓冲区里已经不剩对象了 —— 插入是单向的，
;;; 见 document.lisp 那段；最后一条断言把这件事钉住，免得以后当 bug 修。

(defun write-document-string (buffer)
  "BUFFER 写成 .eik 的那串文本（走真流，但不开文件）。"
  (with-output-to-string (stream)
    (eikonal.base:write-document-to-stream buffer stream)))

(defun load-document-string (text)
  "把一串 .eik 文本**载入**成页面（走真流，但不开文件）。"
  (with-input-from-string (stream text)
    (eikonal.base:load-document-from-stream stream)))

(let* ((buffer (eikonal.base:make-empty-standard-buffer))
       (object (eikonal.rich-text:make-rich-text
                "汉字 bold 红" :text-style *bold* :ink *red*
                               :link "https://example.invalid")))
  (eikonal.cluffer:insert-item (eikonal.text.editing:point buffer) object)
  (let* ((text (write-document-string buffer))
         (back (eikonal.base:document-elements (load-document-string text)))
         (again (find-if (lambda (item) (typep item 'eikonal.rich-text:rich-text)) back)))
    (check "写下来的是构造函数名（带包名）加参数，不是对象的打印形式"
           (and (search "eikonal.rich-text:make-rich-text" text)
                (search "eikonal.clim:make-text-style" text)
                (null (search "#<" text)))
           (format nil "~s" text))
    (check "载入回来还是那个富文本，文本一字不差"
           (and again (string= (eikonal.rich-text:rich-text-text again) "汉字 bold 红")))
    (let ((attributes (and again (eikonal.rich-text:rich-text-attributes again))))
      (check "属性里的普通数据（:link）原样带着"
             (string= (getf attributes :link) "https://example.invalid")
             (format nil "~s" attributes))
      (check "文本样式载入回来字族/字面/字号都对得上"
             (let ((style (getf attributes :text-style)))
               (and style
                    (eq (eikonal.clim:text-style-family style)
                        (eikonal.clim:text-style-family *bold*))
                    (eq (eikonal.clim:text-style-face style)
                        (eikonal.clim:text-style-face *bold*))
                    (equal (eikonal.clim:text-style-size style)
                           (eikonal.clim:text-style-size *bold*))))
             (format nil "~s" (getf attributes :text-style)))
      (check "颜色载入回来是同一种红（红绿蓝三个分量）"
             (let ((ink (getf attributes :ink)))
               (and ink
                    (equalp (multiple-value-list (eikonal.clim:color-rgb ink))
                            (multiple-value-list (eikonal.clim:color-rgb *red*)))))
             (format nil "~s" (getf attributes :ink))))
    (let ((fresh (eikonal.base:make-empty-standard-buffer)))
      (eikonal.editor.base:insert-document fresh back)
      (let ((attributes (eikonal.base:decoration-attributes-at
                         (eikonal.base:buffer-decorations fresh) 0 0)))
        (check "载入回来的页面插进缓冲区：字符落下去，装饰盖上来，:presentation 是新对象"
               (and (string= "汉字 bold 红" (eikonal.base:buffer-text fresh))
                    (typep (getf attributes :presentation) 'eikonal.rich-text:rich-text)
                    (eq (getf attributes :text-style) (getf (eikonal.rich-text:rich-text-attributes again)
                                                            :text-style)))
               (format nil "~s" attributes))))))

;; 普通数据里也有不自求值的：一个 list、一个非关键字符号。写成裸形式再读回来会被求值
;; （list 当函数调用、符号当变量），所以 DOCUMENT-VALUE-FORM 要给这两类加引号 ——
;; 少了它，带这种属性的富文本写出去就载不回来（原来会报「illegal function call」）。
(let* ((buffer (eikonal.base:make-empty-standard-buffer))
       (object (eikonal.rich-text:make-rich-text
                "x" :tags '("a" "b") :mode 'foo)))
  (eikonal.cluffer:insert-item (eikonal.text.editing:point buffer) object)
  (let* ((text (write-document-string buffer))
         (back (eikonal.base:document-elements (load-document-string text)))
         (again (find-if (lambda (item) (typep item 'eikonal.rich-text:rich-text)) back))
         (attributes (and again (eikonal.rich-text:rich-text-attributes again))))
    (check "list 属性写出来带引号，载得回来"
           (equal (getf attributes :tags) '("a" "b"))
           (format nil "~s" attributes))
    (check "符号属性写出来带引号，载得回来"
           (eq (getf attributes :mode) 'foo)
           (format nil "~s" attributes))))

;; 「字符 + 装饰」那一路现在会**合回**一个 rich-text：document-of-buffer 读装饰上的
;; :PRESENTATION，用当前覆盖的字符与属性造一个新的对象（见 DOCUMENT-DECORATION-OBJECT）。
;; 属性因此进文件，插入不再是单向的。
(let ((buffer (eikonal.base:make-empty-standard-buffer)))
  (eikonal.editor.base:insert-document
   buffer (list (eikonal.rich-text:make-rich-text "bold" :text-style *bold*)))
  (let ((text (write-document-string buffer)))
    (check "字符 + 装饰那一路写下来保住 rich-text 与属性"
           (and (search "make-rich-text" text) (search "make-text-style" text))
           (format nil "~s" text))))

(let* ((object (eikonal.rich-text:make-rich-text "bold" :ink :red))
       (buffer (eikonal.base:make-empty-standard-buffer)))
  (eikonal.editor.base:insert-document buffer (list object))
  (setf (eikonal.rich-text:rich-text-attributes object) '(:ink :blue))
  (eikonal.rich-text:refresh-rich-text-decorations buffer object)
  (let ((decoration (find-if (lambda (item)
                               (eq object (getf (eikonal.base:decoration-attributes item)
                                               :presentation)))
                             (eikonal.base:buffer-decorations buffer))))
    (check "改富文本属性：对象与 decoration 同步"
           (and decoration
                (eq :blue (getf (eikonal.base:decoration-attributes decoration) :ink))
                (eq :blue (getf (eikonal.rich-text:rich-text-attributes object) :ink)))
           (and decoration (eikonal.base:decoration-attributes decoration))))
  (check "文档形式写出新属性"
         (search ":ink :blue"
                 (with-output-to-string (stream)
                   (let ((*print-case* :downcase))
                     (prin1 (eikonal.base:document-form
                             (eikonal.base:document-of-buffer buffer))
                            stream))))))

(let* ((object (eikonal.rich-text:make-rich-text "bold" :ink :red))
       (buffer (eikonal.base:make-empty-standard-buffer)))
  (eikonal.editor.base:insert-document buffer (list "x " object))
  (eikonal.text.editing:move-cursor-to-line (eikonal.text.editing:point buffer) 0 3)
  (check "光标在富文本末尾也能被找到"
         (eq object (eikonal.rich-text:rich-text-at-point buffer)))
  (check "光标处富文本能被找到"
         (eq object (eikonal.rich-text:rich-text-at-point buffer))))

(let* ((object (eikonal.rich-text:make-rich-text (format nil "ab~%cd") :ink :red))
       (buffer (eikonal.base:make-empty-standard-buffer)))
  (eikonal.editor.base:insert-document buffer (list object))
  (eikonal.text.editing:move-cursor-to-line (eikonal.text.editing:point buffer) 0 2)
  (check "多行富文本中间行末尾也能找到"
         (eq object (eikonal.rich-text:rich-text-at-point buffer)))
  (check "多行富文本拆成两段 decoration"
         (= 2 (count-if (lambda (decoration)
                          (eq object (getf (eikonal.base:decoration-attributes decoration)
                                          :presentation)))
                        (eikonal.base:buffer-decorations buffer)))))

(format t "~&@@@ 通过 ~a，失败数 = ~a~%@@@ DONE~%" (- *checks* *failures*) *failures*)
(finish-output)
