;;; probe-tab-repaint.lisp — 点标签之后，**画面**到底有没有变（只看像素，不看模型）。
;;;
;;;   ./repl-eval.sh climacs-tools.lisp
;;;   ./repl-eval.sh probe-tab-repaint.lisp
;;;
;;; 为什么需要它：`test-tabs.lisp` 与 `probe-tab-click.lisp` 查的一直是**模型**
;;; （窗格上的 view、它的缓冲区、`FRAME:CURRENT-BUFFER`）—— 在「视图换了、画面没重画」
;;; 的情况下这些**全都是对的**。用户用真鼠标点标签就撞上了这个缝：白底挪了、模式行变了、
;;; 正文还是上一个缓冲区的内容。
;;;
;;; 这里用 climacs-tools 的 `DARK-PIXELS` 把正文区前几十行的暗像素数打出来：内容换了，
;;; 这几行就该变。「空缓冲区 → 有内容的缓冲区」这一跳最能说明问题。
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）

(defun in-frame (thunk) (on-frame-result thunk *frame*))
(defun name-of (buffer) (eikonal.esclados.utils:name buffer))

(defun row-profile ()
  "正文区开头那些行里，每行的暗像素数（只列非零的行）。"
  (let ((image (mirror-image *frame*))
        (rows '()))
    (loop for y from 85 to 160
          for n = (length (dark-pixels image y))
          when (plusp n) do (push (cons y n) rows))
    (nreverse rows)))

(defun pane-buffer-name ()
  "窗格上那个缓冲区（模型层）。"
  (name-of (in-frame (lambda () (eikonal.esclados.frame:current-buffer)))))

(defun click-tab (name)
  "在标签栏上合成一次左键点击（坐标每次都重新算，带 NATIVE-P，见 test-tabs 的 CLICK-TAB）。"
  (let* ((regions (in-frame (lambda ()
                              (eikonal.clim.base::tab-regions (find-tab-bar *frame*)))))
         (region (find name regions
                       :key (lambda (region) (name-of (first region)))
                       :test #'string=)))
    (unless region (error "标签栏上没有叫 ~a 的标签" name))
    (destructuring-bind (buffer x1 y1 x2 y2) region
      (declare (ignore buffer y1 y2))
      (push-button (round (+ x1 x2) 2) 10 *frame* (find-tab-bar *frame*) t)
      (sleep 2))))

(defun 报 (tag)
  (format t "~&@@@ ~a：窗格上的是 ~a~%@@@   正文行（y . 暗像素数）= ~s~%"
          tag (pane-buffer-name) (row-profile)))

;;; ---------------------------------------------------------------------------

(format t "~&@@@ 标签：~s~%" (mapcar #'name-of (eikonal.esclados.frame:buffers *frame*)))
(报 "开始时")

;; 点一个有内容的标签（gamma 里敲过 "ggg"）。
(click-tab "gamma")
(报 "点 gamma 后")

;; 再点另一个有内容的（beta 里是 "bbb"）—— 字形不同，行剖面也该不同。
(click-tab "beta")
(报 "点 beta 后")

(format t "~&@@@ DONE~%")
(finish-output)
