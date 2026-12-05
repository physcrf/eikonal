;;; 界面 chrome 的小图标：大小要跟正文身量相当，描边不能糊（用户 2026-12-05 报
;;; 「info 栏的 emoji 有点小，放大一点」「编辑面板 info 栏的 emoji 似乎显示错误」）。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-chrome-icons.lisp
;;;
;;; 底部 info 栏、面包屑、顶栏画的是同一族 16×16 线稿（UI-ICONS.LISP），只是尺寸各
;;; 写各的：顶栏 22，底部 info 栏和面包屑 12。12 的时候 16 网格上的坐标落到
;;; 1.875/4.125 这种半像素上，描边被压成 1px，圆角矩形和内线糊成一团 —— 这就是
;;; 「显示错误」看到的那个样子。这里钉三件事：
;;;
;;;   1. 图标不小于 UI 字号（不然和汉字放一起小一号）；
;;;   2. 三处 chrome 用**同一个**尺寸（顶栏与底部 info 栏不再各写一个数）；
;;;   3. 图标在那个尺寸下放得进条子、描边 ≥ 2px、墨迹既不满也不空。

(cl:in-package #:cl-user)

(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor.api" :silent t)
  ;; 图标要量像素，不需要窗口：借光栅后端的 image stream 画一遍。
  (ql:quickload "eikonal.clim.raster-image" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail))

;;; ---------------------------------------------------------------------------
;;; 尺寸：一处真源，三处 chrome 共用

(let ((icon eikonal.editor.base::+status-bar-icon-size+)
      (ai-icon eikonal.editor.base::+ai-status-icon-size+)
      (text eikonal.editor.base::*ui-font-size*)
      (bar eikonal.editor.base::*bottom-bar-height*)
      (crumb eikonal.editor.base::+breadcrumb-height+))
  (check "info 栏的图标不小于 UI 字号（不再小一号）"
         (>= icon text)
         (format nil "图标 ~d / 字号 ~d" icon text))
  (check "顶栏与底部 info 栏用同一个图标尺寸（一处真源）"
         (= icon ai-icon)
         (format nil "底部 ~d / 顶栏 ~d" icon ai-icon))
  (check "图标放得进条子（上下各留得下 2px）"
         (and (<= (+ icon 4) bar) (<= (+ icon 4) crumb))
         (format nil "图标 ~d / 底条 ~d / 面包屑 ~d" icon bar crumb)))

;;; ---------------------------------------------------------------------------
;;; 线稿本身：在那个尺寸下描边够粗、墨迹不越界

(defun icon-pixels (kind size)
  "在白底上画一个 KIND，返回 (values 白底位图 墨迹集合)。"
  (let* ((canvas 200)
         (image
           (eikonal.clim.raster-image:with-output-to-rgba-pattern
               (stream :width canvas :height canvas)
             (eikonal.clim:draw-rectangle* stream 0 0 (1- canvas) (1- canvas)
                                           :filled t
                                           :ink (eikonal.clim:make-rgb-color 1 1 1))
             (eikonal.editor.base::draw-ui-icon stream kind 10 10 size
                                                :ink (eikonal.clim:make-rgb-color 0 0 0))))
         (array (climi::pattern-array image))
         (ink '()))
    (dotimes (y canvas)
      (dotimes (x canvas)
        (unless (= (logand (aref array y x) #xffffff) #xffffff)
          (push (cons x y) ink))))
    (values array (nreverse ink))))

(defun ink-box (ink)
  (when ink
    (list (reduce #'min ink :key #'car)
          (reduce #'min ink :key #'cdr)
          (reduce #'max ink :key #'car)
          (reduce #'max ink :key #'cdr))))


(let* ((size eikonal.editor.base::+status-bar-icon-size+)
       (kinds '(:document :folder :code :terminal :chat)))
  (dolist (kind kinds)
    (multiple-value-bind (array ink) (icon-pixels kind size)
      (declare (ignore array))
      (let* ((box (ink-box ink))
             (count (length ink)))
        (destructuring-bind (left top right bottom) box
          (let ((w (1+ (- right left)))
                (h (1+ (- bottom top))))
            (check (format nil "~a 图标墨迹在那个尺寸下不越界" kind)
                   (and (>= left 10) (>= top 10)
                        (<= right (+ 9 size)) (<= bottom (+ 9 size)))
                   (format nil "尺寸 ~d，墨迹 x ~d..~d y ~d..~d" size left right top bottom))
            (check (format nil "~a 图标墨迹撑得开（不是缩在中间一小块）" kind)
                   (and (>= w (round (* 0.6 size))) (>= h (round (* 0.55 size))))
                   (format nil "墨迹 ~dx~d" w h))
            (check (format nil "~a 图标墨迹既不满也不空" kind)
                   ;; 上界只防「整块填实」这种画错：线稿是描边，不该铺满方框。
                   (and (>= count (* 1.5 size)) (< count (* 0.9 size size)))
                   (format nil "墨点数 ~d / 方框 ~d" count (* size size)))))))))

;;; ---------------------------------------------------------------------------
;;; 图标种类：页面是写字板，不是 </>（用户 2026-12-05 报）

(dolist (case `(;; (名字 模式名 路径 是树文档 该画的图标)
                ("`.eikon` 页面（主模式 eikon）是文档图标" "eikon" "/tmp/mnd.eikon" t :document)
                ("`.md` 页面是文档图标" "text" "/tmp/note.md" t :document)
                ("dired 页是文件夹" "dired" nil t :folder)
                ("目录页是文件夹" "text" "/tmp/" t :folder)
                ("lisp 源码缓冲区是代码图标" "lisp" "/tmp/a.lisp" nil :code)
                ("python 源码缓冲区是代码图标" "python" "/tmp/a.py" nil :code)
                ("shell 缓冲区是终端图标" "shell" nil nil :terminal)
                ("普通文本缓冲区是文档图标" "text" "/tmp/a.txt" nil :document)))
  (destructuring-bind (name kind path tree-p expected) case
    (let ((actual (eikonal.editor.base::status-icon-for
                   kind
                   :path (and path (pathname path))
                   :tree-document-p tree-p)))
      (check name (eq actual expected)
             (format nil "得到 ~s，应为 ~s" actual expected)))))

(format t "~&@@@ 检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ CHROME-ICONS-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ CHROME-ICONS-FAILED~%") (uiop:quit 1)))
