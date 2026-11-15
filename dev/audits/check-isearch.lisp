;;; 审计：C-s / C-r 字面量增量搜索（仿 Emacs）。
;;;
;;;   * 空聊天输入框：搜对话历史可见行，命中把面板光标/页偏移挪过去；
;;;   * 输入框有字：在输入框缓冲区里搜；C-s / C-r 下一个 / 上一个，Backspace 删查询，
;;;     Return 接受，C-g / Esc 取消回原位。
;;;
;;; 用离屏 SDL 窗口跑：读键走命令循环的 READ-GESTURE，和真窗口同一条路。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load check-isearch.lisp
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-gui.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(setf (uiop:getenv "EIKONAL_STATE_DIR") "/tmp/eikonal-isearch-audit/")
(handler-bind ((warning #'muffle-warning)) (ql:quickload "eikonal.editor" :silent t))

(defparameter *frame* nil)
(eikonal.clim.sys:make-process
 (lambda ()
   (setf *frame* (eikonal.clim:make-application-frame 'eikonal.editor.base::eikonal))
   (eikonal.clim:run-frame-top-level *frame*))
 :name "isearch-audit")

(wait-until (lambda () (typep *frame* 'eikonal.clim:application-frame)) :seconds 30)
(sleep 2)

(let ((session (eikonal.chat:make-chat-session)))
  (eikonal.chat:chat-append-message session :user "alpha one" :kind :text)
  (eikonal.chat:chat-append-message session :assistant "beta two" :kind :text)
  (eikonal.chat:chat-append-message session :user "gamma alpha" :kind :text)
  (eikonal.chat:chat-append-message session :assistant "delta four" :kind :text)
  (eikonal.editor.base::show-chat-session *frame* session))

(defun push-key (char &optional (modifier-state 0))
  (eikonal.clim:distribute-event
   (eikonal.clim:find-port)
   (make-instance 'eikonal.clim:key-press-event
                  :sheet (eikonal.clim:frame-top-level-sheet *frame*)
                  :x 0 :y 0 :modifier-state modifier-state
                  :key-name (intern (string-upcase (string char)) :keyword)
                  :key-character char)))
(defun push-control (char)
  (push-key char eikonal.clim.internals::+control-key+))
(defun push-string (string)
  (loop for char across string
        do (push-key char) (sleep 0.05)))
(defun push-return ()
  (push-key #\Return))
(defun push-escape ()
  (push-key #\Escape))

(defun document-message-at-point ()
  "聊天 surface 上光标所在的那条消息（摊平投影按 :MESSAGE 属性反查）。"
  (let* ((pane (eikonal.editor.base::frame-chat-transcript-surface-pane *frame*))
         (document-session (and pane
                                (eikonal.editor.base:document-surface-session pane)))
         (document (and document-session
                        (eikonal.base:session-document document-session)))
         (session (eikonal.editor.base::frame-chat-session *frame*)))
    (when (and document session)
      (multiple-value-bind (message role)
          (eikonal.chat:chat-flat-message-at-position
           document (eikonal.editor.base:document-surface-caret pane))
        (declare (ignore role))
        (and message (nth message (eikonal.chat:chat-session-messages session)))))))

(defun input-column ()
  (eikonal.text.editing:cursor-column
   (eikonal.text.editing:point (eikonal.editor.base::frame-chat-input-buffer *frame*))))

(defun set-input (text)
  (eikonal.editor.base::chat-input-set-text
   (eikonal.editor.base::frame-chat-input-buffer *frame*) text *frame*)
  (eikonal.editor.base::chat-input-focus *frame*)
  (sleep 0.2))

(defun control-bound-p (char command)
  (let ((found nil))
    (eikonal.clim:map-over-command-table-keystrokes
     (lambda (menu-name keystroke item)
       (declare (ignore menu-name))
       (when (equal keystroke (list char :control))
         (setf found (and (eq (eikonal.clim:command-menu-item-type item) :command)
                          (first (eikonal.clim:command-menu-item-value item))))))
     (eikonal.clim:find-command-table 'eikonal.editor.base::global-table))
    (eq found command)))

;;; 1. 绑定存在
(check "C-s 绑到 isearch-forward"
       (control-bound-p #\s 'eikonal.editor.base::isearch-forward))
(check "C-r 绑到 isearch-backward"
       (control-bound-p #\r 'eikonal.editor.base::isearch-backward))

;;; 2. 空输入框 C-s：搜历史
(eikonal.editor.base::chat-input-focus *frame*)
(sleep 0.2)
(push-control #\s)
(sleep 0.2)
(push-string "alpha")
(sleep 0.2)
(push-return)
(wait-until (lambda () (eikonal.editor.base::frame-chat-transcript-active *frame*)) :seconds 5)
(check "空输入框 C-s 搜到 alpha 的历史行"
       (let ((message (document-message-at-point)))
         (and message
              (search "alpha" (eikonal.chat:chat-message-text message))))
       (and (document-message-at-point)
            (eikonal.chat:chat-message-text (document-message-at-point))))

;;; 3. 对话面板里 C-r 反向搜 beta
(push-control #\r)
(sleep 0.2)
(push-string "beta")
(sleep 0.2)
(push-return)
(sleep 0.3)
(check "C-r 反向搜到 beta 的历史行"
       (let ((message (document-message-at-point)))
         (and message
              (search "beta" (eikonal.chat:chat-message-text message))))
       (and (document-message-at-point)
            (eikonal.chat:chat-message-text (document-message-at-point))))

;;; 4. C-g 取消：回输入框，不改输入
(eikonal.editor.base::chat-input-focus *frame*)
(sleep 0.2)
(push-control #\s)
(sleep 0.2)
(push-string "zzz")
(sleep 0.2)
(push-control #\g)
(sleep 0.3)
(check "C-g 取消历史搜索后回到空输入框"
       (and (eikonal.editor.base::frame-chat-input-active *frame*)
            (zerop (length (eikonal.base:buffer-text
                            (eikonal.editor.base::frame-chat-input-buffer *frame*))))))

;;; 5. 输入框有字：C-s 在输入框里搜
(set-input "xx alpha yy alpha zz")
(push-control #\s)
(sleep 0.2)
(push-string "alpha")
(sleep 0.2)
(check "输入框 C-s 第一次命中第一个 alpha（列 3）"
       (= 3 (input-column))
       (format nil "col=~s" (input-column)))
(let ((pane (eikonal.editor.base::frame-chat-input *frame*)))
  (check "输入框 C-s 命中处有选区（surface 的 isearch 装饰）"
         (and (eikonal.editor.base:document-surface-session pane)
              (eikonal.editor.base:document-surface-selection pane))))
(push-control #\s)
(sleep 0.2)
(check "C-s 再按一次命中第二个 alpha（列 12）"
       (= 12 (input-column))
       (format nil "col=~s" (input-column)))
(push-control #\r)
(sleep 0.2)
(check "C-r 回到前一个 alpha（列 3）"
       (= 3 (input-column))
       (format nil "col=~s" (input-column)))
(push-return)
(sleep 0.2)
(let ((pane (eikonal.editor.base::frame-chat-input *frame*)))
  (check "接受搜索后光标停在命中处（surface 光标，不再有行内装饰）"
         (and (eikonal.editor.base:document-surface-session pane)
              (= 3 (eikonal.document:document-position-offset
                    (eikonal.editor.base:document-surface-caret pane))))))

;;; 6. Backspace 删查询
(set-input "xx alpha yy")
(push-control #\s)
(sleep 0.2)
(push-string "alphax")
(sleep 0.2)
(push-key #\Backspace)
(sleep 0.2)
(push-return)
(sleep 0.2)
(check "Backspace 删掉查询末字符后仍命中 alpha"
       (= 3 (input-column))
       (format nil "col=~s" (input-column)))

;;; 7. Esc 取消：光标回到搜索前的位置
(set-input "xx alpha yy")
(push-control #\s)
(sleep 0.2)
(push-string "alpha")
(sleep 0.2)
(push-escape)
(sleep 0.3)
(check "Esc 取消后光标回到搜索前（列 11）"
       (= 11 (input-column))
       (format nil "col=~s" (input-column)))

;;; ---------------------------------------------------------------------------
;;; surface 上的查询替换（K6）：对 session 的 document 纯文本替换
;;; ---------------------------------------------------------------------------

(let* ((buffer (eikonal.base:make-empty-standard-buffer))
       (session (eikonal.base:make-buffer-document-session
                 buffer :mode (eikonal.base:find-mode "text-mode"))))
  (eikonal.text.editing:insert-items (eikonal.text.editing:point buffer)
                                     "foo bar foo baz")
  (let ((count (eikonal.editor.base::query-replace-session
                session "foo" "qux"
                (lambda (match) (declare (ignore match)) :all))))
    (check "surface 上 :ALL 替换了 2 处" (= count 2) (format nil "count=~s" count))
    (check "surface 替换后正文"
           (string= (eikonal.base:buffer-text buffer) "qux bar qux baz")
           (eikonal.base:buffer-text buffer)))
  (check "surface 上 :YES 只换一处"
         (= 1 (eikonal.editor.base::query-replace-session
               session "bar" "BAR"
               (lambda (match) (declare (ignore match)) :yes))))
  (check "surface 替换后正文（第二处）"
         (string= (eikonal.base:buffer-text buffer) "qux BAR qux baz"))
  (check "surface 上 :NO 不换"
         (zerop (eikonal.editor.base::query-replace-session
                 session "baz" "B"
                 (lambda (match) (declare (ignore match)) :no)))))

(let ((buffer (eikonal.base:make-empty-standard-buffer)))
  (eikonal.text.editing:insert-items
   (eikonal.text.editing:point buffer) "foo foo foo")
  (let ((answers (list :yes :no :yes)))
    (check "query-replace y/n/y"
           (= 2 (eikonal.editor.base::query-replace-buffer
                 buffer "foo" "bar"
                 (lambda (match)
                   (declare (ignore match))
                   (pop answers))))
           (eikonal.base:buffer-text buffer))
    (check "query-replace 结果 bar foo bar"
           (string= (eikonal.base:buffer-text buffer) "bar foo bar")
           (eikonal.base:buffer-text buffer))))

(let ((buffer (eikonal.base:make-empty-standard-buffer)))
  (eikonal.text.editing:insert-items
   (eikonal.text.editing:point buffer) "foo1 foo2")
  (check "regexp query-replace 分组替换"
         (= 2 (eikonal.editor.base::regexp-query-replace-buffer
               buffer "foo(\\d)" "bar\\1"
               (lambda (match) (declare (ignore match)) :all)))
         (eikonal.base:buffer-text buffer))
  (check "regexp 替换结果 bar1 bar2"
         (string= (eikonal.base:buffer-text buffer) "bar1 bar2")
         (eikonal.base:buffer-text buffer)))

;; 2026-11-16 回归：surface 上的 M-r 从光标处开始，不是文档开头。
(let* ((buffer (eikonal.base:make-text-buffer-from-string "one two one"))
       (session (eikonal.base:make-document-session buffer :backend :buffer)))
  (setf (eikonal.base:view-state-caret (eikonal.base:session-view-state session))
        (eikonal.document:make-document-position 0 8))
  (check "M-r 的起点取光标处的扁平偏移"
         (= 8 (eikonal.editor.base::%query-replace-session-start session))
         (format nil "~s" (eikonal.editor.base::%query-replace-session-start session)))
  (let ((count (eikonal.editor.base::query-replace-session
                session "one" "X"
                (lambda (match) (declare (ignore match)) :all)
                :start (eikonal.editor.base::%query-replace-session-start session))))
    (check "M-r 只替换光标之后的那一处"
           (and (= 1 count)
                (string= (eikonal.base:buffer-text buffer) "one two X"))
           (format nil "~d ~s" count (eikonal.base:buffer-text buffer)))))

;; 2026-11-16 审查 §3.5：smart-case —— query 全小写时不分大小写，含大写才区分。
(check "isearch：小写 query 不分大小写"
       (= 0 (eikonal.editor.base::isearch-search-forward "foo Foo" "foo" 0)))
(check "isearch：含大写 query 区分大小写"
       (= 4 (eikonal.editor.base::isearch-search-forward "foo Foo" "Foo" 0)))

(let ((buffer (eikonal.base:make-text-buffer-from-string "Foo foo Foo")))
  (eikonal.editor.base::query-replace-buffer
   buffer "Foo" "X" (lambda (match) (declare (ignore match)) :all))
  (check "M-r：含大写 query 只替换同大小写"
         (string= "X foo X" (eikonal.base:buffer-text buffer))
         (eikonal.base:buffer-text buffer)))

(let ((buffer (eikonal.base:make-text-buffer-from-string "Foo foo Foo")))
  (eikonal.editor.base::query-replace-buffer
   buffer "foo" "X" (lambda (match) (declare (ignore match)) :all))
  (check "M-r：小写 query 替换所有大小写"
         (string= "X X X" (eikonal.base:buffer-text buffer))
         (eikonal.base:buffer-text buffer)))

(let ((buffer (eikonal.base:make-text-buffer-from-string "Foo foo Foo")))
  (eikonal.editor.base::regexp-query-replace-buffer
   buffer "Foo" "X" (lambda (match) (declare (ignore match)) :all))
  (check "M-q：含大写 regexp 只替换同大小写"
         (string= "X foo X" (eikonal.base:buffer-text buffer))
         (eikonal.base:buffer-text buffer)))

(let ((buffer (eikonal.base:make-text-buffer-from-string "Foo foo Foo")))
  (eikonal.editor.base::regexp-query-replace-buffer
   buffer "foo" "X" (lambda (match) (declare (ignore match)) :all))
  (check "M-q：小写 regexp 替换所有大小写"
         (string= "X X X" (eikonal.base:buffer-text buffer))
         (eikonal.base:buffer-text buffer)))

(format t "~&@@@ 通过 ~a，失败数 = ~a~%@@@ DONE~%" (- *checks* *failures*) *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
