;;; 审计：像素基线（Q1-A7）。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load check-visual-baseline.lisp
;;;
;;;   第一次 / 改版式后重建基线：
;;;   VISUAL_UPDATE=1 sbcl --non-interactive --load check-visual-baseline.lisp
;;;
;;; 回答什么问题
;;; ------------
;;; 现有像素审计都是「重画前后差多少」（同一次运行内部比较），没有跨版本的
;;; golden 基线。这里把 5 个关键界面在 3 个主题 × 2 个字号（0.7 / 1.0 UI scale，
;;; 对应两档 DPI）下渲染成 PNG 基线，以后每次跑都逐像素比：同机同字体下差异
;;; 必须 ≤ 0.1%，否则就是「版式/颜色被改了却没意识到」。
;;;
;;; 基线在 `dev/snapshots/visual/`（**同机生成**，跨机器只报数不判红 —— 见下面
;;; VISUAL_CROSS_MACHINE 的说明）。文件名是 `<场景>-<主题>-<字号>.png`。
;;;
;;; 哪条断言曾在哪个 bug 上红过
;;; ----------------------------
;;;   * 「代码块有卡片底色、行内代码有 chip 底色」对应 2026-11-03 用户报的
;;;     「代码被切成两张空卡」——那类问题断言「有/没有」能抓到，但「卡片位置挪了
;;;     一格」抓不到，要靠基线；
;;;   * 「主题切换后颜色全变」是 2026-10-xx 主题叠加顺序错乱那次回归的像素级保险。
;;;
;;; 判据：不同像素（任一通道差 > 8）占比 ≤ 0.1%。基线缺失时审计红并提示重建；
;;; 跨机器（`EIKONAL_VISUAL_STRICT=0`）只报数。见 documentation/history/2026-11-verification-log.md。
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.markdown" :silent t)
  (ql:quickload "eikonal.clim.raster-image" :silent t))

(defparameter *baseline-dir*
  (merge-pathnames "../snapshots/visual/" *load-truename*))

(defparameter *width* 480)
(defparameter *height* 360)
(defparameter *channel-tolerance* 8
  "单通道差 ≤ 这个值算同一像素（抗锯齿/字体 hinting 的抖动）。")
(defparameter *pixel-tolerance* 0.001
  "不同像素占比上限：0.1%。")

(defparameter *themes* '(eikonal-light eikonal-dark eikonal-contrast))
(defparameter *sizes* '(18 21)
  "18 = UI scale 0.7 的正文，21 = 1.0；两档当成两个 DPI。")

(defparameter *scenes*
  '(("text" . "docfirst 的编辑面按 document 节点排版，一行一个节点。长行折行发生在排版层，不在 document 里。")
    ("heading" . "# 一级标题
## 二级标题

正文段落：标题字号按主题的 `:large` 放大，行高跟着变。")
    ("emphasis" . "**粗体**、*斜体*、`行内代码`与[链接](https://example.com)混排。")
    ("code" . "```lisp
(defun total (rows)
  (reduce #'+ rows))
```

代码卡有自己的底色与左边框。")
    ("table" . "| 名称 | 数量 |
| --- | --- |
| foo | 12 |
| 中文列 | 3 |")))

;;; ---------------------------------------------------------------------------
;;; 渲染
;;; ---------------------------------------------------------------------------

(defparameter *fixed-timestamp* 3960000000
  "固定的消息时间（2030-06-22 附近）：基线不能因为「现在是几点」而变。")

(defun scene-document (text)
  (let ((session (eikonal.chat:make-chat-session)))
    (eikonal.chat:chat-append-message session :assistant text :kind :text
                                      :final-p t :timestamp *fixed-timestamp*)
    (eikonal.chat:chat-session-document session :flat t)))

(defun render (document size)
  "把 DOCUMENT 用 SIZE 号正文字体渲染成 pattern。返回 pattern。"
  (let ((pattern nil))
    (setf pattern
          (eikonal.clim.extensions:with-output-to-drawing-stream
              (stream :raster :pattern :width *width* :height *height*)
            (eikonal.clim:with-drawing-options
                (stream :text-style (eikonal.clim:make-text-style :fix :roman size))
              (let* ((metrics (eikonal.editor.base:make-clim-metrics stream))
                     (eikonal.editor.base::*document-surface-style-stream* stream)
                     (layout (eikonal.typesetting:typeset-document
                              document metrics :width (- *width* 32)
                              :style-context
                              #'eikonal.editor.base::document-surface-style-context)))
                (eikonal.clim:draw-rectangle* stream 0 0 *width* *height*
                                      :filled t
                                      :ink (or (eikonal.theme:face-ink
                                                :default :background)
                                               eikonal.clim:+white+))
                ;; 这些场景都是**聊天** document（见 SCENE-DOCUMENT）：代码卡由聊天
                ;; 自己画；表格框交给通用块框（表格是块节点）。
                (let ((eikonal.typesetting:*paint-block-frames* '(:table)))
                  (eikonal.editor.base:paint-typeset-layout
                   layout stream :x 16 :y 16))))))
    pattern))

;;; ---------------------------------------------------------------------------
;;; 像素读写
;;; ---------------------------------------------------------------------------

(defun pattern-rgb (pattern)
  "返回 (values 字节向量 (unsigned-byte 8) 宽 高)，RGB 三字节一像素。"
  (let* ((array (climi::pattern-array pattern))
         (width (climi::pattern-width pattern))
         (height (climi::pattern-height pattern))
         (bytes (make-array (* width height 3) :element-type '(unsigned-byte 8))))
    (dotimes (y height)
      (dotimes (x width)
        (let ((pixel (aref array y x))
              (index (* 3 (+ x (* y width)))))
          (setf (aref bytes index) (ldb (byte 8 16) pixel)
                (aref bytes (1+ index)) (ldb (byte 8 8) pixel)
                (aref bytes (+ index 2)) (ldb (byte 8 0) pixel)))))
    (values bytes width height)))

(defun write-ppm (bytes width height path)
  (with-open-file (out path :direction :output :if-exists :supersede
                            :if-does-not-exist :create
                            :element-type '(unsigned-byte 8))
    ;; 二进制流上不能用 FORMAT：头按字节写。
    (let ((header (format nil "P6~%~d ~d~%255~%" width height)))
      (dotimes (index (length header))
        (write-byte (char-code (char header index)) out)))
    (write-sequence bytes out)))

(defun read-baseline-rgb (path)
  "把基线 PNG 转成 RGB 字节；转不了返回 NIL。"
  (let ((temp (merge-pathnames "visual-baseline.rgb" (uiop:temporary-directory))))
    (uiop:run-program (list "convert" (namestring path) "-depth" "8" "rgb:-")
                      :output temp
                      :error-output :string
                      :ignore-error-status t)
    (when (probe-file temp)
      (with-open-file (in temp :element-type '(unsigned-byte 8))
        (let ((bytes (make-array (file-length in) :element-type '(unsigned-byte 8))))
          (read-sequence bytes in)
          (ignore-errors (delete-file temp))
          bytes)))))

;;; ---------------------------------------------------------------------------
;;; 比对
;;; ---------------------------------------------------------------------------

(defun differing-pixels (a b)
  "A、B 两个 RGB 字节向量里「任一通道差 > *CHANNEL-TOLERANCE*」的像素数。"
  (let ((different 0)
        (pixels (floor (min (length a) (length b)) 3)))
    (dotimes (index pixels)
      (let ((offset (* index 3)))
        (when (or (> (abs (- (aref a offset) (aref b offset)))
                    *channel-tolerance*)
                  (> (abs (- (aref a (1+ offset)) (aref b (1+ offset))))
                    *channel-tolerance*)
                  (> (abs (- (aref a (+ offset 2)) (aref b (+ offset 2))))
                    *channel-tolerance*))
          (incf different))))
    (values different pixels)))

(defun baseline-name (scene theme size)
  (format nil "~a-~(~a~)-~d.png" scene (symbol-name theme) size))

;;; ---------------------------------------------------------------------------
;;; 主流程
;;; ---------------------------------------------------------------------------

(defun update-scene-p (update scene)
  "VISUAL_UPDATE 为 `1` 时全部重建；也可以写逗号分隔的场景名（如 `table`）。"
  (or (equal update "1")
      (member (string scene)
              (uiop:split-string update :separator '(#\,))
              :test #'string-equal)))

(defun main ()
  (let ((update (uiop:getenv "VISUAL_UPDATE"))
        (strict (not (equal (uiop:getenv "EIKONAL_VISUAL_STRICT") "0")))
        (missing 0)
        (compared 0))
    (ensure-directories-exist *baseline-dir*)
    (dolist (theme *themes*)
      (eikonal.theme:load-theme theme)
      (dolist (scene *scenes*)
        (let ((document (scene-document (cdr scene))))
          (dolist (size *sizes*)
            (let* ((pattern (render document size))
                   (name (baseline-name (car scene) theme size))
                   (path (merge-pathnames name *baseline-dir*)))
              (multiple-value-bind (bytes width height) (pattern-rgb pattern)
                (cond
                  ((and update (update-scene-p update (car scene)))
                   (let ((ppm (merge-pathnames "visual-current.ppm"
                                               (uiop:temporary-directory))))
                     (write-ppm bytes width height ppm)
                     (uiop:run-program
                      (list "convert" (namestring ppm) (namestring path))
                      :ignore-error-status t)
                     (ignore-errors (delete-file ppm))))
                  ((not (probe-file path))
                   (incf missing))
                  (t
                   (incf compared)
                   (let ((baseline (read-baseline-rgb path)))
                     (if (null baseline)
                         (progn
                           (incf missing)
                           (format t "~&@@@ 失败 ~a：基线读不出来（需要 ImageMagick convert）~%" name))
                         (multiple-value-bind (different pixels)
                             (differing-pixels baseline bytes)
                           (let ((ratio (/ different (max 1 pixels))))
                             (if strict
                                 (check (format nil "~a 与基线一致（差异 ≤ 0.1%）" name)
                                        (<= ratio *pixel-tolerance*)
                                        (format nil "~d/~d 像素不同（~,3f%%）"
                                                different pixels (* 100 ratio)))
                                 (format t "~&@@@ 通过 ~a（跨机器只报数）：~d/~d 像素不同（~,2f%%）~%"
                                         name different pixels (* 100 ratio)))))))))))))))
    (cond
      (update
       (check (format nil "基线已重建（~d 个场景 × ~d 主题 × ~d 字号）"
                      (length *scenes*) (length *themes*) (length *sizes*))
              (plusp (length (directory (merge-pathnames "*.png" *baseline-dir*))))))
      ((plusp missing)
       (check (format nil "基线齐全（缺 ~d 个；跑 VISUAL_UPDATE=1 重建）" missing)
              nil
              (format nil "~a" *baseline-dir*)))
      (t
       (check (format nil "~d 个像素基线与当前渲染一致" compared)
              (plusp compared))))))

(main)

(unless (report-audit :label "像素基线检查")
  (uiop:quit 1))
(format t "~&@@@ VISUAL-BASELINE-OK~%")
(finish-output)
