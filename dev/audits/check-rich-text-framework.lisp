;;; 审计 13：框架本身是否够用、是否与具体实现解耦。
;;;
;;; 不碰公式、不碰任何具体标记语言，只验证：
;;;   * 只加载核心时，typesetting / second-climacs-math 都不在镜像里；
;;;   * 在核心之外（CL-USER 里）新定义一个行内对象类，只实现三个导出的泛型，
;;;     就能被布局度量、命中、绘制；
;;;   * decorations 的公开 API 在核心之外可用（加/查/变更通知/随编辑移动）。
;;;
;;;   sbcl --non-interactive --load check-rich-text-framework.lisp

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
 `(:source-registry
   (:tree ,*workspace*)
   :inherit-configuration))

;;; 只加载核心：不加载扩展入口，因此没有公式、没有 typesetting
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "second-climacs-clim" :silent t)
  (ql:quickload "mcclim-raster-image" :silent t))

(defparameter *failures* 0)

(defun check (label ok &optional detail)
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok label detail)
  (unless ok (incf *failures*)))

;;; ---------------------------------------------------------------------------
;;; 1. 核心与具体实现解耦
;;; ---------------------------------------------------------------------------

(defun system-loaded-p (name)
  (let ((system (asdf:find-system name nil)))
    (and system (asdf:component-loaded-p system))))

(check "核心不加载 typesetting"
       (not (system-loaded-p "typesetting"))
       (format nil "typesetting 已加载 = ~a" (system-loaded-p "typesetting")))
(check "核心不加载 second-climacs-math"
       (not (system-loaded-p "second-climacs-math"))
       (format nil "second-climacs-math 已加载 = ~a"
               (system-loaded-p "second-climacs-math")))
(check "核心镜像里没有 second-climacs-math 包"
       (null (find-package "SECOND-CLIMACS-MATH"))
       (format nil "~s" (find-package "SECOND-CLIMACS-MATH")))

;;; 扩展入口默认只带语言支持：公式这种"想要才要"的显示扩展不在列表里
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "second-climacs-extensions" :silent t))
(check "扩展入口默认加载了语言支持"
       (system-loaded-p "second-climacs-clim-common-lisp-view")
       (format nil "common-lisp-view 已加载 = ~a"
               (system-loaded-p "second-climacs-clim-common-lisp-view")))
(check "扩展入口默认不加载 second-climacs-math"
       (not (system-loaded-p "second-climacs-math"))
       (format nil "second-climacs-math 已加载 = ~a"
               (system-loaded-p "second-climacs-math")))
(check "显式加载才进来的公式扩展仍然可以单独加载"
       (progn (handler-bind ((warning #'muffle-warning))
                (asdf:load-system "second-climacs-math"))
              (and (system-loaded-p "second-climacs-math")
                   (not (null (find-package "SECOND-CLIMACS-MATH")))))
       (format nil "second-climacs-math 已加载 = ~a"
               (system-loaded-p "second-climacs-math")))

;;; ---------------------------------------------------------------------------
;;; 2. 在核心之外定义一个新的行内对象类型（只用导出的三个泛型）
;;; ---------------------------------------------------------------------------

(defclass test-inline-object ()
  ((width :initarg :width :reader test-object-width)
   (height :initarg :height :reader test-object-height)))

(defmethod second-climacs-clim-base:inline-object-p ((object test-inline-object)) t)

(defmethod second-climacs-clim-base:inline-object-metrics
    ((object test-inline-object) stream)
  (declare (ignore stream))
  (values (test-object-width object) (test-object-height object) 0))

(defmethod second-climacs-clim-base:draw-inline-object
    ((object test-inline-object) stream x y ascent)
  (declare (ignore ascent))
  (clim:draw-rectangle* stream x (- y (test-object-height object))
                        (+ x (test-object-width object)) y
                        :filled t :ink clim:+blue+))

(defun make-buffer ()
  "\"ab\" + 自定对象 + \"cd\""
  (let* ((buffer (second-climacs-base:make-empty-standard-buffer))
         (cursor (text.editing:point buffer)))
    (with-input-from-string (stream "ab")
      (second-climacs-base:fill-buffer-from-stream cursor stream))
    (cluffer:insert-item cursor (make-instance 'test-inline-object
                                               :width 40 :height 24))
    (with-input-from-string (stream "cd")
      (second-climacs-base:fill-buffer-from-stream cursor stream))
    buffer))

(defun make-view (stream buffer)
  (let* ((syntax-view (make-instance 'second-climacs-syntax-fundamental:view
                                     :buffer buffer))
         (clim-view (second-climacs-clim-base:make-climacs-clim-view syntax-view))
         (record (second-climacs-clim-base:output-history clim-view)))
    (reinitialize-instance record :stream stream)
    (setf (clim:stream-default-view stream) clim-view)
    (second-climacs-base:update-view-from-analyzer syntax-view record)
    clim-view))

(defun blue-p (pixel)
  (and (> (ldb (byte 8 24) pixel) 128)
       (< (ldb (byte 8 16) pixel) 120)
       (< (ldb (byte 8 8) pixel) 120)
       (> (ldb (byte 8 0) pixel) 150)))

(defun count-blue (image)
  (let ((array (climi::pattern-array image))
        (width (climi::pattern-width image))
        (height (climi::pattern-height image))
        (count 0))
    (dotimes (y height)
      (dotimes (x width)
        (when (blue-p (aref array y x)) (incf count))))
    count))

(defparameter *result* (make-hash-table))

(mcclim-raster-image:with-output-to-rgba-pattern (stream :width 400 :height 200)
  (let* ((buffer (make-buffer))
         (view (make-view stream buffer))
         (record (second-climacs-clim-base:output-history view))
         (contents (second-climacs-clim-view-fundamental::contents-of-line record 0))
         (layout (second-climacs-clim-view-fundamental::line-layout-for
                  record stream 0 contents)))
    (setf (gethash :segments *result*)
          (mapcar (lambda (segment)
                    (list (second-climacs-clim-view-fundamental::segment-kind segment)
                          (second-climacs-clim-view-fundamental::segment-start segment)
                          (second-climacs-clim-view-fundamental::segment-end segment)
                          (round (second-climacs-clim-view-fundamental::segment-width
                                  segment))))
                  (second-climacs-clim-view-fundamental::line-layout-segments layout))
          (gethash :line-height *result*)
          (second-climacs-clim-base:view-line-height view 0)
          (gethash :text-height *result*)
          (clim:text-style-height (clim:medium-text-style stream) stream)
          ;; 命中：对象在 x=16..56，左半取 26、右半取 46
          (gethash :hit-left *result*)
          (multiple-value-list
           (second-climacs-clim-base:view-position-at-pixel view 26 3))
          (gethash :hit-right *result*)
          (multiple-value-list
           (second-climacs-clim-base:view-position-at-pixel view 46 3)))
    ;; 画出来，数蓝色像素（自定对象的矩形）
    (setf (gethash :blue *result*)
          (count-blue
           (mcclim-raster-image:with-output-to-rgba-pattern
               (canvas :width 400 :height 200)
             (setf (clim:stream-default-view canvas) view)
             (second-climacs-clim-view-fundamental::draw-line
              canvas record contents 0))))))

;;; ---------------------------------------------------------------------------
;;; 3. decorations 的公开 API 在核心之外可用
;;; ---------------------------------------------------------------------------

(defparameter *decorations* (make-hash-table))

(let ((buffer (second-climacs-base:make-empty-standard-buffer)))
  (with-input-from-string (stream "abcdef")
    (second-climacs-base:fill-buffer-from-stream
     (text.editing:point buffer) stream))
  (second-climacs-base:add-decoration buffer 0 1 0 4 '(:ink :red))
  (setf (gethash :at-2 *result*)
        (second-climacs-base:decoration-attributes-at
         (second-climacs-base:line-decoration-list buffer 0) 0 2)
        (gethash :at-5 *result*)
        (second-climacs-base:decoration-attributes-at
         (second-climacs-base:line-decoration-list buffer 0) 0 5))
  (setf (gethash :changed-line *result*)
        (second-climacs-base:consume-decoration-change buffer))
  (second-climacs-base:adjust-decorations-for-insertion buffer 0 2 1)
  (setf (gethash :after-insert *result*)
        (let ((decoration (first (second-climacs-base:buffer-decorations buffer))))
          (list (second-climacs-base:decoration-start-column decoration)
                (second-climacs-base:decoration-end-column decoration))))
  (second-climacs-base:clear-decorations buffer)
  (setf (gethash :after-clear *result*)
        (second-climacs-base:buffer-decorations buffer)))

(format t "~&@@@ 自定对象的 segments = ~s~%" (gethash :segments *result*))
(format t "~&@@@ 行高 = ~a（纯文本 ~a），蓝色像素 = ~a~%"
        (gethash :line-height *result*) (gethash :text-height *result*)
        (gethash :blue *result*))
(format t "~&@@@ 命中：左半 = ~s，右半 = ~s~%"
        (gethash :hit-left *result*) (gethash :hit-right *result*))
(format t "~&@@@ 属性：列 2 = ~s，列 5 = ~s；插入后 span = ~s；clear 后 = ~s~%"
        (gethash :at-2 *result*) (gethash :at-5 *result*)
        (gethash :after-insert *result*) (gethash :after-clear *result*))

(check "自定对象被当成一个 item 的 :object 段"
       (equal (mapcar #'first (gethash :segments *result*))
              '(:text :object :text))
       (format nil "~s" (gethash :segments *result*)))
(check "自定对象的宽度就是它自报的宽度"
       (equal (fourth (second (gethash :segments *result*))) 40)
       (format nil "~s" (gethash :segments *result*)))
(check "行高被自定对象撑起来"
       (> (gethash :line-height *result*) (gethash :text-height *result*))
       (format nil "~a > ~a" (gethash :line-height *result*)
               (gethash :text-height *result*)))
(check "命中自定对象左半 -> 对象所在列"
       (and (equal (first (gethash :hit-left *result*)) 0)
            (equal (second (gethash :hit-left *result*)) 2))
       (format nil "~s" (gethash :hit-left *result*)))
(check "命中自定对象右半 -> 对象之后"
       (and (equal (first (gethash :hit-right *result*)) 0)
            (equal (second (gethash :hit-right *result*)) 3))
       (format nil "~s" (gethash :hit-right *result*)))
(check "自定对象真的被画出来了（蓝色矩形）"
       (>= (gethash :blue *result*) 500)
       (format nil "~a 个蓝像素" (gethash :blue *result*)))
(check "decoration 在区间内生效、区间外不生效"
       (and (equal (gethash :at-2 *result*) '(:ink :red))
            (null (gethash :at-5 *result*)))
       (format nil "列2=~s 列5=~s" (gethash :at-2 *result*)
               (gethash :at-5 *result*)))
(check "变更通知报出受影响的行"
       (eql (gethash :changed-line *result*) 0)
       (format nil "~s" (gethash :changed-line *result*)))
(check "插入时 span 跟着长（列 2 处插入 -> [1,5)）"
       (equal (gethash :after-insert *result*) '(1 5))
       (format nil "~s" (gethash :after-insert *result*)))
(check "clear-decorations 清空"
       (null (gethash :after-clear *result*))
       (format nil "~s" (gethash :after-clear *result*)))

(format t "~&@@@ 失败数 = ~a~%@@@ DONE~%" *failures*)
(finish-output)
