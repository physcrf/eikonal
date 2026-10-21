;;; 审计：模式系统的第一步 —— 每模式一个类、priority / lighter、统一排序、摘要。
;;;
;;;   sbcl --non-interactive --load check-modes.lisp
;;;
;;; 这一步的目标（见 documentation/mode-system.md §8）：
;;;   1. DEFINE-MODE / DEFINE-MINOR-MODE 给每个模式生成一个同名类，:PARENT 字面变量名
;;;      同时是超类 —— 类管行为，实例管身份；
;;;   2. :PRIORITY / :LIGHTER 可以声明，组合顺序 = PRIORITY 降序、同分按定义序；
;;;   3. ACTIVE-MODES 只有一份顺序，命令表/变量/模式行都读它；
;;;   4. MODE-SUMMARY / MODE-SUMMARY-STRING 能解释一个模式。
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail))

;;; ---------------------------------------------------------------------------
;;; 1. 类由宏生成，:PARENT 即超类
;;; ---------------------------------------------------------------------------

(eikonal.base:define-mode audit-major
    (:description "Audit major" :priority 7 :lighter "A")
  nil)

(eikonal.base:define-mode audit-child
    (:description "Audit child" :parent audit-major)
  nil)

(eikonal.base:define-minor-mode audit-minor-low
    (:description "Low")
  nil)

(eikonal.base:define-minor-mode audit-minor-high
    (:description "High" :priority 100 :lighter "Hi")
  nil)

(eikonal.base:define-minor-mode audit-global
    (:description "Global" :global t)
  nil)

(let ((major-class (find-class 'audit-major))
      (child-class (find-class 'audit-child)))
  (check "major 模式生成了同名类" (not (null major-class)))
  (check "major 类的直接超类是 MODE"
         (eq (first (sb-mop:class-direct-superclasses major-class))
             (find-class 'eikonal.base:mode)))
  (check "子模式的超类是父模式的类"
         (eq (first (sb-mop:class-direct-superclasses child-class)) major-class))
  (check "实例属于生成的类" (typep audit-major 'audit-major))
  (check "子模式实例也是父模式的实例" (typep audit-child 'audit-major))
  (check "minor 模式仍然继承 MINOR-MODE"
         (typep audit-minor-high 'eikonal.base:minor-mode))
  (check "global minor 仍然继承 GLOBAL-MINOR-MODE"
         (typep audit-global 'eikonal.base:global-minor-mode)))

(check "PRIORITY 进了槽" (= 7 (eikonal.base:mode-priority audit-major)))
(check "LIGHTER 进了槽" (equal "A" (eikonal.base:mode-lighter audit-major)))
(check "默认 PRIORITY 是 0" (= 0 (eikonal.base:mode-priority audit-child)))
(check "定义序：先定义的小"
       (< (eikonal.base:mode-definition-order audit-major)
          (eikonal.base:mode-definition-order audit-child)))

;;; ---------------------------------------------------------------------------
;;; 2. 组合顺序：PRIORITY 优先，与开启顺序无关
;;; ---------------------------------------------------------------------------

(defvar *buffer* (eikonal.base:make-empty-standard-buffer))

(eikonal.editor.base:set-buffer-mode *buffer* audit-child nil)
;; 故意先开低优先级、后开高优先级：排序不该跟着开启顺序走
(eikonal.base:enable-minor-mode *buffer* audit-minor-low)
(eikonal.base:enable-minor-mode *buffer* audit-minor-high)
(eikonal.base:enable-minor-mode *buffer* audit-global)

(check "minor 按 PRIORITY 排，不按开启顺序"
       (equal (mapcar #'eikonal.base:mode-name
                      (eikonal.base:active-minor-modes *buffer*))
              '("audit-minor-high" "audit-minor-low" "audit-global")))

(check "ALL-ACTIVE-MODES = 局部 minor、major、global minor"
       (equal (mapcar #'eikonal.base:mode-name
                      (eikonal.base:all-active-modes *buffer*))
              '("audit-minor-high" "audit-minor-low" "audit-child"
                "audit-global")))

(check "模式都没带命令表时，命令表指称是空表"
       (null (eikonal.base:active-mode-command-tables *buffer*)))

(check "模式行名字优先用 LIGHTER"
       (equal (eikonal.base:active-minor-mode-names *buffer*)
              '("Hi" "Low" "Global")))

;;; ---------------------------------------------------------------------------
;;; 3. 摘要
;;; ---------------------------------------------------------------------------

(let ((summary (eikonal.base:mode-summary *buffer*)))
  (check "摘要：模式名" (equal (getf summary :mode) "audit-child"))
  (check "摘要：类名" (eq (getf summary :class) 'audit-child))
  (check "摘要：父模式名" (equal (getf summary :parent) "audit-major"))
  (check "摘要：PRIORITY" (= 0 (getf summary :priority)))
  (check "摘要：活着的 minor"
         (equal (getf summary :minor-modes)
                '("audit-minor-high" "audit-minor-low" "audit-global"))))

(check "摘要字符串里有类名"
       (search "audit-child" (eikonal.base:mode-summary-string *buffer*)))
(check "摘要字符串里有 priority"
       (search "priority 0" (eikonal.base:mode-summary-string *buffer*)))

(check "没有模式时摘要说 fundamental"
       (equal (eikonal.base:mode-summary-string
               (eikonal.base:make-empty-standard-buffer))
              "无模式（fundamental 行为）"))

(check "DESCRIBE-MODE 命令已定义"
       (fboundp 'eikonal.editor.base::com-describe-mode))

;;; ---------------------------------------------------------------------------
;;; 4. 热重载：同一个对象、同一个定义序
;;; ---------------------------------------------------------------------------

(let ((old audit-major)
      (order (eikonal.base:mode-definition-order audit-major)))
  (eval '(eikonal.base:define-mode audit-major
             (:description "Audit major v2" :priority 8 :lighter "A2")
           nil))
  (check "重载后仍是同一个对象" (eq old audit-major))
  (check "重载后 PRIORITY 更新" (= 8 (eikonal.base:mode-priority audit-major)))
  (check "重载后定义序不变"
         (= order (eikonal.base:mode-definition-order audit-major))))

(check "内置 minor 模式也有自己的类"
       (string= (symbol-name (class-name (class-of eikonal.base:read-only-mode)))
                "READ-ONLY-MODE"))

(check "内置 major 模式也有自己的类"
       (let ((mode (eikonal.base:find-mode "chat-input-mode")))
         (and mode
              (string= (symbol-name (class-name (class-of mode)))
                       "CHAT-INPUT-MODE"))))


;;; ---------------------------------------------------------------------------
;;; 5. 每缓冲区状态：创建、进入/离开、清理、出错不打断
;;; ---------------------------------------------------------------------------

(defclass audit-state (eikonal.base:mode-state)
  ((entered :initform nil :accessor audit-state-entered)
   (left    :initform nil :accessor audit-state-left)))

(eikonal.base:define-mode audit-state-mode
    (:description "State mode" :state-class 'audit-state)
  nil)

(defmethod eikonal.base:mode-enter ((mode audit-state-mode) buffer state)
  (setf (audit-state-entered state) buffer))

(defmethod eikonal.base:mode-leave ((mode audit-state-mode) buffer state)
  (setf (audit-state-left state) buffer))

(eikonal.base:define-minor-mode audit-state-minor
    (:description "State minor" :state-class 'audit-state)
  nil)

(defmethod eikonal.base:mode-enter ((mode audit-state-minor) buffer state)
  (setf (audit-state-entered state) buffer))

(defmethod eikonal.base:mode-leave ((mode audit-state-minor) buffer state)
  (setf (audit-state-left state) buffer))

(let* ((buffer (eikonal.base:make-empty-standard-buffer))
       (mode audit-state-mode))
  (eikonal.editor.base:set-buffer-mode buffer mode nil)
  (let ((state (eikonal.base:buffer-mode-state buffer mode)))
    (check "进入后状态已创建" (typep state 'audit-state))
    (check "状态记住 mode/buffer"
           (and (eq (eikonal.base:state-mode state) mode)
                (eq (eikonal.base:state-buffer state) buffer)))
    (check "MODE-ENTER 跑过" (eq (audit-state-entered state) buffer))
    (check "摘要带 STATE-CLASS"
           (eq (getf (eikonal.base:mode-summary buffer) :state-class)
               'audit-state))
    (check "还没 MODE-LEAVE" (null (audit-state-left state)))
    (eikonal.editor.base:set-buffer-mode buffer audit-child nil)
    (check "切走后状态被丢掉"
           (null (eikonal.base:buffer-mode-state buffer mode)))
    (check "MODE-LEAVE 跑在同一对象上" (eq (audit-state-left state) buffer))
    (check "新模式没有状态"
           (null (eikonal.base:buffer-mode-state buffer audit-child))))
  (eikonal.editor.base:set-buffer-mode buffer nil nil)
  (check "清成 NIL 后没有模式" (null (eikonal.base:buffer-mode buffer))))

(let ((buffer (eikonal.base:make-empty-standard-buffer)))
  (eikonal.base:enable-minor-mode buffer audit-state-minor)
  (let ((state (eikonal.base:buffer-mode-state buffer audit-state-minor)))
    (check "minor 进入后也有状态" (typep state 'audit-state))
    (eikonal.base:disable-minor-mode buffer audit-state-minor)
    (check "minor 关掉后状态被丢掉"
           (null (eikonal.base:buffer-mode-state buffer audit-state-minor)))
    (check "minor 的 MODE-LEAVE 跑过" (eq (audit-state-left state) buffer))))

(let ((buffer (eikonal.base:make-empty-standard-buffer)))
  (eikonal.editor.base:set-buffer-mode buffer audit-major nil)
  (check "没有 STATE-CLASS 时状态是 NIL"
         (null (eikonal.base:buffer-mode-state buffer audit-major))))

(defclass audit-broken-state (eikonal.base:mode-state) ())

(eikonal.base:define-mode audit-broken-mode
    (:description "Broken" :state-class 'audit-broken-state)
  nil)

(defmethod eikonal.base:mode-enter ((mode audit-broken-mode) buffer state)
  (declare (ignore buffer state))
  (error "故意的状态错误"))

(let ((buffer (eikonal.base:make-empty-standard-buffer))
      (reported nil))
  (let ((eikonal.base:*mode-error-reporter*
          (lambda (control &rest args)
            (setf reported (apply #'format nil control args)))))
    (eikonal.editor.base:set-buffer-mode buffer audit-broken-mode nil))
  (check "MODE-ENTER 报错不阻止切模式"
         (eq (eikonal.base:buffer-mode buffer) audit-broken-mode))
  (check "错误被报告" (and reported (search "MODE-ENTER" reported))))


;;; ---------------------------------------------------------------------------
;;; 6. 视图类与 :KEYS
;;; ---------------------------------------------------------------------------

(defclass audit-view (eikonal.syntax.fundamental:view) ())

(eikonal.base:define-mode audit-view-mode
    (:description "View mode" :view-class 'audit-view)
  nil)

(let ((buffer (eikonal.base:make-empty-standard-buffer)))
  (eikonal.editor.base:set-buffer-mode buffer audit-view-mode nil)
  (check "MAKE-MODE-VIEW 用 :VIEW-CLASS"
         (typep (eikonal.editor.base:make-mode-view audit-view-mode buffer)
                'audit-view))
  (check "MAKE-VIEW-FOR-BUFFER 走模式"
         (typep (eikonal.editor.base:make-view-for-buffer buffer)
                'audit-view))
  (check "摘要带 VIEW-CLASS"
         (eq (getf (eikonal.base:mode-summary buffer) :view-class)
             'audit-view)))

(defclass audit-view-2 (eikonal.syntax.fundamental:view) ())

(eikonal.base:define-mode audit-maker-mode
    (:description "Maker mode"
     :view-class 'audit-view-2
     :view-maker (lambda (buffer) (make-instance 'audit-view :buffer buffer)))
  nil)

(check ":VIEW-MAKER 优先于 :VIEW-CLASS"
       (typep (eikonal.editor.base:make-mode-view
               audit-maker-mode
               (eikonal.base:make-empty-standard-buffer))
              'audit-view))

(eikonal.clim:define-command-table audit-key-table)

(eikonal.editor.base:define-command (audit-key-command
                                     :name "Audit key command"
                                     :command-table audit-key-table)
    ()
  "审计用的命令。")

(eikonal.base:define-mode audit-key-mode
    (:description "Key mode"
     :command-table 'audit-key-table
     :keys ((audit-key-command ((#\k :control)))))
  nil)

(check "MODE-KEY-BINDINGS 保存了声明"
       (equal (eikonal.base:mode-key-bindings audit-key-mode)
              '((audit-key-command ((#\k :control))))))
(check ":KEYS 落到了命令表"
       (equal (first (eikonal.clim:lookup-keystroke-command-item
                      '(#\k :control) 'audit-key-table))
              'audit-key-command))
(check ":KEYS 没有 :COMMAND-TABLE 在展开期报错"
       (handler-case
           (progn (macroexpand-1 '(eikonal.base:define-mode audit-bad-keys
                                      (:keys ((audit-key-command ((#\k)))))
                                    nil))
                  nil)
         (error () t)))


;;; ---------------------------------------------------------------------------
;;; 7. 分析器类
;;; ---------------------------------------------------------------------------

(defclass audit-analyzer (eikonal.syntax.fundamental:analyzer) ())

(eikonal.base:define-mode audit-analyzer-mode
    (:description "Analyzer mode" :analyzer-class 'audit-analyzer)
  nil)

(let ((buffer (eikonal.base:make-empty-standard-buffer)))
  (eikonal.editor.base:set-buffer-mode buffer audit-analyzer-mode nil)
  (let ((view (eikonal.editor.base:make-view-for-buffer buffer)))
    (check "MAKE-MODE-ANALYZER 用 :ANALYZER-CLASS"
           (typep (eikonal.base:analyzer view) 'audit-analyzer)))
  (check "摘要带 ANALYZER-CLASS"
         (eq (getf (eikonal.base:mode-summary buffer) :analyzer-class)
             'audit-analyzer)))

(let ((buffer (eikonal.base:make-empty-standard-buffer)))
  (eikonal.editor.base:set-buffer-mode buffer audit-child nil)
  (let ((view (eikonal.editor.base:make-view-for-buffer buffer)))
    (check "没有 ANALYZER-CLASS 时用基础分析器"
           (typep (eikonal.base:analyzer view)
                  'eikonal.syntax.fundamental:analyzer))))


;;; ---------------------------------------------------------------------------
;;; 8. 注释前缀与注释命令
;;; ---------------------------------------------------------------------------

(eikonal.base:define-mode audit-comment-mode
    (:description "Comment mode" :comment-syntax "# ")
  nil)

(defun audit-buffer-string (buffer)
  (eikonal.text.editing:with-cloned-cursor (cursor (eikonal.text.editing:point buffer))
    (eikonal.text.editing:move cursor eikonal.text.editing:buffer-boundary :backward)
    (coerce (eikonal.text.editing:items cursor
                                        eikonal.text.editing:buffer :forward)
            'string)))

(let ((buffer (eikonal.base:make-empty-standard-buffer)))
  (eikonal.editor.base:set-buffer-mode buffer audit-comment-mode nil)
  (eikonal.text.editing:insert-items (eikonal.text.editing:point buffer) "hello")
  (check "注释前缀来自模式"
         (equal (eikonal.base:buffer-comment-syntax buffer) "# "))
  (eikonal.text.editing:comment (eikonal.text.editing:point buffer)
                                eikonal.text.editing:line :forward
                                :comment-syntax (eikonal.base:buffer-comment-syntax buffer))
  (check "COMMENT 插入模式前缀"
         (equal (audit-buffer-string buffer) "# hello"))
  (eikonal.text.editing:uncomment (eikonal.text.editing:point buffer)
                                  eikonal.text.editing:line :forward
                                  :comment-syntax (eikonal.base:buffer-comment-syntax buffer))
  (check "UNCOMMENT 去掉模式前缀"
         (equal (audit-buffer-string buffer) "hello")))

(check "没有声明时默认 ;;"
       (equal (eikonal.base:buffer-comment-syntax
               (eikonal.base:make-empty-standard-buffer))
              ";; "))

(check "M-; 绑到 COMMENT-LINE"
       (equal (symbol-name
               (first (eikonal.clim:lookup-keystroke-command-item
                       '(#\; :meta) 'eikonal.editor.base:global-table)))
              "COM-COMMENT-LINE"))

(check "C-M-; 绑到 UNCOMMENT-LINE"
       (equal (symbol-name
               (first (eikonal.clim:lookup-keystroke-command-item
                       '(#\; :control :meta) 'eikonal.editor.base:global-table)))
              "COM-UNCOMMENT-LINE"))


;;; ---------------------------------------------------------------------------
;;; 9. 缩进
;;; ---------------------------------------------------------------------------

(let ((buffer (eikonal.base:make-empty-standard-buffer)))
  (eikonal.text.editing:insert-items (eikonal.text.editing:point buffer) "  foo")
  (eikonal.text.editing:insert-newline (eikonal.text.editing:point buffer))
  (eikonal.text.editing:insert-items (eikonal.text.editing:point buffer) "bar")
  (check "默认缩进对齐上一非空行"
         (= 2 (eikonal.base:mode-indent-line nil buffer
                                             (eikonal.text.editing:point buffer))))
  (check "缓冲区文本按缩进改好"
         (equal (audit-buffer-string buffer)
                (format nil "  foo~%  bar"))))

(eikonal.base:define-mode audit-indent-mode (:description "Indent mode") nil)

(defmethod eikonal.base:mode-indent-line ((mode audit-indent-mode) buffer cursor)
  (declare (ignore buffer cursor))
  :custom)

(let ((buffer (eikonal.base:make-empty-standard-buffer)))
  (check "模式可以特化 MODE-INDENT-LINE"
         (eq :custom (eikonal.base:mode-indent-line
                      audit-indent-mode buffer
                      (eikonal.text.editing:point buffer)))))

(check "TAB 绑到 INDENT-LINE"
       (equal (symbol-name
               (first (eikonal.clim:lookup-keystroke-command-item
                       #\Tab 'eikonal.editor.base:global-table)))
              "COM-INDENT-LINE"))

(format t "~&@@@ 检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(format t "~&@@@ DONE~%")
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
