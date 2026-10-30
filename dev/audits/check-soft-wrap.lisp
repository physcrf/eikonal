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
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.clim.raster-image" :silent t))

(defparameter *failures* 0)

(defun check (label ok &optional detail)
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok label detail)
  (unless ok (incf *failures*)))

(defparameter *wrap-width* 100)

(defun make-buffer (text &optional object-at)
  (let* ((buffer (eikonal.base:make-empty-standard-buffer))
         (cursor (eikonal.text.editing:point buffer)))
    (with-input-from-string (stream text)
      (eikonal.base:fill-buffer-from-stream cursor stream))
    (when object-at
      (setf (eikonal.cluffer:cursor-position cursor) object-at)
      (eikonal.cluffer:insert-item cursor
                           (eikonal.editor.base:make-box-object
                            :name "wide" :width 150 :height 20 :ascent 20)))
    buffer))

(defun make-view (stream buffer)
  (let* ((syntax-view (make-instance 'eikonal.editor.base:line-cache-view
                                     :buffer buffer))
         (clim-view (eikonal.editor.base:make-eikonal.clim.view syntax-view))
         (record (eikonal.editor.base:output-history clim-view)))
    (reinitialize-instance record :stream stream)
    (setf (eikonal.clim:stream-default-view stream) clim-view)
    ;; 真实编辑器在 UPDATE-VIEW 里从 pane 视口设这个值；测试里显式给。
    (setf (eikonal.editor.base:view-wrap-width clim-view) *wrap-width*)
    (eikonal.base:update-view-from-analyzer syntax-view record)
    clim-view))

(defun layout-of (view)
  (let* ((record (eikonal.editor.base:output-history view))
         (stream (eikonal.editor.base:view-stream view)))
    (eikonal.editor.fundamental-view::line-layout-for
     record stream 0
     (eikonal.editor.fundamental-view::contents-of-line record 0))))

(defun ranges (layout)
  (mapcar (lambda (row)
            (cons (eikonal.editor.fundamental-view::row-start row)
                  (eikonal.editor.fundamental-view::row-end row)))
          (eikonal.editor.fundamental-view::line-layout-rows layout)))

(defun row-strings (layout contents)
  (mapcar (lambda (row)
            (with-output-to-string (out)
              (dolist (segment
                       (eikonal.editor.fundamental-view::row-segments row))
                (unless (eq (eikonal.editor.fundamental-view::segment-kind
                             segment)
                            :object)
                  (write-string
                   (eikonal.editor.fundamental-view::segment-string segment)
                   out)))))
          (eikonal.editor.fundamental-view::line-layout-rows layout)))

(defun row-row-widths (layout)
  (mapcar #'eikonal.editor.fundamental-view::row-width
          (eikonal.editor.fundamental-view::line-layout-rows layout)))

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

(eikonal.clim.raster-image:with-output-to-rgba-pattern
    (stream :width *wrap-width* :height 300)
  (setf (gethash :text-height *result*)
        (eikonal.clim:text-style-height (eikonal.clim:medium-text-style stream) stream))
  ;; A. 20 个字符：折成两行
  (let* ((buffer (make-buffer "aaaaaaaaaaaaaaaaaaaa"))
         (view (make-view stream buffer))
         (layout (layout-of view))
         (contents (eikonal.editor.fundamental-view::contents-of-line
                    (eikonal.editor.base:output-history view) 0)))
    (setf (gethash :a-ranges *result*) (ranges layout)
          (gethash :a-widths *result*) (row-row-widths layout)
          (gethash :a-height *result*)
          (eikonal.editor.base:view-line-height view 0)
          (gethash :a-layout-width *result*)
          (eikonal.editor.base:view-layout-width view))
    ;; 光标：列 15 在第二行
    (setf (gethash :a-caret *result*)
          (multiple-value-list
           (eikonal.editor.base:view-position-pixels view 0 15)))
    ;; 命中：第二行中间（y = 第一行高 + 一半）
    (let ((y (+ (eikonal.editor.fundamental-view::row-ascent
                 (first (eikonal.editor.fundamental-view::line-layout-rows
                         layout)))
                (/ (eikonal.editor.fundamental-view::row-ascent
                    (second (eikonal.editor.fundamental-view::line-layout-rows
                             layout)))
                   2))))
      (setf (gethash :a-hit *result*)
            (multiple-value-list
             (eikonal.editor.base:view-position-at-pixel
              ;; 24 是行内位置，加上 view 给每一行留的那圈内边距才是窗格坐标 ——
              ;; VIEW-POSITION-AT-PIXEL 收的是后者（见 view 的 LINE-INSET）。
              view (+ eikonal.editor.fundamental-view::*text-margin* 24 2) y))))
    ;; 画出来：第二行的 y 区间里有墨迹
    (let* ((image (eikonal.clim.raster-image:with-output-to-rgba-pattern
                      (canvas :width *wrap-width* :height 300)
                    (setf (eikonal.clim:stream-default-view canvas) view)
                    (eikonal.editor.fundamental-view::draw-line
                     canvas (eikonal.editor.base:output-history view)
                     contents 0)))
           (rows (eikonal.editor.fundamental-view::line-layout-rows layout))
           (row1-top (eikonal.editor.fundamental-view::row-ascent
                      (first rows))))
      (setf (gethash :a-ink-row0 *result*)
            (count-dark-in-band image 0 (1- (ceiling row1-top)))
            (gethash :a-ink-row1 *result*)
            (count-dark-in-band image (ceiling row1-top) 300))))

  ;; B. 空白处折行，不切词
  (let* ((buffer (make-buffer "aaaa bbbb cccc dddd"))
         (view (make-view stream buffer))
         (layout (layout-of view))
         (contents (eikonal.editor.fundamental-view::contents-of-line
                    (eikonal.editor.base:output-history view) 0)))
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
    (setf (gethash :d-ranges *result*) (ranges layout)))

  ;; E. 上下箭头按**显示行**走：折出来的第二行要能一步跨到、跨回，而且从一行的
  ;; 最后一个显示行再往下，落到的是下一**缓冲区行**（x 尽量保留，短行落到行尾）。
  (let* ((buffer (make-buffer (format nil "aaaaaaaaaaaaaaaaaaaa~%bbbb")))
         (view (make-view stream buffer)))
    (flet ((neighbor (line column direction)
             (multiple-value-list
              (eikonal.editor.base::display-row-neighbor
               view line column direction))))
      (setf (gethash :e-down-from-first *result*) (neighbor 0 0 :forward)
            (gethash :e-up-from-second  *result*) (neighbor 0 12 :backward)
            (gethash :e-down-in-row     *result*) (neighbor 0 5 :forward)
            (gethash :e-down-over-line  *result*) (neighbor 0 19 :forward)
            (gethash :e-up-at-top       *result*) (neighbor 0 0 :backward)
            (gethash :e-down-at-end     *result*)
            (neighbor 1 (eikonal.cluffer:item-count
                         (eikonal.cluffer:find-line buffer 1))
                      :forward)))))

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
  (format t "~&@@@ E 显示行上下：首行下移=~s 次行上移=~s 行内下移=~s 跨行下移=~s 顶上=~s 末尾=~s~%"
          (gethash :e-down-from-first *result*)
          (gethash :e-up-from-second *result*)
          (gethash :e-down-in-row *result*)
          (gethash :e-down-over-line *result*)
          (gethash :e-up-at-top *result*)
          (gethash :e-down-at-end *result*))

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
  ;; VIEW-POSITION-PIXELS 交出来的是窗格坐标：行内位置（列 15 = 第 3 个字符 × 8 = 24）
  ;; 还要加上 view 给每一行留的那圈内边距。
  (check "第二行的 caret x 是窗格坐标里的位置（行内 24 + 内边距）"
         (< (abs (- (first (gethash :a-caret *result*))
                    (+ eikonal.editor.fundamental-view::*text-margin* 24)))
            1)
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
         (format nil "~s" d-ranges))
  (check "下箭头：折行首行 → 第二显示行的同一列（列 12）"
         (equal (gethash :e-down-from-first *result*) '(0 12))
         (format nil "~s" (gethash :e-down-from-first *result*)))
  (check "上箭头：第二显示行 → 首行（列 0）"
         (equal (gethash :e-up-from-second *result*) '(0 0))
         (format nil "~s" (gethash :e-up-from-second *result*)))
  (check "下箭头在行内保留列（列 5 → 列 17）"
         (equal (gethash :e-down-in-row *result*) '(0 17))
         (format nil "~s" (gethash :e-down-in-row *result*)))
  (check "下箭头从最后一个显示行落到下一缓冲区行"
         (equal (gethash :e-down-over-line *result*) '(1 4))
         (format nil "~s" (gethash :e-down-over-line *result*)))
  (check "上箭头在缓冲区顶上不动"
         (equal (gethash :e-up-at-top *result*) '(0 0))
         (format nil "~s" (gethash :e-up-at-top *result*)))
  (check "下箭头在缓冲区末尾不动"
         (equal (gethash :e-down-at-end *result*) '(1 4))
         (format nil "~s" (gethash :e-down-at-end *result*))))

(format t "~&@@@ 失败数 = ~a~%@@@ DONE~%" *failures*)
(finish-output)
;; 有失败就非零退出：CHECK-ALL 只看退出码。
(uiop:quit (if (zerop *failures*) 0 1))
