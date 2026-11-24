;;; 全局 minor 表、模式组合顺序、摘要与命令表失效。
;;; 状态见 MODE-STATE.LISP，开关见 MODE-HOOKS.LISP。
(cl:in-package #:eikonal.mode)


(defun note-global-mode-change ()
  "告诉界面层：全局模式表变了，所有缓冲区的缓存都作废。返回新的代数。"
  (incf *command-table-generation*))

(defvar *global-minor-modes* '()
  "对所有缓冲区生效的 minor mode；顺序由 ORDER-MODES 决定，不靠表里的先后。")
(defun minor-mode-active-p (buffer mode)
  "MODE 在 BUFFER 上是不是开着（局部或 global）。"
  (let ((mode (ensure-mode-object mode)))
    (or (member mode (buffer-minor-modes buffer) :test #'eq)
        (member mode *global-minor-modes* :test #'eq))))

(defun mode-before-p (a b)
  "模式 A 是否该排在 B 前面：PRIORITY 大的在前，同分按定义序，再同则按名字。

定义序由 REGISTER-MODE 发，不随开启顺序变 —— 于是两个 minor 抢同一个键时，谁赢只
取决于定义，和用户先开了谁无关。"
  (let ((pa (mode-priority a))
        (pb (mode-priority b)))
    (cond ((/= pa pb) (> pa pb))
          ((and (mode-definition-order a) (mode-definition-order b))
           (< (mode-definition-order a) (mode-definition-order b)))
          (t (string-lessp (mode-name a) (mode-name b))))))

(defun order-modes (modes)
  "按组合顺序排 MODES；返回新表，不改调用方那张。"
  (stable-sort (copy-list modes) #'mode-before-p))

(defun active-minor-modes (buffer)
  "BUFFER 上开着的 minor mode：局部在前、global 在后；各自按 PRIORITY / 定义序排。"
  (append (order-modes (buffer-minor-modes buffer))
          (order-modes *global-minor-modes*)))

(defun all-active-modes (buffer)
  "BUFFER 的局部 minor、major、global minor，按命令表优先级排列。"
  (let ((major (buffer-mode buffer)))
    (append (order-modes (buffer-minor-modes buffer))
            (when major (list major))
            (order-modes *global-minor-modes*))))

(defun active-mode-command-tables (buffer)
  "BUFFER 的有效命令表指称，按优先级排列；没有表的模式跳过。"
  (loop for mode in (all-active-modes buffer)
        for table = (mode-command-table mode)
        when table
          collect table))

(defun active-minor-mode-names (buffer)
  "BUFFER 上开着的 minor mode 的可读名字，顺序同 ACTIVE-MINOR-MODES。

优先用 LIGHTER（模式行短名），其次 DESCRIPTION，最后注册名；给 MODE LINE / 审计用。"
  (mapcar (lambda (mode)
            (or (mode-lighter mode) (mode-description mode) (mode-name mode)))
          (active-minor-modes buffer)))

(defun buffer-comment-syntax (buffer)
  "BUFFER 的行注释前缀；模式没声明 `:COMMENT-SYNTAX` 时用 \";; \"。

注释命令（GUI 的 com-comment-line / com-uncomment-line）读它，于是同一个键在 Lisp 和
shell 里插不同的前缀。"
  (let ((mode (buffer-mode buffer)))
    (or (and mode (mode-comment-syntax mode)) ";; ")))

(defun mode-summary (buffer)
  "BUFFER 的模式摘要（plist）；给 DESCRIBE-MODE、审计和程序用。

没有模式时 :MODE 是 NIL，其余字段也是 NIL —— 也就是「fundamental 行为」。"
  (let ((major (buffer-mode buffer)))
    (list :mode (and major (mode-name major))
          :description (and major (mode-description major))
          :class (and major (class-name (class-of major)))
          :parent (and major (mode-parent major) (mode-name (mode-parent major)))
          :priority (and major (mode-priority major))
          :lighter (and major (mode-lighter major))
          :state-class (and major (mode-state-class major))
          :comment-syntax (and major (mode-comment-syntax major))
          :source (and major (mode-source major))
          :command-tables (active-mode-command-tables buffer)
          :minor-modes (mapcar #'mode-name (active-minor-modes buffer)))))

(defun mode-summary-string (buffer)
  "把 `MODE-SUMMARY` 渲染成一行；给 DESCRIBE-MODE 和审计用。

模式行的空间只有一行，所以这里也只给一行：要看细节用 `MODE-SUMMARY` 的 plist。"
  (let ((summary (mode-summary buffer)))
    (if (null (getf summary :mode))
        "无模式（fundamental 行为）"
        (with-output-to-string (stream)
          (format stream "~a~@[ (~a)~] · 类 ~a"
                  (getf summary :mode) (getf summary :description)
                  (getf summary :class))
          (format stream "~@[ · 父 ~a~]" (getf summary :parent))
          (format stream " · priority ~a" (getf summary :priority))
          (format stream "~@[ · ~a~]" (getf summary :lighter))
          (format stream "~@[ · state ~a~]" (getf summary :state-class))
          (format stream "~@[ · comment ~s~]"
                  (getf summary :comment-syntax))
          (format stream "~@[ · 表 ~{~a~^, ~}~]" (getf summary :command-tables))
          (format stream "~@[ · minor ~{~a~^, ~}~]"
                  (getf summary :minor-modes))))))

(defun invalidate-buffer-command-table (buffer)
  "丢掉 BUFFER 的复合命令表缓存；下次按键重新算。"
  (setf (buffer-command-table-cache buffer) nil)
  buffer)
