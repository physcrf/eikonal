;;; 审计：只读 document 窗口（Phase 3 的第二种 surface）。
;;;
;;; 验的是：
;;;
;;;   * `M-x show-document-window` 的命令存在；
;;;   * `OPEN-DOCUMENT-WINDOW` 给一个缓冲区开窗口：frame/pane 真的建起来，
;;;     source 就是那个缓冲区（**不是副本**），标题取缓冲区名；
;;;   * 窗口的 display function 把 document 画出来（内容高度 > 0），
;;;     滚动按像素偏移并夹在 [0, 内容高 - 窗格高] 之间；
;;;   * 源也可以是 `simple-document`，标题回落到 "Document"；
;;;   * 窗口能退出（`FRAME-EXIT`）。
;;;
;;; 这是「第二种 surface 显示同一个 document」的接线证据；像素级渲染在
;;; CHECK-RENDER-NODES 里验。窗口本身是 SDL 离屏窗口。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load check-document-window.lisp
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-gui.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

;; 旧路径审计：显式关掉 T5b 的 typeset 开关，验证回退路径仍在。

;;; ---------------------------------------------------------------------------
;;; 小工具
;;; ---------------------------------------------------------------------------

(defun make-buffer (&optional (text ""))
  (let ((buffer (eikonal.base:make-empty-standard-buffer)))
    (eikonal.text.editing:insert-items (eikonal.text.editing:point buffer) text)
    buffer))

(defun long-text (&optional (lines 80))
  (with-output-to-string (stream)
    (dotimes (i lines)
      (format stream "line ~d~%" i))))

(defun close-frame (frame)
  (ignore-errors (eikonal.clim:frame-exit frame)))

;;; ---------------------------------------------------------------------------
;;; 1. 命令与窗口接线
;;; ---------------------------------------------------------------------------

(check "M-x show-document-window 的命令已定义"
       (and (fboundp 'eikonal.editor.base::com-show-document-window)
            (not (null (eikonal.clim:find-command-table
                        'eikonal.editor.base::global-table)))))

(let* ((buffer (make-buffer (long-text)))
       (frame nil)
       (pane nil))
  (setf frame (eikonal.editor.base::open-document-window buffer))
  (setf pane (eikonal.editor.base::document-window-document-pane frame))
  (unwind-protect
       (progn
         (check "document 窗口建起来了"
                (typep frame 'eikonal.editor.base::document-window)
                (format nil "~s" (type-of frame)))
         (check "窗口的源就是那个缓冲区（不是副本）"
                (eq (eikonal.editor.base::document-window-source frame) buffer))
         (check "窗口标题取缓冲区名"
                (equal (eikonal.clim:frame-pretty-name frame)
                       (eikonal.esclados.utils:name buffer)))
         (wait-until (lambda ()
                       (let ((pane (eikonal.editor.base::document-window-document-pane
                                    frame)))
                         (and pane
                              (eikonal.clim:frame-panes frame)
                              (plusp (eikonal.editor.base::document-window-pane-content-height
                                      pane)))))
                       :seconds 15)
         (setf pane (eikonal.editor.base::document-window-document-pane frame))
         (check "display function 量出了内容高度"
                (plusp (eikonal.editor.base::document-window-pane-content-height pane))
                (format nil "~s"
                        (eikonal.editor.base::document-window-pane-content-height pane)))
         (check "滚动按像素偏移"
                (progn
                  (eikonal.editor.base::document-window-scroll frame 32)
                  (= (eikonal.editor.base::document-window-pane-scroll pane) 32))
                (format nil "~s"
                        (eikonal.editor.base::document-window-pane-scroll pane)))
         (check "向上滚回 0"
                (progn
                  (eikonal.editor.base::document-window-scroll frame -32)
                  (= (eikonal.editor.base::document-window-pane-scroll pane) 0)))
         (check "滚动夹在内容高度以内"
                (progn
                  (eikonal.editor.base::document-window-scroll frame 100000)
                  (let ((scroll (eikonal.editor.base::document-window-pane-scroll pane)))
                    (and (plusp scroll)
                         (< scroll 100000)))))
         (check "滚动不会变成负数"
                (progn
                  (eikonal.editor.base::document-window-scroll frame -100000)
                  (zerop (eikonal.editor.base::document-window-pane-scroll pane)))))
    (close-frame frame)
    (sleep 0.5)))

;;; ---------------------------------------------------------------------------
;;; 2. 源也可以是 document
;;; ---------------------------------------------------------------------------

(let* ((document (eikonal.document:make-text-document (format nil "a~%b")))
       (frame (eikonal.editor.base::open-document-window document)))
  (unwind-protect
       (progn
         (check "document 窗口也收 simple-document"
                (eq (eikonal.editor.base::document-window-source frame) document))
         (check "没有缓冲区名时标题回落到 Document"
                (equal (eikonal.clim:frame-pretty-name frame) "Document")))
    (close-frame frame)
    (sleep 0.5)))

;;; ---------------------------------------------------------------------------
;;; 2b. 缓冲区源：编辑之后窗口自己跟上（revision 变了才重画）
;;; ---------------------------------------------------------------------------

(let* ((buffer (make-buffer "one"))
       (frame (eikonal.editor.base::open-document-window buffer)))
  (unwind-protect
       (progn
         (wait-until (lambda ()
                       (let ((pane (eikonal.editor.base::document-window-document-pane
                                    frame)))
                         (and pane
                              (plusp (eikonal.editor.base::document-window-pane-content-height
                                      pane)))))
                     :seconds 15)
         (let ((before (eikonal.editor.base::document-window-pane-content-height
                        (eikonal.editor.base::document-window-document-pane frame))))
           (eikonal.document:document-insert
            buffer
            (eikonal.document:document-end-position buffer)
            (list (eikonal.document:make-line-break)
                  (eikonal.document:make-text-run "two")))
           (wait-until (lambda ()
                         (> (eikonal.editor.base::document-window-pane-content-height
                             (eikonal.editor.base::document-window-document-pane
                              frame))
                            before))
                       :seconds 10)
           (check "缓冲区源编辑后窗口自动跟随"
                  (> (eikonal.editor.base::document-window-pane-content-height
                      (eikonal.editor.base::document-window-document-pane frame))
                     before)
                  (format nil "~s -> ~s" before
                          (eikonal.editor.base::document-window-pane-content-height
                           (eikonal.editor.base::document-window-document-pane
                            frame))))))
    (ignore-errors (eikonal.clim:frame-exit frame))
    (sleep 0.5)))

;;; ---------------------------------------------------------------------------
;;; 2c. 事务内编辑：revision 未动、edit-epoch 已动，tick 仍要跟随（Q2-A2）
;;; ---------------------------------------------------------------------------

(let* ((buffer (make-buffer "one"))
       (frame (eikonal.editor.base::open-document-window buffer)))
  (unwind-protect
       (progn
         (wait-until (lambda ()
                       (let ((pane (eikonal.editor.base::document-window-document-pane
                                    frame)))
                         (and pane
                              (plusp (eikonal.editor.base::document-window-pane-content-height
                                      pane)))))
                     :seconds 15)
         ;; 等第一拍 tick（间隔 0.5s）：首拍一定从 NIL 变到数值、会强制重画一次；
         ;; 不等它，「首拍必画」会掩盖后面真正要验的 epoch 判定。
         (sleep 0.7)
         (let ((epoch-before (eikonal.document:document-edit-epoch buffer))
               (revision-before (eikonal.document:document-revision buffer))
               (height-before
                 (eikonal.editor.base::document-window-pane-content-height
                  (eikonal.editor.base::document-window-document-pane frame))))
           (eikonal.document:call-with-document-transaction
            buffer
            (lambda ()
              (eikonal.document:document-insert
               buffer
               (eikonal.document:document-end-position buffer)
               (list (eikonal.document:make-line-break)
                     (eikonal.document:make-text-run "inside")))
              (check "事务内 revision 不动"
                     (eql (eikonal.document:document-revision buffer)
                          revision-before))
              (check "事务内 edit-epoch 前进"
                     (> (eikonal.document:document-edit-epoch buffer)
                        epoch-before))
              (wait-until
               (lambda ()
                 (> (eikonal.editor.base::document-window-pane-content-height
                     (eikonal.editor.base::document-window-document-pane frame))
                    height-before))
               :seconds 10)
              (check "事务内编辑窗口也跟随（按 edit-epoch 重画）"
                     (> (eikonal.editor.base::document-window-pane-content-height
                         (eikonal.editor.base::document-window-document-pane frame))
                        height-before)
                     (format nil "~s -> ~s" height-before
                             (eikonal.editor.base::document-window-pane-content-height
                              (eikonal.editor.base::document-window-document-pane
                               frame))))))))
    (ignore-errors (eikonal.clim:frame-exit frame))
    (sleep 0.5)))

;;; ---------------------------------------------------------------------------
;;; 3. builder 源：每次重画现造（包列表就是这种）
;;; ---------------------------------------------------------------------------

(let* ((built (eikonal.document:make-text-document (format nil "built~%document")))
       (build-count 0)
       (frame (eikonal.editor.base::open-document-window
               nil :builder (lambda () (incf build-count) built) :title "Built")))
  (unwind-protect
       (progn
         (check "builder 窗口建起来了"
                (typep frame 'eikonal.editor.base::document-window))
         (check "builder 窗口没有静态 source，但当前源就是 builder 的返回值"
                (and (null (eikonal.editor.base::document-window-source frame))
                     (eq (eikonal.editor.base::document-window-current-source frame)
                         built)))
         (wait-until (lambda ()
                       (let ((pane (eikonal.editor.base::document-window-document-pane
                                    frame)))
                         (and pane
                              (plusp (eikonal.editor.base::document-window-pane-content-height
                                      pane)))))
                       :seconds 15)
         (check "builder 窗口的 display function 画出内容"
                (let ((pane (eikonal.editor.base::document-window-document-pane
                             frame)))
                  (and pane
                       (plusp (eikonal.editor.base::document-window-pane-content-height
                               pane)))))
         (check "builder 窗口会周期性重画（自动跟随）"
                (progn
                  (wait-until (lambda () (>= build-count 3)) :seconds 10)
                  (>= build-count 3))
                (format nil "~d 次" build-count)))
    (close-frame frame)
    (sleep 0.5)))

;;; ---------------------------------------------------------------------------
;;; 3b. 聊天 document 窗口：打开/复用
;;; ---------------------------------------------------------------------------

(let* ((session (eikonal.chat:make-chat-session))
       (frame (eikonal.editor.base::show-chat-document-window session)))
  (unwind-protect
       (progn
         (check "show-chat-document-window 打开只读 document session"
                (typep frame 'eikonal.editor.base::document-editor))
         (wait-until (lambda ()
                       (let ((pane (eikonal.editor.base:document-surface-pane-of-frame
                                    frame)))
                         (and pane
                              (plusp
                               (eikonal.editor.base:document-surface-content-height
                                pane)))))
                     :seconds 15)
         (let* ((pane (eikonal.editor.base:document-surface-pane-of-frame frame))
                (session (and pane
                              (eikonal.editor.base:document-surface-session pane))))
           (check "聊天 document 面板画出了内容"
                  (and pane
                       (plusp
                        (eikonal.editor.base:document-surface-content-height
                         pane))))
           (check "聊天 document 面板是只读的"
                  (eikonal.base:session-read-only-p session))
           (check "聊天 document 面板用 read-only-document-mode"
                  (eq (eikonal.base:session-mode session)
                      (eikonal.base:find-mode "read-only-document-mode"))))
         ;; builder 定时刷新：新消息出现后 surface 自己长出来。
         (eikonal.chat:chat-append-message session :user "streamed message")
         (check "聊天 document 面板自动跟上新消息"
                (wait-until
                 (lambda ()
                   (let* ((pane
                            (eikonal.editor.base:document-surface-pane-of-frame
                             frame))
                          (session
                            (and pane
                                 (eikonal.editor.base:document-surface-session
                                  pane)))
                          (document (and session
                                         (eikonal.base:session-document session))))
                     (and document
                          (search "streamed message"
                                  (eikonal.document:document-plain-text
                                   document)))))
                 :seconds 10))
         (check "再按一次 show-chat-document 复用同一个窗口"
                (eq frame (eikonal.editor.base::show-chat-document-window session))))
    (ignore-errors (eikonal.clim:frame-exit frame))
    (setf eikonal.editor.base::*chat-document-window* nil)
    (sleep 0.5)))

;;; 同一个缓冲区重复 C-c v：复用窗口。
(let* ((buffer (make-buffer "cached"))
       (first (eikonal.editor.base::open-document-window buffer :title "One"))
       (second nil))
  (unwind-protect
       (progn
         (check "同一缓冲区的 document 窗口能进入可复用状态"
                (wait-until (lambda ()
                              (member (eikonal.clim:frame-state first)
                                      '(:enabled :shrunk)))
                            :seconds 10))
         (setf second (eikonal.editor.base::open-document-window
                       buffer :title "Two"))
         (check "同一缓冲区复用同一个 document 窗口"
                (eq first second))
         (check "复用时标题更新"
                (string= (eikonal.clim:frame-pretty-name second) "Two")))
    (ignore-errors (eikonal.clim:frame-exit first))
    (setf eikonal.editor.base::*document-window-cache*
          (remove first eikonal.editor.base::*document-window-cache*
                  :key #'cdr))
    (sleep 0.5)))

;;; 跟随底部：新内容长出来时自动贴底；手动滚走就停止，滚回底部恢复。
(let* ((buffer (make-buffer (long-text)))
       (frame (eikonal.editor.base::open-document-window
               nil
               :builder (lambda () buffer)
               :title "Follow" :follow-bottom t))
       (pane nil))
  (unwind-protect
       (progn
         (check "follow-bottom 窗口进入可复用状态"
                (wait-until (lambda ()
                              (member (eikonal.clim:frame-state frame)
                                      '(:enabled :shrunk)))
                            :seconds 10))
         (setf pane (eikonal.editor.base::document-window-document-pane frame))
         (check "follow-bottom 画完后滚到底"
                (wait-until (lambda ()
                              (let* ((pane-height
                                       (round (eikonal.clim:bounding-rectangle-height
                                               pane)))
                                     (limit (max 0 (- (+ (eikonal.editor.base::document-window-pane-content-height
                                                          pane)
                                                         (* 2 eikonal.editor.base::+document-window-inset+))
                                                      pane-height))))
                                (and (plusp (eikonal.editor.base::document-window-pane-content-height
                                             pane))
                                     (= (eikonal.editor.base::document-window-pane-scroll pane)
                                        limit))))
                            :seconds 10)
                (format nil "scroll=~a limit=~a content=~a pane-h=~a follow=~a"
                        (eikonal.editor.base::document-window-pane-scroll pane)
                        (let* ((pane-height
                                 (round (eikonal.clim:bounding-rectangle-height pane)))
                               (limit (max 0 (- (+ (eikonal.editor.base::document-window-pane-content-height
                                                    pane)
                                                   (* 2 eikonal.editor.base::+document-window-inset+))
                                                pane-height))))
                          limit)
                        (eikonal.editor.base::document-window-pane-content-height pane)
                        (round (eikonal.clim:bounding-rectangle-height pane))
                        (eikonal.editor.base::document-window-follow-bottom-p frame)))
         (eikonal.editor.base::document-window-scroll frame -100)
         (check "手动往上滚停止跟随"
                (not (eikonal.editor.base::document-window-follow-bottom-p frame)))
         (eikonal.editor.base::document-window-scroll frame 100000)
         (check "滚回底部恢复跟随"
                (eikonal.editor.base::document-window-follow-bottom-p frame))
         (eikonal.editor.base::document-window-scroll-to frame 0)
         (check "M-< 滚到顶部并停止跟随"
                (and (zerop (eikonal.editor.base::document-window-pane-scroll pane))
                     (not (eikonal.editor.base::document-window-follow-bottom-p
                           frame))))
         (eikonal.editor.base::document-window-scroll-to frame most-positive-fixnum)
         (check "M-> 滚到底部并恢复跟随"
                (and (plusp (eikonal.editor.base::document-window-pane-scroll pane))
                     (eikonal.editor.base::document-window-follow-bottom-p frame))
                (format nil "scroll=~a limit=~a follow=~a"
                        (eikonal.editor.base::document-window-pane-scroll pane)
                        (eikonal.editor.base::document-window-scroll-limit frame)
                        (eikonal.editor.base::document-window-follow-bottom-p frame))))
    (ignore-errors (eikonal.clim:frame-exit frame))
    (setf eikonal.editor.base::*document-window-cache*
          (remove frame eikonal.editor.base::*document-window-cache*
                  :key #'cdr))
    (sleep 0.5)))

;;; ---------------------------------------------------------------------------
;;; 汇总
;;; ---------------------------------------------------------------------------

(let ((pane (make-instance 'eikonal.editor.base::document-window-pane)))
  ;; T8：窗口只按 typeset layout 命中；没有 layout 时没有链接，也不崩。
  (check "没有 layout 时 document 窗口链接命中给 NIL"
         (null (eikonal.editor.base::document-window-link-at pane 15 15))))

(let ((seen nil))
  (let ((eikonal.editor.base:*open-link-function*
          (lambda (url) (setf seen url))))
    (eikonal.editor.base::document-window-open-link "https://example.com"))
  (check "链接打开钩子可配置"
         (string= seen "https://example.com")))

(report-audit :label "document 窗口检查")
(if (zerop *failures*)
    (progn (format t "~&@@@ DOCUMENT-WINDOW-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ DOCUMENT-WINDOW-FAILED~%") (uiop:quit 1)))
