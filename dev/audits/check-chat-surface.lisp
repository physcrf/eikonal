;;; 审计：主聊天面板的 surface 默认开、旧窗格被换下、跟底。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load check-chat-surface.lisp
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(setf (uiop:getenv "EIKONAL_STATE_DIR")
      "/tmp/eikonal-chat-surface-audit/state/")
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.chat" :silent t))

(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 100))
        until (funcall predicate)
        do (sleep 0.01))
  (funcall predicate))

(let* ((frame (eikonal.clim:make-application-frame 'eikonal.editor.base::eikonal))
       (session (eikonal.chat:make-chat-session)))
  (eikonal.chat:chat-append-message session :user "surface default probe")
  (eikonal.clim.sys:make-process
   (lambda () (eikonal.clim:run-frame-top-level frame))
   :name "chat surface audit")
  (wait-until (lambda () (ignore-errors (eikonal.clim:frame-panes frame))))
  ;; 等 frame 真正进入可交互状态再动布局：启动期间从审计线程调 SET-CHAT-VISIBLE
  ;; 会和 frame 线程的首次布局/重画撞上（实测偶发 Mirror Lock 争用后崩在
  ;; CHANGE-SPACE-REQUIREMENTS）。等 :enabled/:shrunk 之后就不再和启动抢。
  (wait-until (lambda ()
                (member (ignore-errors (eikonal.clim:frame-state frame))
                        '(:enabled :shrunk)))
              :seconds 15)
  (sleep 0.5)
  (unwind-protect
       (progn
         (check "聊天 surface 默认开"
                (eql t eikonal.editor.base::*chat-transcript-surface-enabled*))
         (let ((eikonal.clim:*application-frame* frame))
           (eikonal.editor.base::set-chat-visible frame t)
           (setf (eikonal.editor.base::frame-chat-session frame) session)
           (eikonal.editor.base::maybe-enable-chat-transcript-surface frame))
         (sleep 0.3)
         (let* ((surface (eikonal.editor.base::frame-chat-transcript-surface-pane frame))
                (old (eikonal.editor.base::frame-chat-buffer-pane frame))
                (scroller (eikonal.editor.base::frame-chat-buffer-scroller frame)))
           (check "surface 已激活"
                  (eikonal.editor.base::frame-chat-transcript-surface-active-p frame))
           (check "旧窗格被换下（不在 viewport 里叠着）"
                  (and old
                       (null (ignore-errors (eikonal.clim:sheet-parent old)))
                       (not (member old
                                    (ignore-errors
                                      (eikonal.clim:sheet-children scroller))))))
           (check "surface 在同一个 scroller 子树里"
                  (and surface
                       (let ((parent (ignore-errors
                                       (eikonal.clim:sheet-parent surface))))
                         (loop repeat 5
                               while parent
                               thereis (eq parent scroller)
                               do (setf parent
                                        (ignore-errors
                                          (eikonal.clim:sheet-parent parent)))))))
           (check "surface 默认跟底"
                  (eikonal.editor.base::chat-transcript-surface-follow-p surface))
           (let ((before (eikonal.editor.base::chat-transcript-surface-document frame)))
             (eikonal.chat:chat-append-message session :assistant "second message")
             (let ((eikonal.clim:*application-frame* frame))
               (eikonal.editor.base::chat-transcript-surface-refresh frame))
             (let ((after (eikonal.editor.base::chat-transcript-surface-document frame)))
               (check "新消息后 surface document 更新"
                      (and after
                           (search "second message"
                                   (eikonal.document:document-plain-text after))))))))
         ;; 模型提问：问题卡片本来就是会话里的一条消息，surface 看得见；这一节验的是
         ;; 「高亮在哪一行」—— 旧的自绘窗格按输出记录画框，surface 要把它接成 document
         ;; 末尾的临时节点（见 CHAT-QUESTION-CHOICE-NODES）。
         (let* ((question '(:question "吃什么？" :header "午饭"
                            :options #((:label "面") (:label "饭") (:label "随便"))))
                (pending (eikonal.editor.base::%make-pending-question
                          (list :questions (vector question))))
                (choice (eikonal.editor.base::%make-question-choice
                         question '("面" "饭" "随便")))
                (document-text
                  (lambda ()
                    (let ((document
                            (eikonal.editor.base::chat-transcript-surface-document
                             frame)))
                      (and document
                           (eikonal.document:document-plain-text document))))))
           (setf (eikonal.editor.base::pending-question-choice pending) choice
                 (eikonal.editor.base::frame-user-question frame) pending)
           (let ((text (funcall document-text)))
             (check "提问时 surface document 里有选择框"
                    (and text (search "▸ 1. 面" text))
                    text)
             (check "选项都在框里"
                    (and text (search "2. 饭" text) (search "3. 随便" text)))
             (check "「自己写…」那一行也在"
                    (and text (search "自己写…" text))))
           (eikonal.editor.base::question-choice-move choice 1)
           (let ((text (funcall document-text)))
             (check "高亮跟着挪到第二行"
                    (and text (search "▸ 2. 饭" text))
                    text))
           (setf (eikonal.editor.base::pending-question-choice pending) nil)
           (let ((text (funcall document-text)))
             (check "答完框就收掉（document 里不再有 ▸）"
                    (and text (not (search "▸" text))))))
    (ignore-errors (eikonal.clim:frame-exit frame))
    (sleep 0.3)))

(unless (report-audit :label "检查") (uiop:quit 1))
(format t "@@@ CHAT-SURFACE-OK~%")
(finish-output)
