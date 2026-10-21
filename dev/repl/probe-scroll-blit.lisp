;;; 滚动搬运的回归探针。
;;;
;;;   ./eikonal-repl-up.sh
;;;   ./repl-eval.sh eikonal-tools.lisp
;;;   ./repl-eval.sh probe-scroll-blit.lisp
;;;
;;; 三件事一起看，缺一不可：
;;;   1) 不白屏 —— 每格滚动后文本带的非白像素数要一直在正常区间。**这一条是主判据**：
;;;      搬运曾经把父级背景当成源像素搬走，画面整块变灰，而当时只做了「搬运画面 vs
;;;      整画画面」的比对，两边同样坏 → 差异为 0，于是假通过。所以必须独立核对
;;;      画面本身对不对，不能只比 A/B。
;;;   2) 省力 —— 一次滚轮画的行数应只剩新滚入的窄条那几行（原来是整个可视区约 30 行）。
;;;   3) 搬对了 —— 搬运后的画面与同一位置「整画」的画面逐像素一致（只差亚像素抗锯齿，
;;;      肉眼应完全相同）。
;;;
;;; 灌文本用直插 Cluffer + push-key，不走 INSERT-TEXT（见 check-live-wrap.lisp）。
(cl:in-package #:cl-user)

(start-eikonal)

(defparameter *blit-dir*
  "/home/crf/.quicklisp/local-projects/eikonal/dev/snapshots/")

(defparameter *draws* 0)

(defmethod eikonal.editor.fundamental-view::draw-line :around
    (pane (analyzer eikonal.editor.fundamental-view::output-history) contents
     line-number)
  (incf *draws*)
  (call-next-method))

(defun mirror-array (&optional frame)
  (let* ((frame (or frame *frame*))
         (sheet (eikonal.clim:frame-top-level-sheet frame))
         (mirror (and sheet (eikonal.clim:sheet-mirror sheet)))
         (img (and mirror (eikonal.clim.render::image-mirror-image mirror))))
    (and img (climi::pattern-array img))))

(defun scan-ink (&optional frame)
  "文本带里非白像素的采样个数。文字正常时约 2100-2250；0 = 全白；
   71136（= 全部采样点）= 全非白，也就是父级背景露出来了（曾经那个白屏）。"
  (let ((arr (mirror-array frame)))
    (if (null arr)
        -1
        (let ((n 0))
          (loop for y from 100 below 1240 by 5
                do (loop for x from 20 below 1580 by 5
                         do (unless (= (aref arr y x) 4294967295)
                              (incf n))))
          n))))

(defun ink-normal-p (n) (< 1200 n 4000))

(defun edge-white-p (&optional frame)
  "可视带最外两列和最上/最下两行是不是白的。
   那圈 1px 黑框是 CLIM 给「blank area」这个 presentation 画的高亮（见 GUI.LISP
   末尾），它正好落在窗格最外一列上，所以要单独盯住。"
  (let ((arr (mirror-array frame)))
    (and arr
         (every (lambda (v) (= v 4294967295))
                (list (aref arr 600 12) (aref arr 600 1587)
                      (aref arr 83 800) (aref arr 1245 800))))))

(defun push-key (char)
  (eikonal.clim:distribute-event
   (eikonal.clim:find-port)
   (make-instance 'eikonal.clim:key-press-event
                  :sheet (find-text-pane) :x 0 :y 0 :modifier-state 0
                  :key-name (intern (string-upcase (string char)) :keyword)
                  :key-character char)))

(defun fill-60 (&optional frame)
  (let ((frame (or frame *frame*)))
    (on-frame-result
     (lambda ()
       (let* ((view (eikonal.clim:stream-default-view (find-text-pane frame)))
              (buffer (eikonal.base:buffer
                       (eikonal.base:analyzer
                        (eikonal.editor.base:eikonal.view view))))
              (cursor (eikonal.text.editing:point buffer)))
         (when (< (eikonal.cluffer:line-count buffer) 60)
           (loop for i from 0 below 60
                 do (eikonal.text.editing:insert-items
                     cursor (format nil "line ~2,'0d .......... tail~%" i))))
         (eikonal.cluffer:line-count buffer)))
     frame)))

(defun band-repaint (&optional frame)
  "对整个可视带发一次普通重画（父级铺背景 + 子窗格整画），作为搬运的对照。"
  (let ((frame (or frame *frame*)))
    (on-frame-result
     (lambda ()
       (let ((pane (find-text-pane frame)))
         (eikonal.clim:dispatch-repaint
          pane (eikonal.clim:pane-viewport-region pane))
         :repainted))
     frame)))

(defun scroll-and-watch (count step)
  "滚 COUNT 格（STEP 为 +1 向下 / -1 向上），每格核对墨迹；返回 (values 异常数 最小 最大)。"
  (let ((bad 0) (low 999999) (high 0))
    (dotimes (i count)
      (push-scroll step)
      (sleep 0.2)
      (let ((n (scan-ink)))
        (setf low (min low n) high (max high n))
        (unless (ink-normal-p n)
          (incf bad)
          (format t "~&@@@ 异常 第 ~a 格 scroll=~a ink=~a~%" (1+ i) (pane-scroll-y) n))))
    (values bad low high)))

(defun check-report (label ok &optional detail)
  (format t "~&@@@ ~a ~a~@[  ~a~]~%" (if ok "通过" "失败") label detail))

(format t "~&@@@ 行数 = ~a~%" (fill-60))
(push-key #\a)
(sleep 3)
(dotimes (i 40) (push-scroll -1) (sleep 0.1))
(sleep 1)

(let ((start (scan-ink)))
  (check-report "回顶后画面正常" (ink-normal-p start) (format nil "ink=~a" start)))

;; 1) 不白屏：连滚两个方向
(multiple-value-bind (bad-down low-down high-down) (scroll-and-watch 25 1)
  (check-report "向下连滚 25 格不白屏" (zerop bad-down)
          (format nil "ink ~a..~a" low-down high-down)))
(multiple-value-bind (bad-up low-up high-up) (scroll-and-watch 25 -1)
  (check-report "向上连滚 25 格不白屏" (zerop bad-up)
          (format nil "ink ~a..~a" low-up high-up)))

;; 1b) 滚动不该留下窗格最外那一圈 1px 黑框
(check-report "滚动后没有 1px 黑框" (edge-white-p)
              "窗格最外两列/两行是白的")

;; 2) 省力：一次滚轮画几行
(dotimes (i 40) (push-scroll -1) (sleep 0.1))
(sleep 1)
(setf *draws* 0)
(push-scroll 1)
(sleep 0.8)
(let ((scratch *draws*))
  (setf *draws* 0)
  (push-scroll 1)
  (sleep 0.8)
  (check-report "一次滚轮只画窄条那几行" (and (plusp *draws*) (< *draws* 15))
          (format nil "第一格 ~a 行，第二格 ~a 行（整屏约 30 行）" scratch *draws*)))

;; 3) 搬对了：搬运画面 vs 同位置整画
(snapshot-frame (concatenate 'string *blit-dir* "blit.ppm"))
(let ((blit-ink (scan-ink)))
  (band-repaint)
  (sleep 0.8)
  (snapshot-frame (concatenate 'string *blit-dir* "truth.ppm"))
  (check-report "搬运与整画两边画面都正常" (and (ink-normal-p blit-ink) (ink-normal-p (scan-ink)))
          (format nil "blit ink=~a truth ink=~a" blit-ink (scan-ink))))
(format t "~&@@@ 逐像素比对见 dev/snapshots/blit.ppm 与 truth.ppm~%")
(format t "~&@@@ 完成~%")

