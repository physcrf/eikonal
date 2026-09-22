;;; 审计 12：软换行 —— 一行比窗格宽时折成多个显示行。
;;;
;;; 验证：
;;;   * 长行被折成多行，每行不超过窗格宽度；
;;;   * 折行落在空白处（不把词切开），单个比整行还宽的 item 独占一行；
;;;   * 行高 = 各显示行高度之和，bounding 宽度不超过窗格宽度；
;;;   * 光标：第二行里的列，caret 的 y 在第一行下面、x 是它在自己行内的位置；
;;;   * 命中测试：给 y 能找到正确的显示行/列；
;;;   * 真的画出来：第二行的 y 区间里有墨迹。
;;;
;;;   sbcl --non-interactive --load check-soft-wrap.lisp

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

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.clim" :silent t)
  (ql:quickload "eikonal.mcclim.raster.image" :silent t))

(defparameter *failures* 0)

(defun check (label ok &optional detail)
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok label detail)
  (unless ok (incf *failures*)))

(defparameter *wrap-width* 100)

(defun make-buffer (text &optional object-at)
  (let* ((buffer (second-climacs-base:make-empty-standard-buffer))
         (cursor (text.editing:point buffer)))
    (with-input-from-string (stream text)
      (second-climacs-base:fill-buffer-from-stream cursor stream))
    (when object-at
      (setf (cluffer:cursor-position cursor) object-at)
      (cluffer:insert-item cursor
                           (second-climacs-clim-base:make-box-object
                            :name "wide" :width 150 :height 20 :ascent 20)))
    buffer))

(defun make-view (stream buffer)
  (let* ((syntax-view (make-instance 'second-climacs-syntax-fundamental:view
                                     :buffer buffer))
         (clim-view (second-climacs-clim-base:make-climacs-clim-view syntax-view))
         (record (second-climacs-clim-base:output-history clim-view)))
    (reinitialize-instance record :stream stream)
    (setf (clim:stream-default-view stream) clim-view)
    ;; 真实编辑器在 UPDATE-VIEW 里从 pane 视口设这个值；测试里显式给。
    (setf (second-climacs-clim-base:view-wrap-width clim-view) *wrap-width*)
    (second-climacs-base:update-view-from-analyzer syntax-view record)
    clim-view))

(defun layout-of (view)
  (let* ((record (second-climacs-clim-base:output-history view))
         (stream (second-climacs-clim-base:view-stream view)))
    (second-climacs-clim-view-fundamental::line-layout-for
     record stream 0
     (second-climacs-clim-view-fundamental::contents-of-line record 0))))

(defun ranges (layout)
  (mapcar (lambda (row)
            (cons (second-climacs-clim-view-fundamental::row-start row)
                  (second-climacs-clim-view-fundamental::row-end row)))
          (second-climacs-clim-view-fundamental::line-layout-rows layout)))

(defun row-strings (layout contents)
  (mapcar (lambda (row)
            (with-output-to-string (out)
              (dolist (segment
                       (second-climacs-clim-view-fundamental::row-segments row))
                (unless (eq (second-climacs-clim-view-fundamental::segment-kind
                             segment)
                            :object)
                  (write-string
                   (second-climacs-clim-view-fundamental::segment-string segment)
                   out)))))
          (second-climacs-clim-view-fundamental::line-layout-rows layout)))

(defun row-row-widths (layout)
  (mapcar #'second-climacs-clim-view-fundamental::row-width
          (second-climacs-clim-view-fundamental::line-layout-rows layout)))

(defun dark-p (pixel)
  (and (> (ldb (byte 8 24) pixel) 128)
       (< (ldb (byte 8 16) pixel) 128)
       (< (ldb (byte 8 8) pixel) 128)
       (< (ldb (byte 8 0) pixel) 128)))

(defun count-dark-in-band (image y1 y2)
  (let ((array (climi::pattern-array image))
        (width (climi::pattern-width image))
        (height (climi::pattern-height image))
        (count 0))
    (dotimes (y height)
      (when (<= y1 y y2)
        (dotimes (x width)
          (when (dark-p (aref array y x)) (incf count)))))
    count))

(defparameter *result* (make-hash-table))

(mcclim-raster-image:with-output-to-rgba-pattern
    (stream :width *wrap-width* :height 300)
  (setf (gethash :text-height *result*)
        (clim:text-style-height (clim:medium-text-style stream) stream))
  ;; A. 20 个字符：折成两行
  (let* ((buffer (make-buffer "aaaaaaaaaaaaaaaaaaaa"))
         (view (make-view stream buffer))
         (layout (layout-of view))
         (contents (second-climacs-clim-view-fundamental::contents-of-line
                    (second-climacs-clim-base:output-history view) 0)))
    (setf (gethash :a-ranges *result*) (ranges layout)
          (gethash :a-widths *result*) (row-row-widths layout)
          (gethash :a-height *result*)
          (second-climacs-clim-base:view-line-height view 0)
          (gethash :a-layout-width *result*)
          (second-climacs-clim-base:view-layout-width view))
    ;; 光标：列 15 在第二行
    (setf (gethash :a-caret *result*)
          (multiple-value-list
           (second-climacs-clim-base:view-position-pixels view 0 15)))
    ;; 命中：第二行中间（y = 第一行高 + 一半）
    (let ((y (+ (second-climacs-clim-view-fundamental::row-ascent
                 (first (second-climacs-clim-view-fundamental::line-layout-rows
                         layout)))
                (/ (second-climacs-clim-view-fundamental::row-ascent
                    (second (second-climacs-clim-view-fundamental::line-layout-rows
                             layout)))
                   2))))
      (setf (gethash :a-hit *result*)
            (multiple-value-list
             (second-climacs-clim-base:view-position-at-pixel
              view (+ 24 2) y))))
    ;; 画出来：第二行的 y 区间里有墨迹
    (let* ((image (mcclim-raster-image:with-output-to-rgba-pattern
                      (canvas :width *wrap-width* :height 300)
                    (setf (clim:stream-default-view canvas) view)
                    (second-climacs-clim-view-fundamental::draw-line
                     canvas (second-climacs-clim-base:output-history view)
                     contents 0)))
           (rows (second-climacs-clim-view-fundamental::line-layout-rows layout))
           (row1-top (second-climacs-clim-view-fundamental::row-ascent
                      (first rows))))
      (setf (gethash :a-ink-row0 *result*)
            (count-dark-in-band image 0 (1- (ceiling row1-top)))
            (gethash :a-ink-row1 *result*)
            (count-dark-in-band image (ceiling row1-top) 300))))

  ;; B. 空白处折行，不切词
  (let* ((buffer (make-buffer "aaaa bbbb cccc dddd"))
         (view (make-view stream buffer))
         (layout (layout-of view))
         (contents (second-climacs-clim-view-fundamental::contents-of-line
                    (second-climacs-clim-base:output-history view) 0)))
    (setf (gethash :b-ranges *result*) (ranges layout)
          (gethash :b-strings *result*) (row-strings layout contents)))

  ;; C. 放得下就不折
  (let* ((buffer (make-buffer "abc"))
         (view (make-view stream buffer)))
    (setf (gethash :c-ranges *result*) (ranges (layout-of view))))

  ;; D. 比整行还宽的 item 独占一行
  (let* ((buffer (make-buffer "abc" 1))
         (view (make-view stream buffer))
         (layout (layout-of view)))
    (setf (gethash :d-ranges *result*) (ranges layout))))

(let ((a-ranges (gethash :a-ranges *result*))
      (b-ranges (gethash :b-ranges *result*))
      (d-ranges (gethash :d-ranges *result*))
      (text-height (gethash :text-height *result*)))
  (format t "~&@@@ A 行范围 = ~s，各行宽 = ~s~%" a-ranges
          (gethash :a-widths *result*))
  (format t "~&@@@ A 行高 = ~a（单行 ~a），layout 宽 = ~a~%"
          (gethash :a-height *result*) text-height
          (gethash :a-layout-width *result*))
  (format t "~&@@@ A 列 15 的 caret = ~s（x y ascent descent）~%"
          (gethash :a-caret *result*))
  (format t "~&@@@ A 命中第二行 = ~s~%" (gethash :a-hit *result*))
  (format t "~&@@@ A 墨迹：第一行 = ~a，第二行 = ~a~%"
          (gethash :a-ink-row0 *result*) (gethash :a-ink-row1 *result*))
  (format t "~&@@@ B 行范围 = ~s，各行文本 = ~s~%" b-ranges
          (gethash :b-strings *result*))
  (format t "~&@@@ C 行范围 = ~s~%@@@ D 行范围 = ~s~%"
          (gethash :c-ranges *result*) d-ranges)

  (check "长行折成两行" (equal a-ranges '((0 . 12) (12 . 20)))
         (format nil "~s" a-ranges))
  (check "每行宽度不超过窗格宽度"
         (every (lambda (width) (<= width *wrap-width*))
                (gethash :a-widths *result*))
         (format nil "~s ≤ ~a" (gethash :a-widths *result*) *wrap-width*))
  (check "layout 宽度也不超过窗格宽度"
         (<= (gethash :a-layout-width *result*) *wrap-width*)
         (format nil "~a ≤ ~a" (gethash :a-layout-width *result*)
                 *wrap-width*))
  (check "行高 = 两倍单行高"
         (< (abs (- (gethash :a-height *result*) (* 2 text-height))) 0.01)
         (format nil "~a vs ~a" (gethash :a-height *result*)
                 (* 2 text-height)))
  (check "第二行的 caret 在第一行下面"
         (plusp (second (gethash :a-caret *result*)))
         (format nil "~s" (gethash :a-caret *result*)))
  (check "第二行的 caret x 是行内位置（列 15 = 第 3 个字符 × 8）"
         (< (abs (- (first (gethash :a-caret *result*)) 24)) 1)
         (format nil "~s" (gethash :a-caret *result*)))
  (check "命中第二行得到行内列"
         (and (equal (first (gethash :a-hit *result*)) 0)
              (<= 12 (second (gethash :a-hit *result*)) 20))
         (format nil "~s" (gethash :a-hit *result*)))
  (check "两行都画出了墨迹"
         (and (plusp (gethash :a-ink-row0 *result*))
              (plusp (gethash :a-ink-row1 *result*)))
         (format nil "行0 ~a，行1 ~a" (gethash :a-ink-row0 *result*)
                 (gethash :a-ink-row1 *result*)))
  (check "在空白处折行（第一行以空格结尾）"
         (equal (first (gethash :b-strings *result*)) "aaaa bbbb cccc ")
         (format nil "~s" (gethash :b-strings *result*)))
  (check "第二行是完整的词（没有被切开）"
         (equal (second (gethash :b-strings *result*)) "dddd")
         (format nil "~s" (gethash :b-strings *result*)))
  (check "放得下就不折" (equal (gethash :c-ranges *result*) '((0 . 3)))
         (format nil "~s" (gethash :c-ranges *result*)))
  (check "超宽的 item 独占一行" (member '(1 . 2) d-ranges :test #'equal)
         (format nil "~s" d-ranges)))

(format t "~&@@@ 失败数 = ~a~%@@@ DONE~%" *failures*)
(finish-output)
