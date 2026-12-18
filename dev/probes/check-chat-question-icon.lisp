;;; check-chat-question-icon.lisp --- 询问用户那行的问号图标：圈里的 `?` 不许顶到圆圈（用户 2026-12-17）。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-chat-question-icon.lisp
;;;
;;; 报告：「对话区询问用户时候的图标是一个圈里面带个问号，里面的问号大了点，
;;; 抵着圆圈上面了」。问号是 CHAT-DRAW-CATEGORY-ICON 的 :QUESTION 分支画的：外圆
;;; （中心 8,8、半径 7.6/16）加一个 `?` 字形。这里把图标光栅化到 200×200 位图，
;;; 按像素量字形墨迹在外圆内缘上下各留多少空地、是不是居中：
;;;
;;;   1. 字形墨迹存在（中心那块真有墨）；
;;;   2. 字形顶上、底下离内圆都 ≥ 2px（不许抵着 / 压着圆）；
;;;   3. 上下留白差 ≤ 2px（圈里居中，不再偏上）。
(cl:in-package #:cl-user)

(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor.api" :silent t)
  (ql:quickload "eikonal.clim.raster-image" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail))

(defun question-icon-ink (x0 y0)
  "在 (X0, Y0) 画一个 :QUESTION 图标，返回白底上所有墨迹像素 (x y)。"
  (let* ((canvas 200)
         (image
           (eikonal.clim.raster-image:with-output-to-rgba-pattern
               (stream :width canvas :height canvas)
             (eikonal.clim:draw-rectangle* stream 0 0 (1- canvas) (1- canvas)
                                           :filled t
                                           :ink (eikonal.clim:make-rgb-color 1 1 1))
             (eikonal.clim:with-drawing-options
                 (stream :ink (eikonal.clim:make-rgb-color 0 0 0))
               (eikonal.editor.chat::chat-draw-category-icon
                stream :question x0 y0))))
         (array (climi::pattern-array image))
         (ink '()))
    (dotimes (y canvas)
      (dotimes (x canvas)
        (unless (= (logand (aref array y x) #xffffff) #xffffff)
          (push (cons x y) ink))))
    (nreverse ink)))

(defun ink-components (ink)
  "把墨迹像素按 8 邻域分成连通块（外圆是一块，`?` 的钩弧/点各自是一块）。"
  (let ((remaining (make-hash-table :test 'equal))
        (components '()))
    (dolist (p ink) (setf (gethash p remaining) t))
    (loop while (> (hash-table-count remaining) 0)
          do (let* ((seed (loop for k being the hash-keys of remaining return k))
                    (queue (list seed))
                    (component '()))
               (remhash seed remaining)
               (loop while queue
                     do (let ((p (pop queue)))
                          (push p component)
                          (loop for dx from -1 to 1
                                do (loop for dy from -1 to 1
                                         do (let ((q (cons (+ (car p) dx)
                                                           (+ (cdr p) dy))))
                                              (when (gethash q remaining)
                                                (remhash q remaining)
                                                (push q queue)))))))
               (push component components)))
    components))

(let* ((x0 60) (y0 60)
       (s eikonal.editor.chat::+chat-icon-box+))
  (let* ((ink (question-icon-ink x0 y0))
         (components (ink-components ink))
         ;; 最大的连通块是外圆；其余是圈里的 `?`（钩弧 + 实心点）
         (ring (reduce (lambda (a b) (if (> (length a) (length b)) a b))
                       components))
         (glyph (apply #'append
                       (remove ring components :test (lambda (a b) (eq a b)))))
         (cx (+ x0 (* s 0.5)))
         (cy (+ y0 (* s 0.5)))
         ;; 外圆线宽 1.35/16，中心线半径 7.6/16 → 内缘半径 6.925/16
         (inner-r (* s (/ (- 7.6 (/ 1.35 2)) 16)))
         (inner-top (- cy inner-r))
         (inner-bottom (+ cy inner-r)))
    (check "外圆、钩弧、点各是一块（3 个连通块，互不粘连）"
           (and (>= (length ring) (* 4 s))
                (= (length components) 3))
           (format nil "圆环墨点 ~d，连通块 ~d 个"
                   (length ring) (length components)))
    (check "圈里有问号字形（不是空圈）"
           (>= (length glyph) 10)
           (format nil "字形墨点 ~d，内圆半径 ~,1f" (length glyph) inner-r))
    (when (>= (length glyph) 10)
      (let* ((top (reduce #'min glyph :key #'cdr))
             (bottom (reduce #'max glyph :key #'cdr))
             (left (reduce #'min glyph :key #'car))
             (right (reduce #'max glyph :key #'car))
             (top-gap (- top inner-top))
             (bottom-gap (- inner-bottom bottom)))
        (format t "~&@@@ 量得 字形 bbox x ~d..~d y ~d..~d 内圆 y ~,1f..~,1f 上留白 ~,1f 下留白 ~,1f~%"
                left right top bottom inner-top inner-bottom top-gap bottom-gap)
        (check "问号顶上离内圆 ≥ 2px（不再抵着圆圈上面）"
               (>= top-gap 2.0)
               (format nil "上留白 ~,1f px" top-gap))
        (check "问号底下离内圆 ≥ 2px"
               (>= bottom-gap 2.0)
               (format nil "下留白 ~,1f px" bottom-gap))
        (check "问号在圈里上下居中（上下留白差 ≤ 2px）"
               (<= (abs (- top-gap bottom-gap)) 2.0)
               (format nil "上 ~,1f / 下 ~,1f" top-gap bottom-gap))
        ;; 用户 2026-12-17：「现在提问前面图标里面的问号几乎看不见了」。上一版线稿
        ;; 钩弧半径只有 1.75×1.6 网格，18px 方框上整枚 `?` 只有 38 个墨点、宽 5px，
        ;; 灰墨一填就淡成一条弧。要求墨点 ≥ 50、宽 ≥ 7px（占内圆内径一半）。
        (check "问号墨迹够多（≥ 50 像素，不淡成一缕）"
               (>= (length glyph) 50)
               (format nil "字形墨点 ~d" (length glyph)))
        (check "问号横向够宽（≥ 7px，占内圆一半）"
               (>= (- right left) 7)
               (format nil "宽 ~d px" (- right left)))))))

(format t "~&@@@ 问号图标探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ QUESTION-ICON-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ QUESTION-ICON-FAILED~%") (uiop:quit 1)))
