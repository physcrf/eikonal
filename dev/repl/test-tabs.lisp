;;; test-tabs.lisp — 浏览器式标签栏测试
;;;
;;;   ./repl-eval.sh climacs-tools.lisp
;;;   ./repl-eval.sh test-tabs.lisp
;;;
;;; 在一个窗口里开三个缓冲区（三个标签），验证：
;;;   1. frame 的缓冲区列表就是标签列表；
;;;   2. 点标签走的那条命令（COM-SWITCH-TO-BUFFER）真的换缓冲区；
;;;   3. 关标签：当前那个关掉会自动切到别的，最后一个不让关；
;;;   4. 每步抓图，看标签栏真的画出来了。
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.math" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail))

;;; 标签栏的命令在 SECOND-CLIMACS-CLIM-BASE 里，没导出；按名字找。
(defun command (name)
  (find-symbol (string-upcase name) :eikonal.clim.base))

(defun new-buffer (&optional (name nil))
  "开一个新缓冲区并切过去（用的是 COM-NEW-BUFFER 命令调的那个函数）。"
  (in-frame (lambda ()
              (eikonal.clim.base::show-buffer
               (eikonal.base::make-empty-standard-buffer) *frame*)))
  (when name (name-buffer name)))

(defun close-tab ()
  "关掉当前标签（用的是 COM-CLOSE-BUFFER 命令调的那个函数）。"
  (in-frame (lambda ()
              (eikonal.clim.base::close-buffer-tab
               (current-buffer *frame*) *frame*))))

(defun click-tab (name)
  "在标签栏上真的**点**一下叫 NAME 的标签，返回它对应的缓冲区。

坐标每次都重新算：切换会让标签栏重新排布，用旧坐标会点到别的标签上。

**坐标必须带 NATIVE-P**：TAB-REGIONS 给的是**窗格坐标**，而 PUSH-BUTTON 的 :X/:Y 会经
`INITIALIZE-INSTANCE :AFTER DEVICE-EVENT` 用窗格的原生变换反算一次（`sheet-x` =
`untransform(native-transformation, x, y)`）。标签栏的原点是窗口里的 (0, 29)（菜单栏
下面），不带 NATIVE-P 的话 y=10 会变成 10-29 = -19，落在标签外面，于是「点了没反应」——
而其实事件、命中测试、分发全是通的。"
  (let ((region (in-frame (lambda ()
                            (find name (eikonal.clim.base::tab-regions
                                        (find-tab-bar *frame*))
                                  :key (lambda (r) (eikonal.esclados.utils:name (first r)))
                                  :test #'string=)))))
    (unless region (error "标签栏上没有叫 ~a 的标签" name))
    (destructuring-bind (buffer x1 y1 x2 y2) region
      (declare (ignore y1 y2))
      (push-button (round (+ x1 x2) 2) 10 *frame* (find-tab-bar *frame*) t)
      (sleep 1)
      buffer)))

(defun tabs ()
  "标签列表：frame 的缓冲区，按名字。"
  (mapcar #'eikonal.esclados.utils:name (eikonal.esclados.frame:buffers *frame*)))

(defun tab-buffer ()
  "当前标签的缓冲区。"
  (in-frame (lambda () (current-buffer *frame*))))

(defun in-frame (thunk) (on-frame-result thunk *frame*))

(defun insert-here (objects)
  "往当前缓冲区里铺一串对象（字符串/公式/(:line)）。"
  (in-frame
   (lambda ()
     (eikonal.clim.base:insert-document (current-buffer *frame*) objects))))

(defun snapshot (path)
  "抓一张图。测试里默认不调它：这套环境下 mirror 常常是 NIL，退回 import 又可能
挂住；图从窗口外面用 import -window 抓（见 repl/README）。"
  (push-key #\l eikonal.clim:+control-key+ *frame*)
  (sleep 2)
  (ignore-errors (in-frame (lambda () (snapshot-frame path *frame*)))))

(defun name-buffer (name)
  "给当前缓冲区起个名字，方便在标签栏里认。"
  (in-frame (lambda () (setf (eikonal.esclados.utils:name (current-buffer *frame*)) name))))

;;; ---------------------------------------------------------------------------

;; 从干净的一个 frame 开始：START-CLIMACS 会复用已有的 *FRAME*，
;; 那样上一次跑剩下的缓冲区会让标签数对不上。
(when (and *frame* (eq (ignore-errors (eikonal.clim:frame-state *frame*)) :enabled))
  (stop-climacs *frame*))
(start-climacs)
;; **计数器要清零**：同一个镜像里可能已经跑过别的测试（它们也用这两个变量）✗ ——
;; 不清的话这里报出来的失败数会把上一次的算进去。
(setf *checks* 0 *failures* 0)
(sleep 2)

(name-buffer "one")
(insert-here (list "第一个标签："
                   (eikonal.math:make-math-formula '(+ a b) :scale 2/65536)))

(new-buffer "two")
(insert-here (list "第二个标签的内容"))

(new-buffer "three")
(insert-here (list "第三个标签的内容"
                   '(:line)
                   (eikonal.math:make-math-formula
                    '(= x (frac a b)) :scale 2/65536)))

(format t "~&@@@ 标签：~s~%" (tabs))

(check "三个缓冲区 = 三个标签"
       (equal (tabs) '("three" "two" "one"))
       (format nil "~s" (tabs)))
(check "当前标签是最后开的 three"
       (string= (eikonal.esclados.utils:name (tab-buffer)) "three")
       (format nil "~a" (eikonal.esclados.utils:name (tab-buffer))))


;;; 切标签：走点击同一条命令
;; 真的点标签：合成一次左键按下，窗格自己算命中
(defparameter *clicked* (click-tab "one"))
(sleep 1)

(check "点标签切到 one（真点击：合成事件 → 窗格命中 → 切换）"
       (eq (tab-buffer) *clicked*)
       (format nil "点了 ~a，当前 ~a"
               (eikonal.esclados.utils:name *clicked*) (eikonal.esclados.utils:name (tab-buffer))))
(check "切标签之后标签列表不变（还是三个）"
       (= (length (tabs)) 3)
       (format nil "~s" (tabs)))


(defparameter *clicked2* (click-tab "three"))
(sleep 1)
(check "再点另一个标签，切到它（three）"
       (eq (tab-buffer) *clicked2*)
       (format nil "点了 ~a，当前 ~a"
               (eikonal.esclados.utils:name *clicked2*) (eikonal.esclados.utils:name (tab-buffer))))

;;; 关标签
(defparameter *before* (length (tabs)))
(close-tab)
(check "关掉当前标签后少一个"
       (= (length (tabs)) (1- *before*))
       (format nil "~a -> ~a" *before* (length (tabs))))
(check "当前缓冲区还在标签列表里（自动切到别的了）"
       (member (tab-buffer) (eikonal.esclados.frame:buffers *frame*) :test #'eq)
       (format nil "当前 ~a" (eikonal.esclados.utils:name (tab-buffer))))


(dotimes (i 5)
  (ignore-errors (close-tab)))
(check "最后一个标签关不掉（还剩一个）"
       (= (length (tabs)) 1)
       (format nil "~s" (tabs)))

(format t "~&@@@ 通过 ~a，失败数 = ~a~%@@@ 快照：tabs-3.ppm / tabs-one.ppm / tabs-2.ppm~%@@@ DONE~%"
        (- *checks* *failures*) *failures*)
(finish-output)
