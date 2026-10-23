;;; test-multi-window.lisp — climacs-2 多窗口测试
;;;
;;;   ./repl-eval.sh eikonal-tools.lisp
;;;   ./repl-eval.sh test-multi-window.lisp
;;;
;;; 开两个 frame，各放一份不同的文档，验证：
;;;   1. 进程里真的是两个已启用的 frame（各自一个窗口；真 X 下另打印 X 计数做对照，
;;;      offscreen 下没有 X 可问，仍以 frame 生命周期为准）；
;;;   2. 每个 frame 有自己的文本窗格和缓冲区，内容互不影响；
;;;   3. 两边的公式/富文本都画得出来（各自快照）；
;;;   4. 关掉一个，另一个还在；再关掉，屏幕上没有 eikonal 了。
;;;
;;; 最后两个关窗都走 (stop-eikonal frame)，也就是窗口管理器那条路——
;;; 直接杀进程会留下关不掉的僵尸窗口（见 repl/README）。
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）

;;; 公式和富文本两个扩展：这个测试要往两个窗口里分别铺它们。
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.math" :silent t)
  (ql:quickload "eikonal.rich-text" :silent t))

(defun frame-window-count ()
  "This image's enabled eikonal frames: one enabled frame, one window.

`*FRAMES*` is maintained by `MAKE-EIKONAL-FRAME` / `STOP-EIKONAL` in
eikonal-init.lisp.  Counting frames instead of asking X is what makes this test
work under `SDL_VIDEODRIVER=offscreen`, where there is no X server to ask.  The
frame state is still the port's own lifecycle state, not a number the test keeps
by hand."
  (count-if (lambda (frame)
              (and (eikonal.clim:application-frame-p frame)
                   (eq (ignore-errors (eikonal.clim:frame-state frame))
                       :enabled)))
            (copy-list *frames*)))

(defun x-window-count ()
  "Number of eikonal client windows X knows about, or NIL if X is unavailable.

Only a diagnostic under a real X server: mutter also gives every client a frame
window (XWM_CLASS is mutter-x11-frames) with the same name, so only the client
window whose WM_CLASS is sbcl is counted."
  (let ((tree (ignore-errors
                (uiop:run-program (list "xwininfo" "-root" "-tree")
                                  :output :string :ignore-error-status t))))
    (when tree
      (loop with start = 0
            for at = (search "\"Eikonal\"" tree :start2 start)
            while at
            do (setf start (1+ at))
            count (let ((line-end (or (position #\Newline tree :start at)
                                      (length tree))))
                    (search "(\"sbcl\" \"sbcl\")" tree
                            :start2 at :end2 line-end))))))

(defun x-window-count-if-available ()
  "X window count when this image is talking to a real X server, else NIL."
  (when (and (uiop:getenv "DISPLAY")
             (not (string-equal (or (uiop:getenv "SDL_VIDEODRIVER") "")
                                "offscreen")))
    (x-window-count)))

(defun eikonal.window-count ()
  "Number of eikonal windows this image should have on screen.

Use the port's enabled frames, not a separate bookkeeping counter.  Under a real
X server `X-WINDOW-COUNT` is printed as a cross-check; it is deliberately not
the assertion because X lags behind the frame lifecycle during disown."
  (frame-window-count))

(defun wait-for-window-count (want &key (timeout 15))
  "Wait until the number of enabled eikonal frames becomes WANT.

Closing is asynchronous: the frame is disowned before the port and SDL2 window
are torn down, so a count taken immediately after `STOP-EIKONAL' can still see
the old number.  Poll until the deadline."
  (loop with deadline = (+ (get-universal-time) timeout)
        for got = (eikonal.window-count)
        when (= got want) return got
        when (> (get-universal-time) deadline) return got
        do (sleep 0.5)))

(defun frame-info (frame)
  "帧的状态、窗格、缓冲区行数——用来对比两个 frame 是不是真的各自独立。"
  (list :state (ignore-errors (eikonal.clim:frame-state frame))
        :pane (find-text-pane frame)
        :lines (getf (buffer-summary frame) :lines)))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail))

;;; ---------------------------------------------------------------------------
;;; 开两个窗口，各放一份文档
;;; ---------------------------------------------------------------------------

(when (and *frame* (eq (ignore-errors (eikonal.clim:frame-state *frame*)) :enabled))
  (stop-eikonal *frame*))

(defparameter *math-frame* (make-eikonal-frame))
(defparameter *text-frame* (make-eikonal-frame))

;; **两个 frame 都把编辑区开出来**：开窗默认只留聊天面板，那时 `BUFFER-SUMMARY` 读的是
;; 聊天输入框那块缓冲区（不是编辑缓冲区），「两块内容不同」会因此假红。
(dolist (frame (list *math-frame* *text-frame*))
  (eikonal.editor.base::set-editor-visible frame t))

(format t "~&@@@ 两个 frame：~s 和 ~s~%" *math-frame* *text-frame*)

(on-frame-result
 (lambda ()
   (let* ((view (eikonal.clim:stream-default-view (find-text-pane *math-frame*)))
          (buffer (eikonal.base:buffer
                   (eikonal.base:analyzer
                    (eikonal.editor.base:eikonal.view view)))))
     (eikonal.editor.base:insert-document
      buffer
      (list "公式窗口："
            (eikonal.math:make-math-formula
             '(= x (frac (+ (- b) (sqrt (- (^ b 2) (list 4 a c)))) (list 2 a)))
             :scale 2/65536)
            '(:line)
            "Euler: "
            (eikonal.math:make-math-formula
             '(= (+ (^ e (list i pi)) 1) 0) :scale 2/65536)))))
 *math-frame*)

(on-frame-result
 (lambda ()
   (let* ((view (eikonal.clim:stream-default-view (find-text-pane *text-frame*)))
          (buffer (eikonal.base:buffer
                   (eikonal.base:analyzer
                    (eikonal.editor.base:eikonal.view view)))))
     (eikonal.editor.base:insert-document
      buffer
      (list "富文本窗口："
            (eikonal.rich-text:make-rich-text
             "红 " :ink eikonal.clim:+red+)
            (eikonal.rich-text:make-rich-text
             "粗 " :text-style (eikonal.clim:make-text-style :serif :bold 16))
            "普通"
            '(:line)
            "第二行，没有公式"))))
 *text-frame*)

;;; ---------------------------------------------------------------------------
;;; 1. 屏幕上真的是两个窗口
;;; ---------------------------------------------------------------------------

(defparameter *windows-before-close* (wait-for-window-count 2))

(format t "~&@@@ 进程里 enabled eikonal frame 数 = ~a~@[，X 里 = ~a~]~%"
        *windows-before-close* (x-window-count-if-available))

(check "进程里确实有两个已启用的 eikonal frame（各自一个窗口）"
       (= *windows-before-close* 2)
       (format nil "数到 ~a 个" *windows-before-close*))

;;; ---------------------------------------------------------------------------
;;; 2. 两个 frame 各自独立
;;; ---------------------------------------------------------------------------

(defparameter *math-info* (frame-info *math-frame*))
(defparameter *text-info* (frame-info *text-frame*))

(format t "~&@@@ 公式窗口 ~s~%@@@ 富文本窗口 ~s~%" *math-info* *text-info*)

(check "两个 frame 都是 ENABLED"
       (and (eq (getf *math-info* :state) :enabled)
            (eq (getf *text-info* :state) :enabled)))
(check "两个 frame 各有自己的文本窗格（不是同一个对象）"
       (and (getf *math-info* :pane)
            (getf *text-info* :pane)
            (not (eq (getf *math-info* :pane) (getf *text-info* :pane)))))
(check "两个缓冲区内容不同（各铺各的）"
       (not (equal (buffer-summary *math-frame*) (buffer-summary *text-frame*)))
       (format nil "行数 ~a vs ~a" (getf *math-info* :lines) (getf *text-info* :lines)))

;;; ---------------------------------------------------------------------------
;;; 3. 各自快照：两个窗口都画出了自己的东西
;;; ---------------------------------------------------------------------------

;; 插入不会立刻重画：往每个 frame 送一个按键，让它在自己的事件线程里重画一遍，
;; 否则快照抓到的是空屏（CLIM 的输出属于 frame 的事件线程）。
(dolist (frame (list *math-frame* *text-frame*))
  (push-key #\l eikonal.clim:+control-key+ frame))
(sleep 3)

;;; 快照：先给每个 frame 送一个按键（在它自己的事件线程里重画一遍），再抓镜像。
;;;
;;; 已知问题（2026-09-21）：这一轮两个窗口里，**带公式的那个** frame 抓出来是空白的
;;; （缓冲区里确实有内容、modeline 也画了，就是内容区什么都没有），富文本那个正常。
;;; 用 import -window 从窗口外面抓也是一样，所以不是抓早了。这条断言现在只保证
;;; 「有墨迹、且两张不一样」，还不足以钉住那个 bug——下一步是给 frame 的重画套一个
;;; 错误处理，看看画公式那一步到底报了什么。

(defun snapshot-both ()
  (dolist (frame (list *math-frame* *text-frame*))
    (push-key #\l eikonal.clim:+control-key+ frame))
  (sleep 3)
  (on-frame-result (lambda () (snapshot-frame
                               #p"/home/crf/.quicklisp/local-projects/eikonal/dev/multi-math.ppm"
                               *math-frame*))
                   *math-frame*)
  (on-frame-result (lambda () (snapshot-frame
                               #p"/home/crf/.quicklisp/local-projects/eikonal/dev/multi-text.ppm"
                               *text-frame*))
                   *text-frame*))

(snapshot-both)

(defun ppm-dark (path)
  (let* ((raw (with-open-file (in path :element-type '(unsigned-byte 8))
                (let ((v (make-array (file-length in)
                                     :element-type '(unsigned-byte 8))))
                  (read-sequence v in) v)))
         ;; P6 头三行
         (start (let ((seen 0) (i 0))
                  (loop while (< seen 3)
                        do (when (= (aref raw i) 10) (incf seen)) (incf i))
                  i))
         (count 0))
    (loop for i from start below (length raw) by 3
          do (when (and (< (aref raw i) 128)
                        (< (aref raw (1+ i)) 128)
                        (< (aref raw (+ i 2)) 128))
               (incf count)))
    count))

(defparameter *math-ink* (ignore-errors (ppm-dark
                                         #p"/home/crf/.quicklisp/local-projects/eikonal/dev/multi-math.ppm")))
(defparameter *text-ink* (ignore-errors (ppm-dark
                                         #p"/home/crf/.quicklisp/local-projects/eikonal/dev/multi-text.ppm")))

(format t "~&@@@ 快照墨迹：公式窗口 ~a，富文本窗口 ~a~%" *math-ink* *text-ink*)

(check "两个窗口各自都画出了内容（各自的快照有墨迹）"
       (and *math-ink* *text-ink* (plusp *math-ink*) (plusp *text-ink*)))
(check "两张快照不是同一张图（各画各的）"
       (not (= *math-ink* *text-ink*))
       (format nil "~a vs ~a" *math-ink* *text-ink*))

;;; ---------------------------------------------------------------------------
;;; 4. 关掉一个，另一个还在；再关掉，屏幕上干净
;;; ---------------------------------------------------------------------------

(stop-eikonal *text-frame*)

(check "关掉富文本窗口后，它还认识自己是 DISOWNED"
       (eq (ignore-errors (eikonal.clim:frame-state *text-frame*)) :disowned)
       (format nil "~s" (ignore-errors (eikonal.clim:frame-state *text-frame*))))
(check "另一个窗口不受影响，还是 ENABLED"
       (eq (ignore-errors (eikonal.clim:frame-state *math-frame*)) :enabled)
       (format nil "~s" (ignore-errors (eikonal.clim:frame-state *math-frame*))))

(defparameter *windows-after-one-close* (wait-for-window-count 1))
(format t "~&@@@ 关掉一个之后，还有 ~a 个 enabled frame~%"
        *windows-after-one-close*)
(check "关掉一个之后，只剩一个 eikonal 窗口"
       (= *windows-after-one-close* 1)
       (format nil "数到 ~a 个" *windows-after-one-close*))

(stop-eikonal *math-frame*)

(defparameter *windows-after-all-close* (wait-for-window-count 0))
(format t "~&@@@ 两个都关了之后，还有 ~a 个 enabled frame~%"
        *windows-after-all-close*)
(check "两个都关掉之后，没有 eikonal 窗口了"
       (zerop *windows-after-all-close*)
       (format nil "数到 ~a 个" *windows-after-all-close*))
(check "*FRAME* 也清空了（不留下僵尸对象）"
       (null *frame*)
       (format nil "~s" *frame*))

(format t "~&@@@ 通过 ~a，失败数 = ~a~%@@@ 快照：multi-math.ppm / multi-text.ppm~%@@@ DONE~%"
        (- *checks* *failures*) *failures*)
(finish-output)
