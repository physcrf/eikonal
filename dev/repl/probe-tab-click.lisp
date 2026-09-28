;;; probe-tab-click.lisp — 标签栏：先看「标签列表 / 窗格上显示的缓冲区 / 白标签」
;;; 三者是否一致，再逐个合成点击，看每次点击有没有真的切换。
;;;
;;;   ./repl-eval.sh climacs-tools.lisp
;;;   ./repl-eval.sh probe-tab-click.lisp
;;;
;;; 背景：用户报「点击 iso-a 这种标签没反应」。这里要分清两种情形——
;;;   (a) 点到的那个标签，其缓冲区**本来就正显示在窗格上**（SHOW-BUFFER 里有
;;;       (EQ (BUFFER-OF-PANE PANE) BUFFER) 的提前返回），于是点击按设计什么也不换；
;;;   (b) 点到的是**另一个**缓冲区，点击却没有切换 —— 那才是真 bug。
;;; 另外白标签取的是 (FRAME:CURRENT-BUFFER) = (FIRST (FRAME:BUFFERS))，而窗格上显示的
;;; 是窗格自己的 view —— 这两者如果不一致，画面上就会出现「白标签和正文不是同一个」
;;; 的错位，点哪个都像没反应。
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）

(defun in-frame (thunk) (on-frame-result thunk *frame*))
(defun name-of (buffer) (eikonal.esclados.utils:name buffer))

(defun tabs ()
  "标签列表：frame 的缓冲区，按名字。"
  (mapcar #'name-of (eikonal.esclados.frame:buffers *frame*)))

(defun displayed ()
  "窗格上真正显示的那个缓冲区（标签栏的点击处理器换的是它）。"
  (name-of (in-frame (lambda () (current-buffer *frame*)))))

(defun white-tab ()
  "画成白色的那个标签：DISPLAY-TAB-BAR 用的是 (FRAME:CURRENT-BUFFER)，
即 (FIRST (FRAME:BUFFERS))（见 query.lisp 的 CURRENT-BUFFER —— 它**零参数**，
读的是 *ESCLADOS-INSTANCE*，所以要在 frame 上下文里调）。"
  (let ((buffer (in-frame (lambda () (eikonal.esclados.frame:current-buffer)))))
    (and buffer (name-of buffer))))

(defun regions ()
  "标签栏上每个标签的 (缓冲区 x1 y1 x2 y2)，从左到右。"
  (in-frame (lambda () (eikonal.clim.base::tab-regions (find-tab-bar *frame*)))))

;;; ---------------------------------------------------------------------------

(format t "~&@@@ 标签列表 (FRAME:BUFFERS)：~s~%" (tabs))
(format t "~&@@@ 窗格上显示的：~a~%" (displayed))
(format t "~&@@@ 白标签 (FRAME:CURRENT-BUFFER)：~a~%" (white-tab))
(format t "~&@@@ 窗格显示与白标签一致吗：~:[不一致~;一致~]~%"
        (equal (displayed) (white-tab)))
(format t "~&@@@ TAB-REGIONS（名字 x1 y1 x2 y2）：~s~%"
        (mapcar (lambda (region) (cons (name-of (first region)) (rest region)))
                (regions)))
(format t "~&@@@ VIEWS 个数 = ~a，WINDOWS 个数 = ~a~%"
        (in-frame (lambda () (length (eikonal.base:views *frame*))))
        (in-frame (lambda () (length (eikonal.esclados.frame:windows *frame*)))))
;; 挂在窗格上的 view 各自显示哪个缓冲区（这些是真正「在用」的视图）
(format t "~&@@@ 挂在窗格上的 view：~s~%"
        (in-frame
         (lambda ()
           (loop for window in (eikonal.esclados.frame:windows *frame*)
                 for view = (eikonal.clim.base:climacs-view
                             (eikonal.clim:stream-default-view window))
                 collect (name-of (eikonal.base:buffer
                                   (eikonal.base:analyzer view)))))))
;; 没挂在任何窗格上的视图（那些就是「藏着的标签」）
(format t "~&@@@ 没挂窗格的 view：~s~%"
        (in-frame
         (lambda ()
           (loop for view in (eikonal.base:views *frame*)
                 unless (eikonal.base:window view)
                   collect (name-of (eikonal.base:buffer
                                     (eikonal.base:analyzer view)))))))

;;; ---------------------------------------------------------------------------
;;; 逐个点每个标签：看窗格显示有没有变
;;; ---------------------------------------------------------------------------
;;; 坐标每次都重新算（tab-regions 现算），因为切换会让标签重新排布。
(dolist (region (regions))
  (let ((target (name-of (first region))))
    (destructuring-bind (buffer x1 y1 x2 y2) region
      (declare (ignore buffer y1 y2))
      (let ((before (displayed))
            (white-before (white-tab)))
        ;; 带 NATIVE-P：TAB-REGIONS 给的是窗格坐标，PUSH-BUTTON 会反算一次
        ;; （见 test-tabs.lisp 的 CLICK-TAB 注释）。
        (push-button (round (+ x1 x2) 2) 10 *frame* (find-tab-bar *frame*) t)
        (sleep 1)
        (format t "~&@@@ 点「~a」：窗格 ~a -> ~a~:[  ← 没切换~;~]；白标签 ~a -> ~a~:[  ← 高亮没动~;~]~%"
                target before (displayed) (not (equal before (displayed)))
                white-before (white-tab) (not (equal white-before (white-tab))))))))

;;; ---------------------------------------------------------------------------
;;; 抓一张整个窗口的图，看标签栏实际画成什么样
;;; ---------------------------------------------------------------------------
(push-key #\l eikonal.clim:+control-key+ *frame*)
(sleep 2)
(let ((result (ignore-errors
                (in-frame (lambda ()
                            (snapshot-frame "probe-tab-click.ppm" *frame*))))))
  (format t "~&@@@ 抓图：~s~%" result))
(format t "~&@@@ DONE~%")
(finish-output)
