;;; check-chat-reference-fold.lisp --- C-, 引用在输入框和消息里的缩略显示。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --disable-debugger \
;;;     --load dev/probes/check-chat-reference-fold.lisp
;;;
;;; 引用正文仍是 document 文本（模型收到的消息不变）；用户正文投影在定位行末
;;; 追加一个 toggle 小块，鼠标点击展开/收起 `> 原文`。
(cl:in-package #:cl-user)

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen"
      (uiop:getenv "EIKONAL_AUTOSAVE") "0"
      (uiop:getenv "EIKONAL_RUN") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.markdown" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defvar *check-stream* *standard-output*)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format *check-stream* "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  (finish-output *check-stream*)
  ok)

(defparameter *reference*
  (format nil "@foo.lisp (buffer) 12:5 [3, 20]~%> (defun f (x)~%>   (+ x 1))~%"))

;;; --- 纯层：用户消息投影出 toggle + 结束哨兵，正文节点不变 ------------------------
(let* ((message (eikonal.chat:make-chat-message :user *reference*))
       (nodes (eikonal.chat::message-node-children message))
       (toggles (remove-if-not
                 (lambda (node)
                   (and (eq (eikonal.document:node-kind node) :inline-object)
                        (eikonal.chat:chat-reference-toggle-p
                         (eikonal.document:node-object node))))
                 nodes))
       (enders (remove-if-not
                (lambda (node)
                  (and (eq (eikonal.document:node-kind node) :inline-object)
                       (eikonal.chat:chat-reference-end-marker-p
                        (eikonal.document:node-object node))))
                nodes))
       (quotes (remove-if-not
                (lambda (node)
                  (and (eq (eikonal.document:node-kind node) :block)
                       (eq (eikonal.document:node-block-kind node) :quote)))
                nodes)))
  (check "消息投影有一个引用 toggle 与一个结束哨兵"
         (and (= 1 (length toggles)) (= 1 (length enders))))
  (check "引用正文两个 quote 块仍保留"
         (= 2 (length quotes)))
  (check "toggle 上的行数是 2"
         (= 2 (eikonal.chat:chat-reference-toggle-line-count
               (eikonal.document:node-object (first toggles)))))
  (let* ((document (eikonal.document:make-simple-document :nodes nodes))
         (state (eikonal.fold:make-fold-state :test #'equal :weakness nil))
         (toggle-id (eikonal.chat:chat-reference-toggle-id
                     (eikonal.document:node-object (first toggles))))
         (key (eikonal.chat:chat-reference-fold-key toggle-id)))
    (setf (eikonal.fold:fold-expanded-p state key) t)
    (multiple-value-bind (hidden ranges)
        (eikonal.editor.base::block-fold-hidden-nodes document state)
      (declare (ignore ranges))
      (check "折着时隐藏定位行后的正文（换行 + 两个 quote 块 + 结束哨兵）"
             (= 5 (hash-table-count hidden)))
      (check "toggle 不被隐藏、结束哨兵在折叠区间内"
             (and (not (gethash (first toggles) hidden))
                  (gethash (first enders) hidden)))))
  ;; 投影首次进入 transcript 时，sync 会把引用记成折着。
  (let* ((document (eikonal.document:make-simple-document :nodes nodes))
         (session (eikonal.editor.surface:make-read-only-session document))
         (object (eikonal.document:node-object (first toggles)))
         (key (eikonal.chat:chat-reference-fold-key
               (eikonal.chat:chat-reference-toggle-id object))))
    (eikonal.editor.chat::sync-chat-reference-folds document session)
    (check "transcript 投影同步后引用默认折着"
           (eikonal.fold:fold-expanded-p
            (eikonal.editor.base:block-fold-state session) key))))

;;; --- GUI：输入框追加后在 toggle 上翻折叠状态 -------------------------------------
(defvar *frame* nil)
(defvar *process* nil)
(defun wait-until (predicate &key (seconds 20))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(defun start-frame ()
  (setf *process*
        (eikonal.clim.sys:make-process
         (lambda ()
           (setf *frame* (eikonal.editor.api:make-editor-frame))
           (eikonal.clim:run-frame-top-level *frame*))
         :name "chat reference fold probe"))
  (and (wait-until (lambda () (and *frame*
                                   (eikonal.editor.api:editor-window *frame*))))
       (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))

(unwind-protect
     (progn
       (check "offline editor frame 起来" (start-frame))
       (when *frame*
         (eikonal.editor.platform:editor-call-on-frame
          *frame*
          (lambda ()
            (let* ((buffer (eikonal.editor.base:frame-chat-input-buffer *frame*))
                   (pane (eikonal.editor.base:frame-chat-input *frame*))
                   (session (eikonal.editor.surface:document-surface-session pane)))
              (eikonal.editor.chat::chat-input-clear buffer)
              (eikonal.editor.chat::chat-input-append-reference
               buffer *reference* *frame*)
              (let* ((document (eikonal.base:session-document session))
                     (toggle (loop for i below (eikonal.document:document-node-count document)
                                   for node = (eikonal.document:document-node-at document i)
                                   when (and (eq (eikonal.document:node-kind node) :inline-object)
                                             (eikonal.chat:chat-reference-toggle-p
                                              (eikonal.document:node-object node)))
                                     return (eikonal.document:node-object node)))
                     (id (and toggle (eikonal.chat:chat-reference-toggle-id toggle)))
                     (state (eikonal.editor.base:block-fold-state session))
                     (key (and id (eikonal.chat:chat-reference-fold-key id)))
                     (rendered (eikonal.document:document-rendered-text document)))
                (check "输入框里有引用 toggle" (not (null toggle)))
                (check "发送文本仍带完整引用，且不含 toggle 文案"
                       (and (search "@foo.lisp (buffer) 12:5 [3, 20]" rendered)
                            (search "> (defun f (x)" rendered)
                            (search ">   (+ x 1))" rendered)
                            (null (search "引用" rendered))))
                (check "输入框的引用默认折着"
                       (and key (eikonal.fold:fold-expanded-p state key)))
                (multiple-value-bind (hidden)
                    (eikonal.editor.base::block-fold-hidden-nodes document state)
                (check "输入框里折着时隐藏两行引用正文与结束哨兵"
                         (= 5 (hash-table-count hidden))))
                (when toggle
                  (eikonal.typesetting.clim:inline-object-mouse-up
                   toggle pane 0 0 :left)
                  (check "点击 toggle 后展开"
                         (and key (not (eikonal.fold:fold-expanded-p state key))))
                  (eikonal.typesetting.clim:inline-object-mouse-up
                   toggle pane 0 0 :left)
                  (check "再点一次又折起"
                         (and key (eikonal.fold:fold-expanded-p state key))))))
            nil)
          :seconds 60)))
  (when *frame* (ignore-errors (eikonal.clim:frame-exit *frame*)))
  (when *process* (ignore-errors (eikonal.clim.sys::destroy-process *process*))))

(format t "~&@@@ CHAT-REFERENCE-FOLD：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(sb-ext:quit :unix-status (if (zerop *failures*) 0 1))
