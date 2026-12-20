;;; OPEN-ANYTHING.LISP --- NY1.2: 多 source 的“open anything”入口。
;;;
;;; 一个 prompt 按顺序挂 buffers/files/commands/symbols/chats 五个 source；每个 source
;;; 自带默认 action。Enter 选当前项后由 CHOOSE-FROM-PROMPT 跑默认 action，不经过
;;; 普通结果回调。source 的筛选/顺序由 prompt-session 负责，卡片仍用 chooser-card。
;;;
;;; 这里只做“找东西”的 API；命令执行仍走 EXECUTE-FRAME-COMMAND，文件打开走
;;; OPEN-PATH，缓冲区/聊天走各自的 SHOW-* 入口。
(cl:in-package #:eikonal.editor.base)

(defun open-anything-action (name function)
  (list :name name :command function))

(defun open-anything-buffer-suggestions (frame)
  ; swallow-ok: open-anything 候选/建议 UI；失败回落到更小/空候选集
  (loop for buffer in (ignore-errors (eikonal.clim.esa.frame:buffers frame))
        for name = (with-noted-errors () (eikonal.clim.esa.utils:name buffer))
        ; swallow-ok: open-anything 候选/建议 UI；失败回落到更小/空候选集
        for path = (ignore-errors (buffer-filepath buffer))
        ; swallow-ok: open-anything 候选/建议 UI；失败回落到更小/空候选集
        unless (eq buffer (ignore-errors (frame-chat-input-buffer frame)))
          collect (make-suggestion
                   :value buffer
                   :label (or name "(unnamed)")
                   :description (and path (namestring path))
                   :kind :buffer)))

(defun open-anything-buffer-source (frame)
  (make-prompt-source
   :name "Buffers" :kind :buffers
   :items (open-anything-buffer-suggestions frame)
   :actions (list
             (open-anything-action
              "Switch buffer"
              (lambda (values session)
                (declare (ignore session))
                (let ((buffer (first values)))
                  (when buffer
                    (show-buffer buffer *application-frame*))))))))

(defun open-anything-directory (frame)
  (let* ((document (and frame
                        (eikonal.editor.platform:platform-current-document frame)))
         ; swallow-ok: open-anything 候选/建议 UI；失败回落到更小/空候选集
         (path (and document (ignore-errors (base:document-pathname document))))
         (file (and path (uiop:file-pathname-p path) path))
         (directory (and file (uiop:pathname-directory-pathname file))))
    (or directory (uiop:getcwd))))

(defun open-anything-file-suggestions (frame)
  ; swallow-ok: open-anything 候选/建议 UI；失败回落到更小/空候选集
  (ignore-errors
    (let* ((directory (open-anything-directory frame))
           (files (uiop:directory-files directory))
           (subdirs (uiop:subdirectories directory))
           (entries (sort (append subdirs files)
                          #'string-lessp
                          :key #'namestring)))
      (loop for path in entries
            for index from 0
            when (< index 200)
              collect (make-suggestion
                       :value path
                       :label (or (file-namestring path) (namestring path))
                       :description (namestring path)
                       :kind (if (uiop:directory-pathname-p path) :directory :file))))))

(defun open-anything-file-source (frame)
  (make-prompt-source
   :name "Files" :kind :files
   :items (open-anything-file-suggestions frame)
   :actions (list
             (open-anything-action
              "Open file"
              (lambda (values session)
                (declare (ignore session))
                (let ((path (first values)))
                  (when path
                    (open-path (namestring path)))))))))

(defun open-anything-command-suggestions (frame)
  ; swallow-ok: open-anything 候选/建议 UI；失败回落到更小/空候选集
  (ignore-errors
    ; swallow-ok: open-anything 候选/建议 UI；失败回落到更小/空候选集
    (let* ((table (or (ignore-errors
                        (eikonal.clim.esa.frame:find-applicable-command-table frame))
                      ; swallow-ok: open-anything 候选/建议 UI；失败回落到更小/空候选集
                      (ignore-errors
                        (eikonal.clim:find-command-table 'global-table :errorp nil)))))
      (when table
        (loop for (display-name . command) in (command-line-entries-of-table table)
              collect (make-suggestion
                       :value command
                       :label display-name
                       :description (or (and (fboundp command)
                                             (documentation command 'function))
                                        "")
                       :kind :command))))))

(defun open-anything-command-source (frame)
  (make-prompt-source
   :name "Commands" :kind :commands
   :items (open-anything-command-suggestions frame)
   :actions (list
             (open-anything-action
              "Execute command"
              (lambda (values session)
                (declare (ignore session))
                (let* ((command (first values))
                       (pane (eikonal.clim:frame-standard-input *application-frame*)))
                  (when command
                    (multiple-value-bind (arguments cancelled-p)
                        (read-command-arguments pane command)
                      (unless cancelled-p
                        (eikonal.clim:execute-frame-command
                         *application-frame* (cons command arguments)))))))))))

(defun open-anything-symbol-suggestions ()
  ; swallow-ok: open-anything 候选/建议 UI；失败回落到更小/空候选集
  (ignore-errors
    (when (fboundp 'help-symbol-name-candidates)
      (let ((names (help-symbol-name-candidates)))
        (loop for name in names
              for index from 0
              when (< index 500)
                collect (make-suggestion
                         :value name
                         :label name
                         :description ""
                         :kind :symbol))))))

(defun open-anything-symbol-source ()
  (let ((cache nil))
    (make-prompt-source
     :name "Symbols" :kind :symbols
     :items nil
     ;; 符号候选量大，放后台线程取；取到后本 session 内复用，结果回来由 session 的
     ;; generation 过滤，frame 线程刷新。
     :fetcher (lambda (input then)
                (declare (ignore input))
                (if cache
                    (funcall then cache)
                    (sb-thread:make-thread
                     (lambda ()
                       (handler-case
                           (let ((items (open-anything-symbol-suggestions)))
                             (setf cache items)
                             (funcall then items))
                         (error (condition)
                           (funcall then nil condition))))
                     :name "open-anything symbols")))
     :actions (list
               (open-anything-action
                "Describe symbol"
                (lambda (values session)
                  (declare (ignore session))
                  (when (and (first values)
                             (fboundp 'help-find-symbol)
                             (fboundp 'help-show-topic))
                    (let ((symbol (help-find-symbol (first values))))
                      (when symbol
                        (help-show-topic (list :symbol symbol)))))))))))

(defun open-anything-chat-suggestions ()
  ; swallow-ok: open-anything 候选/建议 UI；失败回落到更小/空候选集
  (loop for session in (ignore-errors (eikonal.chat:all-chat-sessions))
        ; swallow-ok: open-anything 候选/建议 UI；失败回落到更小/空候选集
        for folder = (ignore-errors (eikonal.chat:chat-session-folder session))
        collect (make-suggestion
                 :value session
                 ; swallow-ok: open-anything 候选/建议 UI；失败回落到更小/空候选集
                 :label (or (ignore-errors
                              (eikonal.chat:chat-session-display-title session))
                            ; swallow-ok: open-anything 候选/建议 UI；失败回落到更小/空候选集
                            (ignore-errors (eikonal.chat:chat-session-id session))
                            "chat")
                 :description (if folder (format nil "~a" folder) "")
                 :kind :chat)))

(defun open-anything-chat-source ()
  (make-prompt-source
   :name "Chats" :kind :chats
   :items (open-anything-chat-suggestions)
   :actions (list
             (open-anything-action
              "Open chat"
              (lambda (values session)
                (declare (ignore session))
                (let ((target (first values)))
                  (when target
                    (let ((frame *application-frame*))
                      (when (eikonal.chat:switch-chat-session target)
                        (eikonal.editor.chat:show-chat-session frame target))))))))))

(defun make-open-anything-session (frame)
  (let ((sheet (and frame (typep frame 'eikonal)
                    (eikonal.clim:frame-top-level-sheet frame))))
    (make-prompt-session
     :sources (list (open-anything-file-source frame)
                    (open-anything-buffer-source frame)
                    (open-anything-command-source frame)
                    (open-anything-symbol-source)
                    (open-anything-chat-source))
     :dispatch (when sheet
                 (lambda (thunk)
                   (eikonal.clim:queue-function-event sheet thunk)))
     :callback (lambda (values cancelled)
                 (declare (ignore values cancelled))))))

(define-user-command (open-anything
                      :name "Open anything"
                      :command-table global-table
                      :safety :read
                      :approval :never
                      :undo-group nil)
    ()
  "一个 prompt 同时列出 files/buffers/commands/symbols/chats；Enter 跑该 source 的默认 action。"
  (let* ((frame eikonal.clim:*application-frame*)
         (session (make-open-anything-session frame)))
    (unless (choose-from-prompt session
                                :eyebrow "Open"
                                :title "Open anything"
                                :filter-p t)
      (display-message "没有可用的选择框。")))
  )
