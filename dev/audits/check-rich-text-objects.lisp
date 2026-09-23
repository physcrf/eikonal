;;; 富文本对象的审计：富文本是 Lisp 对象，落地成「字符 + 装饰」，屏幕上是 presentation。
;;;
;;;   sbcl --non-interactive --load check-rich-text-objects.lisp
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）
(load (merge-pathnames "setup.lisp"
                       (merge-pathnames ".quicklisp/"
                                        (user-homedir-pathname))))
(defparameter *workspace* #p"/home/crf/.quicklisp/local-projects/")
(defparameter *fasl* (merge-pathnames "_second-climacs-fasl/" *workspace*))
(setf asdf:*user-cache* (merge-pathnames "user-cache/" *fasl*))
(asdf:initialize-output-translations
 `(:output-translations
   (,(merge-pathnames "**/*.*" *workspace*)
    ,(merge-pathnames "**/*.*" *fasl*))
   :inherit-configuration))
(asdf:initialize-source-registry
 `(:source-registry (:tree ,*workspace*) :inherit-configuration))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.clim" :silent t)
  (ql:quickload "eikonal.mcclim.raster.image" :silent t)
  (ql:quickload "eikonal.math" :silent t)
  (ql:quickload "eikonal.rich.text" :silent t))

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

(defparameter *run* (eikonal.rich.text:make-rich-text
                     "bold and red" :text-style *bold* :ink *red*
                     :link "https://example.invalid"))

(format t "~&@@@ 对象 = ~s~%" *run*)

(check "make-rich-text 收下文本与属性"
       (and (string= (eikonal.rich.text:rich-text-text *run*) "bold and red")
            (eq (getf (eikonal.rich.text:rich-text-attributes *run*) :ink) *red*))
       (format nil "~s" (eikonal.rich.text:rich-text-attributes *run*)))
(check "装饰不认识的属性也原样带着（:link）"
       (string= (getf (eikonal.rich.text:rich-text-attributes *run*) :link)
                "https://example.invalid"))
(check "富文本也是一个 inline object，presentation 类型是 RICH-TEXT-RUN"
       (and (eikonal.clim.base:inline-object-p *run*)
            (eq (eikonal.clim.base:inline-object-presentation-type *run*)
                'eikonal.rich.text::rich-text-run)))

;;; ---------------------------------------------------------------------------
;;; 2. 插进缓冲区：字符 + 恰好覆盖它们的装饰；公式是 item
;;; ---------------------------------------------------------------------------

(defparameter *buffer* (eikonal.base:make-empty-standard-buffer))
(defparameter *document*
  (list "plain: "
        (eikonal.rich.text:make-rich-text "bold" :text-style *bold*)
        " and "
        (eikonal.math:make-math-formula '(+ a b) :scale 2/65536)
        " done "
        (eikonal.rich.text:make-rich-text "red" :ink *red*)
        '(:line)
        "second line"))

(eikonal.clim.base:insert-document *buffer* *document*)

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
  (eikonal.clim.base:insert-document
   red-buffer (list (eikonal.rich.text:make-rich-text "red" :ink *red*)))
  (let ((attributes (eikonal.base:decoration-attributes-at
                     (eikonal.base:buffer-decorations red-buffer) 0 0)))
    (check "红色那段在自己的列上有 :ink 和 :presentation"
           (and (eq (getf attributes :ink) *red*)
                (typep (getf attributes :presentation)
                       'eikonal.rich.text:rich-text))
           (format nil "~s" attributes))))

;;; ---------------------------------------------------------------------------
;;; 3. 画一行：这一段在屏幕上是一个 presentation
;;; ---------------------------------------------------------------------------

(defparameter *presented-object* nil)
(defparameter *image* nil)

(eikonal.mcclim.raster.image:with-output-to-rgba-pattern (stream :width 800 :height 300)
  (let* ((markup (eikonal.rich.text:make-rich-text "red" :ink *red*))
         (record (eikonal.clim:with-output-to-output-record (stream)
                   ;; 这正是视图画一段带 :presentation 的文本时走的那一步
                   (eikonal.clim.base:present-text-span
                    markup stream 10 10 40 26))))
    (eikonal.clim:map-over-output-records
     (lambda (child)
       (when (typep child 'eikonal.clim:presentation)
         (setf *presented-object* (eikonal.clim:presentation-object child))))
     record)))

(check "画一段富文本时，presentation 就是那个富文本对象（视图走 present-text-span）"
       (typep *presented-object* 'eikonal.rich.text:rich-text)
       (format nil "~s" *presented-object*))

;; 视图那条路本身：把一行画出来，红色的墨迹要在
(eikonal.mcclim.raster.image:with-output-to-rgba-pattern (stream :width 800 :height 300)
  (let* ((syntax-view (make-instance 'eikonal.syntax.fundamental:view
                                     :buffer *buffer*))
         (view (eikonal.clim.base:make-climacs-clim-view syntax-view))
         (record (eikonal.clim.base:output-history view)))
    (reinitialize-instance record :stream stream)
    (setf (eikonal.clim:stream-default-view stream) view)
    (eikonal.base:update-view-from-analyzer syntax-view record)
    (setf *image*
          (eikonal.mcclim.raster.image:with-output-to-rgba-pattern (canvas :width 800 :height 300)
            (setf (eikonal.clim:stream-default-view canvas) view)
            (eikonal.clim.view.fundamental::draw-line
             canvas record
             (eikonal.clim.view.fundamental::contents-of-line record 0)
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
(eikonal.mcclim.raster.image:with-output-to-rgba-pattern (canvas :width 400 :height 100)
  (let ((x0 (eikonal.clim:stream-cursor-position canvas)))
    (eikonal.clim:present *run* 'eikonal.rich.text::rich-text-run :stream canvas)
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
(eikonal.mcclim.raster.image:with-output-to-rgba-pattern (canvas :width 400 :height 100)
  (check "当 item 用时它有度量（宽 > 0，ascent > 0）——度量要问流，文本的度量来自字体"
         (multiple-value-bind (width ascent)
             (eikonal.clim.base:inline-object-metrics *run* canvas)
           (and (plusp width) (plusp ascent)))
         (format nil "~s"
                 (multiple-value-list
                  (eikonal.clim.base:inline-object-metrics *run* canvas)))))

(format t "~&@@@ 通过 ~a，失败数 = ~a~%@@@ DONE~%" (- *checks* *failures*) *failures*)
(finish-output)
