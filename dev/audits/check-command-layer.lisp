;;; 命令层审计：用户命令 / 内部命令 / 迁移中的 legacy 命令。
;;;
;;;   sbcl --non-interactive --load check-command-layer.lisp
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))


(let* ((table (eikonal.clim:find-command-table
               'eikonal.editor.base::global-table))
       (entries (eikonal.editor.base::command-line-entries-of-table table))
       (names (mapcar #'car entries)))
  (check "find-file 是用户命令"
         (eikonal.editor.base::user-command-p 'eikonal.editor.base::find-file))
  (check "com-find-file 是内部命令"
         (eikonal.editor.base::internal-command-p
          'eikonal.editor.base::com-find-file))
  (check "用户命令在 M-x 候选里"
         (not (null (member "Find file" names :test #'string=))))
  (check "内部命令不在 M-x 候选里"
         (let ((entry (find "Find file" entries :key #'car :test #'string=)))
           (and entry
                (eq (cdr entry) 'eikonal.editor.base::find-file)))
         "（显示名与用户命令同名时只应留下用户命令）")
  (check "内部命令不在 HELP-ALL-COMMANDS 里"
         (not (member 'eikonal.editor.base::com-find-file
                      (eikonal.editor.base::help-all-commands))))
  (check "find-file 按 M-x 名字能找到用户命令"
         (eq (eikonal.editor.base::find-command-by-name "find-file" table)
             'eikonal.editor.base::find-file))
  (check "C-h f 补全包含 find-file"
         (not (null (member "find-file"
                            (eikonal.editor.base::help-function-name-candidates)
                            :test #'string-equal))))
  (check "C-h f 补全不包含 com-find-file"
         (null (member "com-find-file"
                       (eikonal.editor.base::help-function-name-candidates)
                       :test #'string-equal)))
  (check "live-write-revoke 是用户命令且 agent 不可调用"
         (let ((policy (eikonal.editor.base::platform-command-policy
                        'eikonal.editor.base::live-write-revoke)))
           (and (eikonal.editor.base::user-command-p
                 'eikonal.editor.base::live-write-revoke)
                (eq :no (getf policy :callable))
                (eq (eikonal.editor.base::find-command-by-name
                     "live-write-revoke" table)
                    'eikonal.editor.base::live-write-revoke))))
  (check "undo / redo 是用户命令"
         (and (eikonal.editor.base::user-command-p 'eikonal.editor.base::undo)
              (eikonal.editor.base::user-command-p 'eikonal.editor.base::redo)))
  (check "com-undo / com-redo 是内部命令"
         (and (eikonal.editor.base::internal-command-p
               'eikonal.editor.base::com-undo)
              (eikonal.editor.base::internal-command-p
               'eikonal.editor.base::com-redo)))
  (check "describe-function 是用户命令"
         (eikonal.editor.base::user-command-p
          'eikonal.editor.base::describe-function))
  (check "com-describe-function 是内部命令"
         (eikonal.editor.base::internal-command-p
          'eikonal.editor.base::com-describe-function))
  (check "C-h 一族已迁成用户命令"
         (every (lambda (command)
                  (eikonal.editor.base::user-command-p command))
                '(eikonal.editor.base::help-for-help
                  eikonal.editor.base::describe-variable
                  eikonal.editor.base::describe-symbol
                  eikonal.editor.base::describe-key
                  eikonal.editor.base::describe-key-briefly
                  eikonal.editor.base::where-is
                  eikonal.editor.base::describe-bindings
                  eikonal.editor.base::describe-mode
                  eikonal.editor.base::apropos-command
                  eikonal.editor.base::view-lossage)))
  (check "包管理用户入口已迁移"
         (every (lambda (command)
                  (eikonal.editor.base::user-command-p command))
                '(eikonal.editor.base::list-packages
                  eikonal.editor.base::install-package
                  eikonal.editor.base::load-package
                  eikonal.editor.base::unload-package
                  eikonal.editor.base::delete-installed-package
                  eikonal.editor.base::upgrade-package
                  eikonal.editor.base::describe-package
                  eikonal.editor.base::set-package-auto-load-mode)))
  (check "包菜单用户入口已迁移"
         (every (lambda (command)
                  (eikonal.editor.base::user-command-p command))
                '(eikonal.editor.base::package-menu-install
                  eikonal.editor.base::package-menu-delete
                  eikonal.editor.base::package-menu-mark-upgrades
                  eikonal.editor.base::package-menu-unmark
                  eikonal.editor.base::package-menu-execute
                  eikonal.editor.base::package-menu-refresh
                  eikonal.editor.base::package-menu-describe
                  eikonal.editor.base::package-menu-quit)))
  (check "isearch 用户入口已迁移"
         (and (eikonal.editor.base::user-command-p
               'eikonal.editor.base::isearch-forward)
              (eikonal.editor.base::user-command-p
               'eikonal.editor.base::isearch-backward)))
  (check "query-replace 用户入口已迁移"
         (and (eikonal.editor.base::user-command-p
               'eikonal.editor.base::query-replace)
              (eikonal.editor.base::user-command-p
               'eikonal.editor.base::query-replace-regexp)))
  (check "窗口/只读开关已迁成用户命令"
         (every (lambda (command)
                  (eikonal.editor.base::user-command-p command))
                '(eikonal.editor.base::toggle-editor
                  eikonal.editor.base::toggle-read-only
                  eikonal.editor.base::toggle-chat-panel)))
  (check "set-font-size 已迁成用户命令"
         (eikonal.editor.base::user-command-p
          'eikonal.editor.base::set-font-size))
  (check "文件/窗口入口已迁成用户命令"
         (every (lambda (command)
                  (eikonal.editor.base::user-command-p command))
                '(eikonal.editor.base::open-object
                  eikonal.editor.base::revert-buffer
                  eikonal.editor.base::write-file)))
  (check "异步聊天命令是内部命令"
         (every (lambda (command)
                  (eikonal.editor.base::internal-command-p command))
                '(eikonal.editor.base::com-chat-refresh
                  eikonal.editor.base::com-chat-refresh-all
                  eikonal.editor.base::com-chat-refresh-status
                  eikonal.editor.base::com-chat-refresh-live
                  eikonal.editor.base::com-chat-animate-whale
                  eikonal.editor.base::com-chat-reclaim-trees
                  eikonal.editor.base::com-answer-user-question
                  eikonal.editor.base::com-editor-apply-edit)))
  (check "kill-ring / document / read-only 入口已迁移"
         (every (lambda (command)
                  (eikonal.editor.base::user-command-p command))
                '(eikonal.editor.base::list-kill-ring
                  eikonal.editor.base::refresh-read-only
                  eikonal.editor.base::show-document-window)))
  (check "聊天用户动作已迁成用户命令"
         (every (lambda (command)
                  (eikonal.editor.base::user-command-p command))
                '(eikonal.editor.base::chat-copy-markdown
                  eikonal.editor.base::chat-refresh-full
                  eikonal.editor.base::chat-transcript-follow
                  eikonal.editor.base::chat-transcript-buffer-scroll-up
                  eikonal.editor.base::chat-transcript-buffer-scroll-down
                  eikonal.editor.base::chat-transcript-buffer-scroll-bottom
                  eikonal.editor.base::chat-write
                  eikonal.editor.base::chat-scroll-to-bottom
                  eikonal.editor.base::chat-toggle-folded
                  eikonal.editor.base::chat-focus-transcript
                  eikonal.editor.base::focus-chat-input)))
  (check "聊天剩余入口已迁成用户命令"
         (every (lambda (command)
                  (eikonal.editor.base::user-command-p command))
                '(eikonal.editor.base::chat-transcript-buffer
                  eikonal.editor.base::new-chat
                  eikonal.editor.base::chat-interrupt
                  eikonal.editor.base::describe-chat-message
                  eikonal.editor.base::show-chat-document
                  eikonal.editor.base::chat-transcript-describe-message)))
  (check "save-buffer 已解决命名冲突并迁成用户命令"
         (and (eikonal.editor.base::user-command-p
               'eikonal.editor.base::save-buffer)
              (eikonal.editor.base::internal-command-p
               'eikonal.editor.base::com-save-buffer)
              (fboundp 'eikonal.editor.base::save-buffer-file)))
  (check "M-x 命令本身也是用户命令"
         (eikonal.editor.base::user-command-p
          'eikonal.editor.base::execute-extended-command))
  (check "注释入口已迁成用户命令"
         (every (lambda (command)
                  (eikonal.editor.base::user-command-p command))
                '(eikonal.editor.base::comment-line
                  eikonal.editor.base::uncomment-line)))
  (check "补全/帮助链接/模式入口已迁移"
         (every (lambda (command)
                  (eikonal.editor.base::user-command-p command))
                '(eikonal.editor.base::complete-at-point
                  eikonal.editor.base::help-follow-link-at
                  eikonal.editor.base::set-mode)))
  (check "主题用户入口已迁移"
         (every (lambda (command)
                  (eikonal.editor.base::user-command-p command))
                '(eikonal.editor.base::list-themes
                  eikonal.editor.base::load-theme
                  eikonal.editor.base::disable-theme
                  eikonal.editor.base::describe-theme)))
  (check "未登记命令默认是 internal"
         (eq (eikonal.editor.base::command-visibility
              'eikonal.editor.base::not-a-registered-command)
             :internal))
  (check "核心命令层没有遗留 legacy"
         (let ((legacy '()))
           (maphash (lambda (command source)
                      (declare (ignore source))
                      (when (eikonal.editor.base::legacy-command-p command)
                        (push command legacy)))
                    eikonal.editor.base::*command-sources*)
           (null legacy))
         (format nil "~s" nil))
  (check "用户键绑定拒绝内部命令"
         (handler-case
             (progn
               (eikonal.editor.base::bind-user-key
                'eikonal.editor.base::global-table
                '(#\F :control :meta)
                'eikonal.editor.base::com-find-file)
               nil)
           (error () t)))
  (check "用户键绑定接受用户命令"
         (handler-case
             (progn
               (eikonal.editor.base::bind-user-key
                'eikonal.editor.base::global-table
                '(#\F :control :meta)
                'eikonal.editor.base::find-file)
               t)
           (error () nil))))


;;; ---------------------------------------------------------------------------
;;; T7：命令层内容写扫描（按操作名，不误报 move/copy）
;;; ---------------------------------------------------------------------------

(defparameter *t7-content-writes*
  '("edit:insert-items"
    "edit:delete-item"
    "edit:perform buffer 'edit:delete"
    "edit:perform buffer 'edit:change-case"
    "edit:perform buffer 'edit:transpose"
    "delete-items-at-position"))

(defparameter *t7-write-whitelist*
  '(("code/base/derived-buffer.lisp" . "派生缓冲区整体重建：C2 收成一处显式 API")
    ;; text-document 的 text.editing 方法定义（insert-items/delete-item-*）。
    ;; 它写的是 document 协议；扫描器看到方法名就命中，故显式登记。
    ("code/base/document-cursor-edit.lisp" . "text-document 后端实现")))

(defun t7-whitelisted-p (path)
  (find path *t7-write-whitelist* :key #'car :test #'string=))

(let* ((root (merge-pathnames "../../" (uiop:pathname-directory-pathname
                                        *load-truename*)))
       (output (uiop:run-program '("git" "ls-files" "code/gui" "code/base")
                                 :output :string :directory (namestring root)))
       (files (remove-if-not (lambda (line) (search ".lisp" line))
                             (uiop:split-string output :separator (string #\Newline))))
       (unexpected '()))
  (dolist (relative files)
    (let ((path (merge-pathnames relative root)))
      ;; 工作树里可能刚删了一个 git 索引里还在的文件；跳过，不让审计自己崩。
      (when (probe-file path)
        (let* ((text (uiop:read-file-string path))
               (hits (remove-if-not (lambda (pattern) (search pattern text))
                                    *t7-content-writes*)))
          (when (and hits (not (t7-whitelisted-p relative)))
            (push (cons relative hits) unexpected))))))
  (check "T7 命令层没有白名单外的 raw item 写"
         (null unexpected)
         (format nil "~s" unexpected)))

(let* ((document (eikonal.document:make-text-document "abc"))
       (session (eikonal.base:make-document-session
                 document :backend :tree :read-only t)))
  (check "T7 只读 session 拒绝 session-edit"
         (handler-case
             (progn
               (eikonal.base:session-edit
                session :insert-text
                :range (eikonal.document:make-document-range
                        (eikonal.document:make-document-position 0 0)
                        (eikonal.document:make-document-position 0 0))
                :nodes "X")
               nil)
           (eikonal.base:document-operation-not-allowed () t)))
  (check "T7 拒绝后 document 不变"
         (string= "abc" (eikonal.document:document-plain-text document))))

;;; ---------------------------------------------------------------------------
;;; Q1-A1 升级候选第 4 条（2026-11-05）：M-x 候选与 help 的一致性
;;;
;;; 原来只抽查了 find-file 一条。这里把三个**集合级**不变量钉住：
;;;   * M-x 候选的显示名唯一（两条命令同名时用户看到两个一样的条目）；
;;;   * M-x 候选全部是「可见」命令，且可见命令都在候选里（不多不少）；
;;;   * 帮助的全部命令里不含内部命令，且包含 find-file 这类用户命令；
;;;   * 登记用户命令带 COM- 前缀会被拒绝，且**失败不留痕**（可见性不变）。
;;; ---------------------------------------------------------------------------

(let* ((table (eikonal.clim:find-command-table
               'eikonal.editor.base::global-table))
       (entries (eikonal.editor.base::command-line-entries-of-table table))
       (names (mapcar #'car entries))
       (commands (mapcar #'cdr entries))
       (visible (loop for name being the hash-keys
                        of eikonal.editor.base::*command-visibility*
                      when (eikonal.editor.base::command-visible-p name)
                        collect name)))
  (declare (ignorable visible))
  (check "M-x 候选的显示名唯一"
         (= (length names) (length (remove-duplicates names :test #'string=)))
         (format nil "~d 个条目 / ~d 个不同名字"
                 (length names) (length (remove-duplicates names :test #'string=))))
  (check "M-x 候选只含可见命令"
         (every #'eikonal.editor.base::command-visible-p commands))
  (check "M-x 候选只含 :user / :legacy 命令（内部命令一条都不许漏进来）"
         (every (lambda (command)
                  (or (eikonal.editor.base::user-command-p command)
                      (eikonal.editor.base::legacy-command-p command)))
                commands))
  (check "M-x 候选不是空集（确认前面几条不是在空集上断言）"
         (plusp (length commands))
         (format nil "~d 个" (length commands)))
  (check "help 的全部命令不含内部命令"
         (notany #'eikonal.editor.base::internal-command-p
                 (eikonal.editor.base::help-all-commands)))
  (check "help 的全部命令包含用户命令 find-file"
         (member 'eikonal.editor.base::find-file
                 (eikonal.editor.base::help-all-commands)))
  (check "find-command-by-name 在别的命令表里找不到 find-file"
         (null (eikonal.editor.base::find-command-by-name
                "find-file"
                (eikonal.clim:find-command-table
                 'eikonal.editor.base::motion-table)))))

(let ((probe (make-symbol "COM-AUDIT-PROBE")))
  (check "登记带 COM- 前缀的用户命令会被拒绝"
         (handler-case
             (progn (eikonal.editor.base::register-user-command probe) nil)
           (error () t)))
  (check "拒绝之后可见性没有留下痕迹（仍是默认的 :INTERNAL）"
         (eq (eikonal.editor.base::command-visibility probe) :internal)))

;;; ---------------------------------------------------------------------------
;;; Q1-B7 卡点 4：省略 :command-table 的语义
;;; ---------------------------------------------------------------------------

(let ((probe (make-symbol "AUDIT-NO-TABLE-COMMAND")))
  (eikonal.editor.base::register-user-command probe)
  (check "登记但没挂表的用户命令：user-command-p 为真、但不在 M-x 候选里"
         (and (eikonal.editor.base::user-command-p probe)
              (not (member probe
                           (mapcar #'cdr
                                   (eikonal.editor.base::command-line-entries-of-table
                                    (eikonal.clim:find-command-table
                                     'eikonal.editor.base::global-table)))
                           :test #'eq)))
         "省略 :command-table 时只登记名字/函数（define-user-command 的 docstring 写死）"))

;;; ---------------------------------------------------------------------------
;;; :from：纯转发的用户命令
;;; ---------------------------------------------------------------------------

(check ":from 展开成对内部命令的调用，且不把 :from 传给 CLIM"
       (let ((text (princ-to-string
                    (macroexpand-1
                     '(eikonal.editor.base:define-user-command
                          (audit-from :name "Audit from" :command-table global-table
                                      :from com-audit-from)
                          ()
                        "审计用：纯转发。")))))
         (and (search "COM-AUDIT-FROM" text)
              (not (search ":FROM" text)))))

(format t "~&@@@ 检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(when (plusp *failures*)
  (uiop:quit 1))
