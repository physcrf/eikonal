;;; check-outline-piece-cache.lisp --- 轮廓字形：render 流一次填多轮廓，其余流缓存分片。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-outline-piece-cache.lisp
;;;
;;; 2026-12-18：把 cmr/cmmi 普通字母改成 CM 轮廓后，公式重绘明显变慢。慢点有两个：
;;;   * 缓存 miss 时 REGION-XOR 建多轮廓区域（一次）；
;;;   * 每次绘制多轮廓字形都要 MAP-OVER-REGION-SET-REGIONS 拆成多边形片再画。
;;;
;;; render 后端现在经过一个正式的 CLIM 输出记录（OUTLINE-CONTOURS-OUTPUT-RECORD），
;;; 录制时记下整个轮廓列表，回放时用一次非零环绕填充。它仍然走调用方自己的 stream，
;;; 不绕开 recording/replay。不是 render 后端的流保留原来的 region 分片缓存。
;;;
;;; 本探针用 cmr 的 O（外轮廓 + 内孔）检查：
;;;   A. 非 render 路径的分片只构建一次，后续重复绘制复用同一个列表；
;;;   B. 内孔仍是白的；
;;;   C. 直接绘制与 recording stream 两条路都能画出来；
;;;   D. render 目标走多轮廓输出记录，不建 region/分片缓存。
(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.math" :silent t)
  (ql:quickload "eikonal.clim.raster-image" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail) ok)

(defun dark-at-p (pattern x y)
  (let ((pixel (aref (climi::pattern-array pattern) y x)))
    (and (< (ldb (byte 8 16) pixel) 128)
         (< (ldb (byte 8 8) pixel) 128)
         (< (ldb (byte 8 0) pixel) 128))))

(defun draw-o (recording-p)
  (let* ((cmr (aref (eikonal.math:cm-fonts) 0))
         (code (char-code #\O))
         (scale 1/8192))
    (eikonal.clim.extensions:with-output-to-drawing-stream
        (canvas :raster :pattern :width 100 :height 100 :recording-p recording-p)
      (eikonal.math::draw-glyph-outline canvas 20 80 cmr code scale))))

(let* ((cmr (aref (eikonal.math:cm-fonts) 0))
       (code (char-code #\O))
       (scale 1/8192))
  (multiple-value-bind (entry pixel-x pixel-y)
      (eikonal.math::outline-geometry cmr code scale)
    (let* ((name (first entry))
           (unit (/ (float (eikonal.math.typesetting:math-font-size cmr) 1.0d0) 1000.0d0))
           (px (* unit scale))
           (hole-x (round (+ 20 (* 388.5 px))))
           (stroke-x (round (+ 20 (* 108 px))))
           (y (round (- 80 (* 341.5 px))))
           (design (eikonal.math::outline-design-for name pixel-x pixel-y)))
      (check "cmr 的 O 是多轮廓字形"
             (and (> (length (eikonal.math::outline-design-polygons design)) 1)
                  (string= name "cm-cmr-O")))
      (let ((pieces (eikonal.math::outline-design-pieces design)))
        (check "多轮廓字形已拆成分片"
               (and pieces (eikonal.math::outline-design-pieces-computed-p design)))
        (eikonal.math::outline-design-pieces design)
        (check "第二次取分片复用同一列表"
               (eq pieces (eikonal.math::outline-design-pieces design))))
      (let ((pattern (draw-o nil)))
        (check "直接绘制：内孔仍是白的"
               (not (dark-at-p pattern hole-x y)))
        (check "直接绘制：左侧笔画已画实"
               (dark-at-p pattern stroke-x y)))
      (let ((pattern (draw-o t)))
        (check "recording stream 回放：内孔仍是白的"
               (not (dark-at-p pattern hole-x y)))
        (check "recording stream 回放：左侧笔画已画实"
               (dark-at-p pattern stroke-x y)))))

  ;; 换一个还没画过的字形：render stream 应当走整轮廓记录，不触发 fallback 分片。
  (let* ((cmr (aref (eikonal.math:cm-fonts) 0))
         (code (char-code #\B))
         (scale 1/8192))
    (multiple-value-bind (entry pixel-x pixel-y)
        (eikonal.math::outline-geometry cmr code scale)
      (let ((design (eikonal.math::outline-design-for
                     (first entry) pixel-x pixel-y)))
        (eikonal.clim.extensions:with-output-to-drawing-stream
            (canvas :raster :pattern :width 100 :height 100)
          (check "raster 绘制目标是 render 后端"
                 (eikonal.math::outline-render-target-p canvas))
          (eikonal.math::draw-glyph-outline canvas 20 80 cmr code scale))
        (check "render 目标不建 region/分片缓存"
               (and (not (eikonal.math::outline-design-region-computed-p design))
                    (not (eikonal.math::outline-design-pieces-computed-p design))))))))

(format t "~&@@@ ~d/~d checks passed~%" (- *checks* *failures*) *checks*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
