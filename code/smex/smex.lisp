;;; smex：参考 Emacs ido / smex 的 M-x 增强选择器。
;;;
;;; 2026-12-01（SM1）：原同级 checkout `../eikonal.smex/` 并入 core，随
;;; `eikonal.editor/commands` 默认加载；不再是可安装的运行时包，没有清单/生命周期。
;;;
;;; 和核心的「读一行 + 前缀补全」回落相比，这里多这几件事：
;;;
;;;   * 候选按**最近使用 + 使用次数 + 匹配质量**排序（历史/计数落在
;;;     `*SMEX-SAVE-FILE*`，下次启动还在）；
;;;   * 匹配不要求前缀：前缀、子串、按顺序出现的字符（fuzzy）都算；
;;;   * M-x 期间迷你缓冲**临时加高**，列出多条候选和它们的按键，退出时恢复；
;;;   * 候选名是 **Emacs 风格的函数名**（`save-buffer`），不是菜单标题。
;;;
;;; 交互：可打印字符收窄查询，TAB 把当前候选填进查询，↑/↓、C-n/C-p 或 ido 的
;;; C-s/C-r 换候选，RET 执行，Escape/C-g 取消。空查询 RET 执行最近一条。
;;;
;;; **状态归属**：查询、候选、选中、滚动属于每次 M-x 的 frame/session（本文件的
;;; `SMEX-SESSION` 按 frame 存），浮层也按 frame 存；只有历史和次数是跨会话共享。
;;; 不把选择状态放到命令表、全局变量或公式对象上。浮层文字只走核心 rich-text 的
;;; text-run 属性绘制，边框/底色这些 chrome 才用 CLIM。
(cl:in-package #:eikonal.smex)

;;; ---------------------------------------------------------------------------
;;; 历史与使用次数（持久化）
;;; ---------------------------------------------------------------------------

(defparameter +smex-file-version+ 1)
(defparameter +smex-file-name+ "smex.sexp")

(defparameter *smex-history-limit* 100
  "最多记住多少条最近使用的命令。")

(defparameter *smex-candidate-limit* 300
  "一次 M-x 最多参与排序的候选数；命令表很大时防止每次按键都排几千条。")

(defparameter *smex-styles* '(:prefix :substring :flex)
  "匹配风格；和补全系统的那套同名。")

(defvar *smex-history* '()
  "最近使用过的命令名，最新的在前。")

(defvar *smex-data* (make-hash-table :test #'equal)
  "命令名 -> 使用次数。")

(defvar *smex-loaded-p* nil
  "是否已经尝试读过保存文件；第一次 M-x 时读。")

(defvar *smex-save-file*
  (merge-pathnames +smex-file-name+ (editor-state-directory))
  "历史与计数的保存路径；审计会把它绑到临时文件。

它用 API 的 `EDITOR-STATE-DIRECTORY` 拼出来，**不拿聊天的 state 目录**当自己的
路径；包要能独立决定自己落在哪。
")

(defun smex-load (&optional (path *smex-save-file*))
  "读 PATH 里的历史与计数；文件不存在/坏了都当空的。返回读到的历史。"
  (setf *smex-history* '()
        *smex-data* (make-hash-table :test #'equal))
  (when (and path (probe-file path))
    (handler-case
        (with-open-file (in path :direction :input :external-format :utf-8)
          (let ((*read-eval* nil)
                (*package* (find-package '#:keyword)))
            (let ((form (read in nil nil)))
              (when (and (consp form)
                         (eql (getf form :version) +smex-file-version+))
                (setf *smex-history*
                      (remove-if-not #'stringp (getf form :history)))
                (dolist (pair (getf form :data))
                  (when (and (consp pair)
                             (stringp (car pair))
                             (integerp (cdr pair))
                             (plusp (cdr pair)))
                    (setf (gethash (car pair) *smex-data*) (cdr pair))))))))
      ;; 坏文件、半截文件、权限问题都当空历史：M-x 不能因为一个缓存文件打不开。
      (error () nil)))
  (setf *smex-history*
        (subseq *smex-history* 0
                (min (length *smex-history*) *smex-history-limit*)))
  (setf *smex-loaded-p* t)
  *smex-history*)

(defun smex-ensure-loaded ()
  (unless *smex-loaded-p* (smex-load))
  *smex-history*)

(defun smex-save (&optional (path *smex-save-file*))
  "把历史与计数写回 PATH；写不出去就返回 NIL，不打断 M-x。

先写同目录临时文件再 rename：写到一半崩掉不会把原来的好文件截成半截。
"
  (when path
    (handler-case
        (let* ((path (pathname path))
               (directory (uiop:pathname-directory-pathname path))
               (temporary (merge-pathnames
                           (format nil ".~a.tmp" (file-namestring path))
                           directory)))
          (ensure-directories-exist path)
          (with-open-file (out temporary :direction :output
                                        :if-exists :supersede
                                        :if-does-not-exist :create
                                        :external-format :utf-8)
            (let ((*print-readably* t)
                  (*print-pretty* t)
                  (*package* (find-package '#:keyword)))
              (prin1 (list :version +smex-file-version+
                           :history *smex-history*
                           :data (sort (loop for name being the hash-keys
                                               of *smex-data*
                                               using (hash-value count)
                                             collect (cons name count))
                                       #'> :key #'cdr))
                     out)
              (terpri out)))
          (uiop:rename-file-overwriting-target temporary path)
          path)
      (error () nil))))

(defun smex-record-invocation (name)
  "记一次 NAME 的使用：推进历史、加计数并保存；NAME 为空时什么都不做。"
  (when (and name (plusp (length name)))
    (setf *smex-history*
          (cons name (remove name *smex-history* :test #'string=)))
    (when (> (length *smex-history*) *smex-history-limit*)
      (setf *smex-history*
            (subseq *smex-history* 0 *smex-history-limit*)))
    (incf (gethash name *smex-data* 0))
    (smex-save)
    name))

(defun smex-reset ()
  "清空历史、计数和「已加载」标记；审计与临时实验用。"
  (setf *smex-history* '()
        *smex-data* (make-hash-table :test #'equal)
        *smex-loaded-p* t)
  (values))

;;; ---------------------------------------------------------------------------
;;; 匹配（前缀 / 子串 / fuzzy）
;;; ---------------------------------------------------------------------------

(defun smex-smart-case-p (query)
  "QUERY 里有大写就区分大小写（Emacs 的 smart case）。"
  (some #'upper-case-p query))

(defun smex-prefix-match-p (query name)
  (and (stringp name)
       (<= (length query) (length name))
       (funcall (if (smex-smart-case-p query) #'string= #'string-equal)
                query name :end2 (length query))))

(defun smex-substring-match-p (query name)
  (and (stringp name)
       (not (null (search query name
                          :test (if (smex-smart-case-p query)
                                    #'char=
                                    #'char-equal))))))

(defun smex-flex-match-p (query name)
  "QUERY 的每个字符是否按顺序出现在 NAME 里（Lem 的 fuzzy-match-p）。"
  (and (stringp name)
       (let ((test (if (smex-smart-case-p query) #'char= #'char-equal))
             (start 0))
         (loop for character across query
               for position = (position character name :start start :test test)
               do (if position (setf start (1+ position)) (return nil))
               finally (return t)))))

(defun smex-match-p (query name styles)
  "NAME 是否按 STYLES 里的任一风格匹配 QUERY。"
  (some (lambda (style)
          (ecase style
            (:prefix (smex-prefix-match-p query name))
            (:substring (smex-substring-match-p query name))
            (:flex (smex-flex-match-p query name))))
        styles))

(defun smex-command-name (command)
  "COMMAND 在 M-x 里的名字（Emacs 函数名）；转发核心的 COMMAND-NAME。"
  (command-name command))

(defun smex-command-key-string (command command-table)
  "COMMAND 的第一个按键，写成 `C-x C-s`；没有绑定给 NIL。"
  (command-key-string command command-table))

;;; ---------------------------------------------------------------------------
;;; 候选与排序
;;; ---------------------------------------------------------------------------

(defstruct (smex-candidate
             (:constructor make-smex-candidate (name command)))
  (name "" :type string)
  (command nil))

(defun smex-history-position (name)
  "NAME 在历史里的位置；没有给 NIL。"
  (position name *smex-history* :test #'string=))

(defun smex-match-bonus (name query)
  (cond ((zerop (length query)) 0)
        ((smex-prefix-match-p query name) 30)
        ((smex-substring-match-p query name) 20)
        ((smex-flex-match-p query name) 10)
        (t 0)))

(defun smex-rank (candidate query)
  "CANDIDATE 在 QUERY 下的分数；越大越靠前。

最近使用排在计数前面：`*SMEX-HISTORY-LIMIT*` 的权重是 1000，计数最多贡献 9900；
这样「刚刚用过」永远不会被一条很久以前用得很勤的命令盖掉。
"
  (let* ((name (smex-candidate-name candidate))
         (position (smex-history-position name))
         (history-score (if position (- *smex-history-limit* position) 0))
         (usage (min 99 (gethash name *smex-data* 0))))
    (+ (* 1000 history-score)
       (* 100 usage)
       (smex-match-bonus name query)
       (- (length name)))))

(defun smex-candidates (command-table query)
  "COMMAND-TABLE 里匹配 QUERY 的候选，按 SMEX-RANK 从高到低。

QUERY 为空时给全部命令（通常按最近使用/计数排）；匹配走 prefix/substring/flex
三档。结果最多 `*SMEX-CANDIDATE-LIMIT*` 条。候选名用 Emacs 函数名。
"
  (smex-ensure-loaded)
  (let ((all '())
        (seen (make-hash-table :test #'equal))
        (query (or query "")))
    (dolist (entry (command-line-entries-of-table command-table))
      (let* ((command (cdr entry))
             (name (command-name command)))
        (cond
          ((null (gethash name seen))
           (let ((candidate (make-smex-candidate name command)))
             (setf (gethash name seen) candidate)
             (push candidate all)))
          ;; 两条命令去掉 com- 后撞名（很少见）：加 -2/-3 后缀，别让第二条从 M-x
          ;; 里消失；绝不能退回带 COM- 的完整符号名，那是用户不该看到的内部名。
          ((not (eq command (smex-candidate-command (gethash name seen))))
           (loop for index from 2
                 for unique = (format nil "~a-~d" name index)
                 unless (gethash unique seen)
                   do (let ((candidate (make-smex-candidate unique command)))
                        (setf (gethash unique seen) candidate)
                        (push candidate all))
                      (return))))))
    (setf all (nreverse all))
    (let ((matched
            (if (zerop (length query))
                all
                (remove-if-not
                 (lambda (candidate)
                   (smex-match-p query (smex-candidate-name candidate)
                                 *smex-styles*))
                 all))))
      (let ((sorted
              (stable-sort matched
                           (lambda (a b)
                             (let ((ra (smex-rank a query))
                                   (rb (smex-rank b query)))
                               (cond ((/= ra rb) (> ra rb))
                                     (t (string-lessp
                                         (smex-candidate-name a)
                                         (smex-candidate-name b)))))))))
        (if (> (length sorted) *smex-candidate-limit*)
            (subseq sorted 0 *smex-candidate-limit*)
            sorted)))))

(defparameter +smex-overlay-rows+ 12
  "候选一次显示几行；选中项走到边上时整页滚（Doom/vertico 那种高列表）。")

(defparameter +smex-overlay-padding+ 10
  "浮层内边距（像素）。")

(defparameter +smex-overlay-row-gap+ 2
  "候选行之间的空隙（像素）。")

;;; ---------------------------------------------------------------------------
;;; 每 frame 的会话（候选/选中/滚动/键入串）
;;; ---------------------------------------------------------------------------

(defstruct (smex-session
             (:constructor %make-smex-session
                 (frame &key command-table prompt)))
  frame
  (command-table nil)
  (prompt "M-x ")
  (query "" :type string)
  (candidate-list '())
  ;; FM1.4：选中项是 EIKONAL.FOCUS 的 list cursor + 派生 list-navigable；
  ;; 不再另存一个裸 index。`smex-session-selected` 是派生访问器。
  (cursor nil)
  (navigable nil)
  (scroll 0 :type integer)
  (overlay nil))

(defun make-smex-session (frame &key command-table prompt)
  (let ((session (%make-smex-session frame
                                     :command-table command-table
                                     :prompt (or prompt "M-x "))))
    (smex-session-rebuild session)
    session))

(defun smex-session-candidates (session)
  "候选列表（内部槽叫 CANDIDATE-LIST，避免 defstruct 访问器与同步 setter 冲突）。"
  (smex-session-candidate-list session))

(defun (setf smex-session-candidates) (value session)
  "写候选时同步派生 navigable/cursor；直接 setf 的调用方（探针/旧代码）不会留下
   长度不匹配的 cursor。"
  (setf (smex-session-candidate-list session) value)
  (when (fboundp 'smex-session-rebuild)
    (smex-session-rebuild session))
  value)

(defun smex-session-selected (session)
  "选中项在候选列表里的序号；没有候选给 -1（派生自 cursor）。"
  (let* ((cursor (smex-session-cursor session))
         (location (and cursor (eikonal.focus:cursor-location cursor))))
    (if location (eikonal.focus:location-position location) -1)))

(defun (setf smex-session-selected) (value session)
  (let* ((cursor (smex-session-cursor session))
         (location (and cursor (eikonal.focus:cursor-location cursor))))
    (when location
      (setf (eikonal.focus:cursor-location cursor)
            (eikonal.focus:make-location
             :navigable (eikonal.focus:location-navigable location)
             :position value
             :revision 0))))
  value)

(defun smex-candidate-label (candidate)
  "候选的显示名；探针里用过符号/字符串，这里保持宽容（真实候选是结构体）。"
  (if (typep candidate 'smex-candidate)
      (smex-candidate-name candidate)
      (princ-to-string candidate)))

(defun smex-session-rebuild (session &key preserve-name)
  "按 CANDIDATES 重建派生 navigable 与 cursor；按名字尽量保住旧选中项。"
  (let* ((candidates (smex-session-candidates session))
         (rows (coerce (loop for candidate in candidates
                             for index from 0
                             collect (eikonal.focus:make-list-row
                                      :label (smex-candidate-label candidate)
                                      :id (and (typep candidate 'smex-candidate)
                                               (smex-candidate-command candidate))
                                      :source-index index))
                       'vector))
         (navigable (eikonal.focus:make-list-navigable :rows rows :wrap-p t))
         (index (if (null candidates)
                    -1
                    (or (and preserve-name
                             (position preserve-name candidates
                                       :key #'smex-candidate-label
                                       :test #'string-equal))
                        0))))
    (setf (smex-session-navigable session) navigable)
    ;; cursor 身份保持：modal binding 持有它，过滤/重建不能让 binding 指向旧对象。
    (let ((cursor (or (smex-session-cursor session)
                      (make-instance 'eikonal.focus:list-cursor))))
      (setf (eikonal.focus:cursor-location cursor)
            (eikonal.focus:make-location :navigable navigable
                                         :position index :revision 0))
      (setf (smex-session-cursor session) cursor))
    session))

(defvar *smex-sessions* (make-hash-table :test #'eq)
  "frame -> SMEX-SESSION。选择状态按 frame 隔离；同 buffer 两窗互不影响。")

(defun smex-session-for-frame (frame &key create)
  "FRAME 的 M-x 会话；CREATE 为真时没有就新建。"
  (or (gethash frame *smex-sessions*)
      (and create
           (setf (gethash frame *smex-sessions*)
                 (make-smex-session frame)))))

(defun smex-session-reset (session command-table prompt)
  "开始一次新的 M-x：清掉上一次的查询、候选、选中与滚动。"
  (setf (smex-session-command-table session) command-table
        (smex-session-prompt session) (or prompt "M-x ")
        (smex-session-query session) ""
        (smex-session-candidates session) '()
        (smex-session-scroll session) 0
        (smex-session-overlay session) nil)
  (smex-session-rebuild session :preserve-name nil)
  session)

(defun smex-session-follow-selection (session)
  "让选中项落在浮层可见的那几行里。"
  (let* ((candidates (smex-session-candidates session))
         (count (length candidates))
         (selected (smex-session-selected session))
         (scroll (smex-session-scroll session))
         (limit (max 0 (- count +smex-overlay-rows+))))
    (when (minusp selected)
      (setf selected 0))
    (when (< selected scroll)
      (setf scroll selected))
    (when (>= selected (+ scroll +smex-overlay-rows+))
      (setf scroll (- selected (1- +smex-overlay-rows+))))
    (setf (smex-session-scroll session) (max 0 (min scroll limit)))
    session))

;;; ---------------------------------------------------------------------------
;;; FM1.4：M-x 的 modal binding（port focus 的唯一写点）
;;; ---------------------------------------------------------------------------
;;;
;;; 读键仍是 smex 自己的 read-gesture 循环；binding 只负责“M-x 期间键盘归迷你缓冲”
;;; 和关闭时恢复打开前的焦点。选中项就是 SESSION 的 list-cursor，与 binding 同身份。

(defclass smex-focus-frame (eikonal.focus:focus-frame)
  ((port :initarg :port :reader smex-focus-frame-port)
   (restore-target :initarg :restore-target :initform nil
                   :accessor smex-focus-frame-restore-target)))

(defmethod eikonal.focus::%frame-port-focus-apply ((frame smex-focus-frame) target)
  "M-x binding 的唯一 port-focus 写点；关闭（TARGET NIL）恢复打开前窗格。"
  (let* ((port (smex-focus-frame-port frame))
         ; swallow-ok: M-x 浮层是可选 UI；主题/字体/几何/读取失败回落到隐藏/取消，不影响命令循环
         (before (and port (ignore-errors (clim:port-keyboard-input-focus port))))
         (target (or target (smex-focus-frame-restore-target frame))))
    (when (and port target)
      (eikonal.clim:activate-sheet-input-focus target))
    (lambda ()
      (when (and port before)
        ; swallow-ok: M-x 浮层是可选 UI；主题/字体/几何/读取失败回落到隐藏/取消，不影响命令循环
        (ignore-errors
          (eikonal.clim:activate-sheet-input-focus before))))))

(defvar *smex-focus-frames* (make-hash-table :test #'eq)
  "frame -> M-x modal binding 宿主。每 frame 同时只有一次 M-x。")

(defvar *smex-focus-gesture-reader* nil
  "GUI 注入的 binding 读键函数 (FOCUS &key TIMEOUT)。")

(defvar *smex-focus-gesture-unreader* nil
  "GUI 注入的 binding 放回键函数 (FOCUS GESTURE)。")

(defun smex-focus-open (frame pane cursor)
  (let ((focus (or (gethash frame *smex-focus-frames*)
                   (setf (gethash frame *smex-focus-frames*)
                         (make-instance 'smex-focus-frame
                                        :port (clim:port frame)
                                        :restore-target
                                        ; swallow-ok: M-x 浮层是可选 UI；主题/字体/几何/读取失败回落到隐藏/取消，不影响命令循环
                                        (ignore-errors
                                          (clim:port-keyboard-input-focus
                                           (clim:port frame))))))))
    (eikonal.focus:activate-binding focus cursor
                                    :kind :mx
                                    :pane pane
                                    :event-target pane
                                    :reason :modal-push)
    ;; FM2 S3：M-x 也是 manager 里的一层 modal。
    (eikonal.editor.base::frame-focus-modal-enter
     frame focus :kind :modal :owner :mx
     :cursor cursor :event-target pane)
    focus))

(defun smex-focus-close (frame)
  (let ((focus (gethash frame *smex-focus-frames*)))
    (when focus
      (eikonal.focus::deactivate-binding focus :reason :modal-pop)
      (eikonal.editor.base::frame-focus-modal-leave frame focus)
      (remhash frame *smex-focus-frames*))
    focus))

(defun smex-focus-activate (frame)
  "点浮层时确认 M-x binding：把 port focus 交回 event-target，不 push 第二层。"
  (let* ((focus (gethash frame *smex-focus-frames*))
         (binding (and focus (eikonal.focus:current-binding focus))))
    (when (and focus binding)
      (eikonal.clim:activate-sheet-input-focus
       (eikonal.focus:binding-event-target binding))
      t)))

;;; ---------------------------------------------------------------------------
;;; 浮层：按 frame 存
;;; ---------------------------------------------------------------------------

(defvar *smex-overlays* (make-hash-table :test #'eq)
  "frame -> 正在显示的候选浮层。每个 frame 只挂自己那一层。")

(defun smex-overlay-fill ()
  ; swallow-ok: M-x 浮层是可选 UI；主题/字体/几何/读取失败回落到隐藏/取消，不影响命令循环
  (or (ignore-errors (theme-face-ink :completion-overlay :background nil))
      clim:+white+))

(defun smex-overlay-backdrop-ink ()
  "圆角卡片外面的那圈底色（= 主题页面底色）。

浮层矮一点、窄一点之后，卡片圆角外的像素仍由窗格背景填；用页面底色而不是写死
白色，深色主题下圆角才不会镶一圈白。"
  ; swallow-ok: M-x 浮层是可选 UI；主题/字体/几何/读取失败回落到隐藏/取消，不影响命令循环
  (or (ignore-errors (theme-face-background-ink :default nil))
      clim:+white+))

(defun smex-overlay-foreground-ink ()
  ; swallow-ok: M-x 浮层是可选 UI；主题/字体/几何/读取失败回落到隐藏/取消，不影响命令循环
  (or (ignore-errors (theme-face-ink :completion-overlay :foreground nil))
      clim:+black+))

(defun smex-overlay-border-ink ()
  "浮层四周那圈 1px 边框。

用 `:shadow`（次要文字灰）而不是 `COMPLETION-OVERLAY-BORDER`：后者在浅色主题里是
#e1e4e8，白底整宽面板上几乎看不见；这里要的是一条能分清「浮层/编辑器」的界线。"
  ; swallow-ok: M-x 浮层是可选 UI；主题/字体/几何/读取失败回落到隐藏/取消，不影响命令循环
  (or (ignore-errors (theme-face-ink :shadow :foreground nil))
      (clim:make-gray-color 0.55)))

(defun smex-overlay-window-inactive-p (pane)
  "PANE 所属的 OS 窗口是否已经失焦。"
  (and pane
       (eq :inactive
           ; swallow-ok: M-x overlay focus color is display-only; unknown focus uses active colors
           (ignore-errors
             (eikonal.focus:frame-focus-state (clim:pane-frame pane))))))

(defun smex-overlay-selected-ink (&optional pane)
  ; swallow-ok: M-x 浮层是可选 UI；主题/字体/几何/读取失败回落到隐藏/取消，不影响命令循环
  (let ((inactive-p (smex-overlay-window-inactive-p pane)))
    ; swallow-ok: M-x overlay color is display-only; theme failure falls back to hard-coded colors
    (or (ignore-errors
          (theme-face-ink (if inactive-p
                              :selection-inactive
                              :completion-overlay-selected)
                          :background nil))
        (if inactive-p
            (clim:make-gray-color 0.91)
            (clim:make-rgb-color 0.86 0.92 1.00)))))

(defun smex-overlay-caret-ink (pane)
  "M-x 查询输入的光标：活动时蓝，失焦时灰。"
  (if (smex-overlay-window-inactive-p pane)
      ; swallow-ok: M-x 浮层是可选 UI；主题/字体/几何/读取失败回落到隐藏/取消，不影响命令循环
      (or (ignore-errors
            (theme-face-ink :cursor-inactive :background nil))
          (clim:make-gray-color 0.62))
      clim:+blue+))

(defun smex-overlay-selected-text-ink ()
  ; swallow-ok: M-x 浮层是可选 UI；主题/字体/几何/读取失败回落到隐藏/取消，不影响命令循环
  (or (ignore-errors
        (theme-face-ink :completion-overlay-selected :foreground nil))
      clim:+black+))

(defun smex-overlay-key-ink ()
  ; swallow-ok: M-x 浮层是可选 UI；主题/字体/几何/读取失败回落到隐藏/取消，不影响命令循环
  (or (ignore-errors (theme-face-ink :shadow :foreground nil))
      (clim:make-gray-color 0.45)))

(defun smex-overlay-row-height (pane)
  "一行候选的高度：够放正文字号，又比正文行紧一点。"
  (max 22 (round (* 1.25 (smex-pane-font-size pane)))))

(defun smex-overlay-height (pane)
  "加高后的迷你缓冲高度；行数固定，候选少了就留白，免得选一项就跳一下。"
  (let ((row-height (smex-overlay-row-height pane)))
    (+ (* (1+ +smex-overlay-rows+) row-height)
       (* +smex-overlay-rows+ +smex-overlay-row-gap+)
       (* 2 +smex-overlay-padding+))))

(defun smex-overlay-scale (pane)
  "浮层相对 26px 基准字符号的缩放比例（0.7 档约 0.69）。"
  (max 0.5 (/ (smex-pane-font-size pane) 26.0)))

(defun smex-overlay-panel-width (parent reference)
  "命令面板的宽度：PARENT 减去两侧留白（比整窗略窄，浮起来像一张卡片）。

留白按字号缩放（26px 档 22px，0.7 档约 15px），居中；不再贴着窗口两边。
"
  (let* ((scale (smex-overlay-scale reference))
         ; swallow-ok: M-x 浮层是可选 UI；主题/字体/几何/读取失败回落到隐藏/取消，不影响命令循环
         (parent-width (or (ignore-errors
                             (round (clim:bounding-rectangle-width parent)))
                           800))
         (margin (round (* 22 scale))))
    (max 240 (- parent-width margin margin))))

(defun smex-overlay-bottom-gap (frame reference)
  "面板底边离窗口底部的距离：迷你缓冲 + 底部 info 条 + 10@26px 的缝。

frame 底下是两层同样高的横条（info 行 + 迷你缓冲）。只减迷你缓冲那一层的话，
面板会压进 info 行里（截图里最后一行被状态栏盖住）。
"
  (let* ((scale (smex-overlay-scale reference))
         (gap (round (* 10 scale)))
         ; swallow-ok: M-x 浮层是可选 UI；主题/字体/几何/读取失败回落到隐藏/取消，不影响命令循环
         (minibuffer (ignore-errors (clim:frame-standard-input frame)))
         (minibuffer-height (if minibuffer
                                ; swallow-ok: M-x 浮层是可选 UI；主题/字体/几何/读取失败回落到隐藏/取消，不影响命令循环
                                (or (ignore-errors
                                      (round (clim:bounding-rectangle-height
                                              minibuffer)))
                                    0)
                                0)))
    (+ (* 2 minibuffer-height) gap)))

(defun smex-pane-font-size (pane)
  "PANE 的正文字号；读不到就按本树默认的 26px 估。"
  ; swallow-ok: M-x 浮层是可选 UI；主题/字体/几何/读取失败回落到隐藏/取消，不影响命令循环
  (or (ignore-errors
        (let ((size (clim:text-style-size (clim:medium-text-style pane))))
          (and (numberp size) size)))
      26))

(defun smex-overlay-font-family (pane)
  "浮层正文的字体族：跟迷你缓冲同一族。

M-x 浮层是迷你缓冲的加高版，但 APPLICATION-PANE 默认族是 :SANS-SERIF；迷你缓冲的
:TEXT-STYLE 是 MINIBUFFER-TEXT-STYLE（聊天族，用户把聊天族设成 “JetBrains Mono”
时它就是 JetBrains）。不显式跟过去，M-x 框会一直是比例字，和其它输入行不是一套。

只换族，字号/face 仍按浮层自己的（见 SMEX-OVERLAY-TEXT-STYLE）；拿不到迷你缓冲时
保持 PANE 自己的族。"
  ; swallow-ok: M-x 浮层是可选 UI；主题/字体/几何/读取失败回落到隐藏/取消，不影响命令循环
  (let* ((frame (ignore-errors (clim:pane-frame pane)))
         ; swallow-ok: M-x 浮层是可选 UI；主题/字体/几何/读取失败回落到隐藏/取消，不影响命令循环
         (mini (and frame (ignore-errors (clim:frame-standard-input frame))))
         ; swallow-ok: M-x 浮层是可选 UI；主题/字体/几何/读取失败回落到隐藏/取消，不影响命令循环
         (style (and mini (or (ignore-errors (clim:pane-text-style mini))
                              ; swallow-ok: M-x 浮层是可选 UI；主题/字体/几何/读取失败回落到隐藏/取消，不影响命令循环
                              (ignore-errors (clim:medium-text-style mini))))))
    ; swallow-ok: M-x 浮层是可选 UI；主题/字体/几何/读取失败回落到隐藏/取消，不影响命令循环
    (or (and style (ignore-errors (clim:text-style-family style)))
        ; swallow-ok: M-x 浮层是可选 UI；主题/字体/几何/读取失败回落到隐藏/取消，不影响命令循环
        (ignore-errors (clim:text-style-family (clim:pane-text-style pane)))
        :fix)))

(defun smex-overlay-text-style (pane)
  "浮层文字样式：PANE 自己的字号/face + 迷你缓冲的族。

给 RENDER-NODE 的 context 与 SMEX-KEY-TEXT-STYLE 共用，测量与绘制因此同族。
PANE 还没 engraft、读不到样式时按 PANE 的字号拼一个。"
  ; swallow-ok: M-x 浮层是可选 UI；主题/字体/几何/读取失败回落到隐藏/取消，不影响命令循环
  (let ((own (or (ignore-errors (clim:pane-text-style pane))
                 ; swallow-ok: M-x 浮层是可选 UI；主题/字体/几何/读取失败回落到隐藏/取消，不影响命令循环
                 (ignore-errors (clim:medium-text-style pane)))))
    (if own
        (clim:merge-text-styles
         (clim:make-text-style (smex-overlay-font-family pane) nil nil)
         own)
        (clim:make-text-style (smex-overlay-font-family pane)
                              :roman (smex-pane-font-size pane)))))

(defun smex-key-text-style (pane)
  "候选右边按键提示的小一号等宽样式；只作为 text-run 的 :TEXT-STYLE 属性。

族跟浮层正文一致（迷你缓冲族）；以前硬编码 :FIX，框换成 JetBrains 后按键列会不跟。"
  (clim:make-text-style (smex-overlay-font-family pane)
                        :roman
                        (max 12 (- (smex-pane-font-size pane) 6))))

(defun smex-doc-text-style (pane)
  "候选说明的样式：族跟正文，face 叠 :ITALIC（Doom/vertico 的说明是斜体）。

字号仍按浮层自己的；:CHAT 族没有真斜体时后端会退回同族 Regular。"
  (clim:merge-text-styles
   (clim:make-text-style (smex-overlay-font-family pane) :italic nil)
   (smex-overlay-text-style pane)))

(defun smex-command-docstring (command)
  "候选后面那句说明：命令 docstring 的第一行（去掉首尾空白）；没有给 NIL。

Doom/vertico 在候选右边显示的就是 docstring 首行；这里只取首行，避免两行说明把
行高撑乱。"
  ; swallow-ok: M-x 浮层是可选 UI；主题/字体/几何/读取失败回落到隐藏/取消，不影响命令循环
  (let ((doc (and command (ignore-errors (documentation command 'function)))))
    (when (and doc (plusp (length doc)))
      (let* ((end (or (position #\Newline doc) (length doc)))
             (line (string-trim '(#\Space #\Tab #\Return) (subseq doc 0 end))))
        (and (plusp (length line)) line)))))

(defun smex-text-attributes (ink text-style)
  "把可选的 :INK / :TEXT-STYLE 拼成属性表。

不能写 `(remove nil (list :ink ink :text-style text-style))`：TEXT-STYLE 为 NIL 时
它只删掉值、留下孤零零的 `:text-style` 键，变成奇数长度 plist，RENDER-NODE 当场报
`malformed property list` —— 浮层每次绘制都因此报错，只剩一块空白。"
  (append (and ink (list :ink ink))
          (and text-style (list :text-style text-style))))

(defun smex-render-context (pane &key ink)
  "rich-text 绘制上下文：默认样式跟迷你缓冲同族，文字颜色按调用方给的 INK。"
  (make-render-context
   :text-style (smex-overlay-text-style pane)
   :ink (or ink (smex-overlay-foreground-ink))))

(defun smex-text-node (string &key ink text-style)
  "把一段文字包成核心 rich-text 的 text-run；属性只写 :INK / :TEXT-STYLE。"
  (make-text-run string :attributes (smex-text-attributes ink text-style)))

(defun smex-text-metrics (pane string &key ink text-style)
  "STRING 在 PANE 上的 (宽 ascent descent)；量不到按半字号估宽。"
  (let* ((node (smex-text-node string :ink ink :text-style text-style))
         ; swallow-ok: M-x 浮层是可选 UI；主题/字体/几何/读取失败回落到隐藏/取消，不影响命令循环
         (metrics (ignore-errors
                    (multiple-value-list
                     (node-metrics node pane (smex-render-context pane :ink ink))))))
    (or metrics
        (list (round (* (length string) 0.5 (smex-pane-font-size pane)))
              (smex-pane-font-size pane)
              0))))

(defun smex-text-width (pane string &key ink text-style)
  (first (smex-text-metrics pane string :ink ink :text-style text-style)))

(defun smex-draw-text (pane string x baseline &key ink text-style)
  "用核心 rich-text 的 RENDER-NODE 画一段文字；返回宽度。"
  (render-node (smex-text-node string :ink ink :text-style text-style)
               pane (smex-render-context pane :ink ink)
               x baseline))

(defun smex-row-baseline (pane string row-y row-height &key ink text-style)
  "让 STRING 在 [ROW-Y, ROW-Y+ROW-HEIGHT) 里垂直居中时的基线。"
  (let* ((metrics (smex-text-metrics pane string :ink ink :text-style text-style))
         (ascent (second metrics))
         (descent (third metrics)))
    (+ row-y (floor (- (+ row-height ascent (- descent)) 2) 2))))

(defun smex-overlay-fit-string (pane string max-width &optional style ink)
  "把 STRING 截到 MAX-WIDTH 像素以内，尾巴补省略号；放得下就原样返回。"
  (if (<= (smex-text-width pane string :ink ink :text-style style) max-width)
      string
      (let* ((ellipsis "…")
             (ellipsis-width (smex-text-width pane ellipsis
                                              :ink ink :text-style style))
             (limit (max 0 (- max-width ellipsis-width)))
             (low 0)
             (high (length string)))
        ;; 二分找放得下的最长前缀；候选名是命令名，几十个字符，二分足够。
        (loop while (< low high)
              for middle = (ceiling (+ low high) 2)
              do (if (<= (smex-text-width
                          pane (subseq string 0 middle)
                          :ink ink :text-style style)
                         limit)
                     (setf low middle)
                     (setf high (1- middle))))
        (concatenate 'string (subseq string 0 low) ellipsis))))

(defun smex-overlay-range (count selected scroll)
  "浮层要画的 [START, END) 与选中行；纯函数，审计直接验。"
  (declare (ignore selected))
  (let* ((count (max 0 count))
         (scroll (max 0 (min scroll (max 0 (- count +smex-overlay-rows+)))))
         (start scroll)
         (end (min count (+ scroll +smex-overlay-rows+))))
    (values start end)))

(defclass smex-overlay-pane (clim:sheet-overlay-mixin clim:application-pane)
  ((%frame :initarg :smex-frame :reader smex-overlay-pane-frame)
   ;; SM2.4：上一帧画了什么（几何 + 表头 + 12 行模型）；局部重画靠它比较。
   (%paint-state :initform nil :accessor smex-overlay-paint-state))
  (:default-initargs
   :background clim:+white+
   :display-function 'display-smex-overlay
   :display-time t
   :incremental-redisplay nil
   :pointer-cursor :hand))

(defmethod clim:handle-event ((pane smex-overlay-pane)
                              (event clim:pointer-button-press-event))
  "点浮层只做一件事：把键盘焦点交回迷你缓冲。

M-x 的读键循环读的是迷你缓冲输入流；不抢回来，点完浮层后续按键就进不了选择器。
选行仍然只认键盘（鼠标不 hover、不点选）。
"
  (declare (ignore event))
  ; swallow-ok: M-x 浮层是可选 UI；主题/字体/几何/读取失败回落到隐藏/取消，不影响命令循环
  (ignore-errors
    (smex-focus-activate (smex-overlay-pane-frame pane))))

(defun smex-overlay-parent (frame)
  "浮层的父：迷你缓冲所在的 VRACK；没有窗口时给 NIL。"
  (extended-command-overlay-parent frame))

(defun smex-overlay-for-frame (frame)
  "FRAME 当前显示的浮层；没有给 NIL。"
  (gethash frame *smex-overlays*))

(defun smex-overlay-session (overlay)
  (and overlay
       (smex-session-for-frame (smex-overlay-pane-frame overlay))))

(defun smex-overlay-candidates (overlay)
  (let ((session (smex-overlay-session overlay)))
    (and session (smex-session-candidates session))))

(defun smex-overlay-selected (overlay)
  (let ((session (smex-overlay-session overlay)))
    (and session (smex-session-selected session))))

(defun smex-overlay-scroll (overlay)
  (let ((session (smex-overlay-session overlay)))
    (and session (smex-session-scroll session))))

(defun smex-overlay-query (overlay)
  (let ((session (smex-overlay-session overlay)))
    (and session (smex-session-query session))))

(defun smex-overlay-prompt (overlay)
  (let ((session (smex-overlay-session overlay)))
    (and session (smex-session-prompt session))))

(defun smex-overlay-command-table (overlay)
  (let ((session (smex-overlay-session overlay)))
    (and session (smex-session-command-table session))))

(defun smex-draw-overlay-chrome (pane width height radius)
  "画浮层的底/边框。SM2.2：不再每键整块圆角填充。

窗格背景已经是卡片色（整块底色一次普通矩形填充），所以这里只把四个圆角外的
小方块扣回页面底色，再补回 1/4 椭圆；最后描 1px 圆角边框。整块 AA 填充
（`DRAW-ROUNDED-RECTANGLE* :FILLED T`）会让每键多花 10–15 ms，面积却只有
四角这几百像素需要真正混合。
"
  (let ((fill (smex-overlay-fill))
        (backdrop (smex-overlay-backdrop-ink))
        (x2 (1- width))
        (y2 (1- height)))
    (when (and (plusp radius)
               (>= x2 (* 2 radius))
               (>= y2 (* 2 radius)))
      (flet ((mask (x y)
               (clim:draw-rectangle* pane x y (+ x radius) (+ y radius)
                                     :filled t :ink backdrop))
             (restore (cx cy start end)
               (clim:draw-ellipse* pane cx cy radius 0 0 radius
                                   :start-angle start :end-angle end
                                   :filled t :ink fill)))
        (mask 0 0)
        (mask (- x2 radius) 0)
        (mask 0 (- y2 radius))
        (mask (- x2 radius) (- y2 radius))
        ;; 圆心与角度和 DRAW-ROUNDED-RECTANGLE* 一致：左上 π/2→π，右上 0→π/2，
        ;; 左下 π→3π/2，右下 3π/2→2π。
        (restore radius radius (/ pi 2) pi)
        (restore (- x2 radius) radius 0 (/ pi 2))
        (restore radius (- y2 radius) pi (* 3/2 pi))
        (restore (- x2 radius) (- y2 radius) (* 3/2 pi) (* 2 pi))))
    (eikonal.clim.extensions:draw-rounded-rectangle*
     pane 0 0 x2 y2
     :radius radius :filled nil
     :ink (smex-overlay-border-ink) :line-thickness 1)))

(defvar *smex-overlay-incremental-p* nil
  "非 NIL 时 DISPLAY-SMEX-OVERLAY 相对上一帧做局部重画。

只在浮层内容/选中变化、几何与配色都没变的刷新里绑定（SM2.4；见
`SMEX-OVERLAY-REFRESH`）。外部重画（浮层被别的 pane 盖住后补画）必须整块重画，
所以默认 NIL 时不走这条快路径。
")

(defun smex-overlay-geometry (pane)
  "一次算好浮层的几何与配色；整块绘制与局部重画共用。"
  ; swallow-ok: M-x 浮层是可选 UI；主题/字体/几何/读取失败回落到隐藏/取消，不影响命令循环
  (let* ((width (max 1 (or (ignore-errors
                             (round (clim:bounding-rectangle-width pane)))
                           800)))
         ; swallow-ok: M-x 浮层是可选 UI；主题/字体/几何/读取失败回落到隐藏/取消，不影响命令循环
         (height (max 1 (or (ignore-errors
                              (round (clim:bounding-rectangle-height pane)))
                            (smex-overlay-height pane))))
         (row-height (smex-overlay-row-height pane))
         (scale (smex-overlay-scale pane))
         (radius (max 6 (round (* 12 scale))))
         ;; 文字从圆角弧线右边开始，别让首字压进切角。
         (pad (max radius (round (* 8 scale))))
         (gap-x (max 4 (round (* 8 scale))))
         (row-inset (max 4 (round (* 6 scale))))
         ;; 说明列的固定缩进（Doom/vertico 约 30% 宽）；名字+按键不够位置时让位。
         (doc-x (max (+ pad 140) (round (* width 0.30)))))
    (list :width width :height height :row-height row-height :radius radius
          :pad pad :gap-x gap-x :row-inset row-inset
          :doc-x doc-x :doc-max (max 40 (- width doc-x pad))
          :fill (smex-overlay-fill)
          :border (smex-overlay-border-ink)
          :foreground (smex-overlay-foreground-ink)
          :dim (smex-overlay-key-ink)
          :selected-ink (smex-overlay-selected-ink pane)
          :selected-fg (smex-overlay-selected-text-ink))))

(defun smex-overlay-row-model (pane geometry session index selected)
  "第 INDEX 条候选这一帧要画的 (NAME KEY DOC CHOSEN)；越界给 NIL。

截断后的文字也放进模型，局部重画可以直接比较「这一行有没有变」。
"
  (let ((candidates (smex-session-candidates session)))
    (when (< index (length candidates))
      (let* ((candidate (nth index candidates))
             (command (smex-candidate-command candidate))
             (name (smex-candidate-name candidate))
             (key (smex-command-key-string
                   command (smex-session-command-table session)))
             (doc (smex-command-docstring command))
             (chosen (= index selected))
             (ink (if chosen (getf geometry :selected-fg)
                      (getf geometry :foreground)))
             (key-ink (if chosen (getf geometry :selected-fg)
                          (getf geometry :dim)))
             (key-text (and key (format nil "(~a)" key)))
             (key-width (and key-text
                             (smex-text-width
                              pane key-text :ink key-ink
                              :text-style (smex-key-text-style pane))))
             (name-limit (max 48
                              (- (getf geometry :doc-x) (getf geometry :pad)
                                 (if key-width
                                     (+ key-width (getf geometry :gap-x))
                                     0))))
             (name-text (smex-overlay-fit-string
                         pane name name-limit nil ink))
             (name-width (smex-text-width pane name-text :ink ink))
             (key-max (max 24 (- (getf geometry :doc-x) (getf geometry :pad)
                                 name-width (getf geometry :gap-x))))
             (doc-text (and doc
                            (smex-overlay-fit-string
                             pane doc (getf geometry :doc-max)
                             (smex-doc-text-style pane) key-ink))))
        (list name-text
              (and key-text
                   (smex-overlay-fit-string pane key-text key-max nil key-ink))
              doc-text
              chosen)))))

(defun smex-overlay-model (pane session)
  "当前会话在 PANE 上应该是什么样：几何 + 表头 + 12 行模型。

这是绘制与差分的唯一输入；比较前后两份 state 就知道哪几行要重画。
"
  (let* ((geometry (smex-overlay-geometry pane))
         (candidates (smex-session-candidates session))
         (count (length candidates))
         (selected (smex-session-selected session))
         (scroll (smex-session-scroll session))
         (rows (make-array +smex-overlay-rows+ :initial-element nil)))
    (multiple-value-bind (start end)
        (smex-overlay-range count selected scroll)
      (loop for slot from 0 below +smex-overlay-rows+
            for index = (+ start slot)
            when (< index end)
              do (setf (aref rows slot)
                       (smex-overlay-row-model
                        pane geometry session index selected)))
      (append geometry
              (list :count count :selected selected :scroll scroll
                    :start start :end end
                    :header
                    (list (if (plusp count)
                              (format nil "~d/~d" (max 1 (1+ selected)) count)
                              "0/0")
                          (or (smex-session-prompt session) "M-x ")
                          (smex-session-query session))
                    :rows rows)))))

(defun smex-overlay-paint-header (pane state)
  "画表头 `1/N M-x 查询` + 块光标；先擦掉表头那一条（保留边框）。"
  (let* ((row-height (getf state :row-height))
         (width (getf state :width))
         (pad (getf state :pad))
         (gap-x (getf state :gap-x))
         (fg (getf state :foreground))
         (dim (getf state :dim))
         (header (getf state :header))
         (count-text (first header))
         (prompt (second header))
         (query (third header)))
    (clim:draw-rectangle* pane 1 1 (- width 2) (1- row-height)
                          :filled t :ink (getf state :fill))
    (let* ((baseline (smex-row-baseline pane "M" 0 row-height :ink fg))
           (metrics (smex-text-metrics pane "M" :ink fg))
           (ascent (second metrics))
           (descent (third metrics))
           (x pad))
      (smex-draw-text pane count-text x baseline :ink dim)
      (incf x (+ (smex-text-width pane count-text :ink dim) gap-x))
      (smex-draw-text pane prompt x baseline :ink fg)
      (incf x (smex-text-width pane prompt :ink fg))
      (smex-draw-text pane query x baseline :ink fg)
      (let ((caret-x (+ x (smex-text-width pane query :ink fg) 1)))
        ;; CG1.3：候选浮层的输入光标也走高亮记录。
        (clim:replay-output-record
         (eikonal.typesetting.clim:make-typeset-highlight-record
          caret-x (- baseline ascent) 2 (+ ascent descent)
          :ink (smex-overlay-caret-ink pane) :role :caret)
         pane)))))

(defun smex-overlay-paint-row (pane state slot)
  "画第 SLOT 行（0 起，表头不计）；先铺整行底色再画内容。"
  (let* ((row-height (getf state :row-height))
         (width (getf state :width))
         (row-y (+ row-height
                   (* slot (+ row-height +smex-overlay-row-gap+))))
         (model (aref (getf state :rows) slot)))
    ;; CG1.3：候选行的整行底色走高亮记录。
    (clim:replay-output-record
     (eikonal.typesetting.clim:make-typeset-highlight-record
      1 row-y (- width 2) row-height
      :ink (getf state :fill) :role :candidate)
     pane)
    (when (and (zerop (getf state :count)) (zerop slot))
      (let ((text "[没有匹配]"))
        (smex-draw-text pane text (getf state :pad)
                        (smex-row-baseline pane text row-y row-height
                                           :ink (getf state :dim))
                        :ink (getf state :dim))))
    (when model
      (destructuring-bind (name-text key-text doc-text chosen) model
        (let* ((fg (getf state :foreground))
               (dim (getf state :dim))
               (selected-fg (getf state :selected-fg))
               (ink (if chosen selected-fg fg))
               (key-ink (if chosen selected-fg dim))
               (radius (getf state :radius))
               (row-inset (getf state :row-inset)))
          (when chosen
            (eikonal.clim.extensions:draw-rounded-rectangle*
             pane row-inset row-y (- width row-inset)
             (+ row-y row-height)
             :radius (min radius (floor row-height 2))
             :filled t :ink (getf state :selected-ink)))
          (let* ((baseline (smex-row-baseline
                            pane name-text row-y row-height :ink ink))
                 (name-width (smex-text-width pane name-text :ink ink)))
            (smex-draw-text pane name-text (getf state :pad) baseline :ink ink)
            (when key-text
              (smex-draw-text pane key-text
                              (+ (getf state :pad) name-width
                                 (getf state :gap-x))
                              baseline :ink key-ink
                              :text-style (smex-key-text-style pane)))
            (when doc-text
              (smex-draw-text pane doc-text (getf state :doc-x) baseline
                              :ink key-ink
                              :text-style (smex-doc-text-style pane)))))))))

(defun smex-overlay-paint-all (pane state)
  "整块重画：铺底、圆角边框、表头、12 行。"
  (let ((width (getf state :width))
        (height (getf state :height)))
    ;; SM2.2：不再用 DRAW-ROUNDED-RECTANGLE* 整块填充（每键多花 10 ms 级），
    ;; 整块底色一次普通矩形填充就够；四角由 CHROME 扣回页面色。
    (clim:draw-rectangle* pane 0 0 (1- width) (1- height)
                          :filled t :ink (getf state :fill))
    (smex-draw-overlay-chrome pane width height (getf state :radius))
    (smex-overlay-paint-header pane state)
    (dotimes (slot +smex-overlay-rows+)
      (smex-overlay-paint-row pane state slot))))

(defun smex-overlay-state-compatible-p (old new)
  "OLD 与 NEW 的几何一致、可以只重画变化的行吗。"
  (and old
       (eql (getf old :width) (getf new :width))
       (eql (getf old :height) (getf new :height))
       (eql (getf old :row-height) (getf new :row-height))
       (eql (getf old :radius) (getf new :radius))
       (eql (getf old :pad) (getf new :pad))
       (eql (getf old :gap-x) (getf new :gap-x))
       (eql (getf old :row-inset) (getf new :row-inset))
       (eql (getf old :doc-x) (getf new :doc-x))
       (eql (getf old :doc-max) (getf new :doc-max))
       ;; 配色变了（主题切换）就整块重画：四角遮罩和 1px 边框都要跟着换。
       (equal (getf old :fill) (getf new :fill))
       (equal (getf old :border) (getf new :border))
       (equal (getf old :foreground) (getf new :foreground))
       (equal (getf old :dim) (getf new :dim))
       (equal (getf old :selected-ink) (getf new :selected-ink))
       (equal (getf old :selected-fg) (getf new :selected-fg))))

(defun smex-overlay-paint-diff (pane old new)
  "只重画表头和内容变了的行；OLD/NEW 是两份 PAINT-STATE。"
  (unless (equal (getf old :header) (getf new :header))
    (smex-overlay-paint-header pane new))
  (dotimes (slot +smex-overlay-rows+)
    (unless (equal (aref (getf old :rows) slot)
                   (aref (getf new :rows) slot))
      (smex-overlay-paint-row pane new slot))))

(defun display-smex-overlay (frame pane)
  "画 Doom/vertico 风格的选择器：整行宽的平铺列表。

第一行 `1/N M-x 查询`，下面每行「命令名 (按键)  斜体说明」；选中行整行铺底色。
不再是居中的圆角卡片：没有描边、没有阴影、没有外侧留白，列表占满窗格宽度。
文字仍走核心 rich-text 的 text-run/RENDER-NODE；底色/光标这些 chrome 才用 CLIM。

SM2.4：绑定 `*SMEX-OVERLAY-INCREMENTAL-P*` 且几何没变时，只重画表头和变化的
行；外部重画（别的 pane 把浮层盖掉之后的补画）不绑它，仍然整块重画。
"
  (let ((session (gethash frame *smex-sessions*)))
    (if session
        (let* ((state (smex-overlay-model pane session))
               (old (smex-overlay-paint-state pane)))
          (cond ((and *smex-overlay-incremental-p*
                      (smex-overlay-state-compatible-p old state))
                 (smex-overlay-paint-diff pane old state))
                (t
                 (smex-overlay-paint-all pane state)))
          (setf (smex-overlay-paint-state pane) state))
        (let ((width (max 1 (round (clim:bounding-rectangle-width pane))))
              (height (max 1 (round (clim:bounding-rectangle-height pane)))))
          (clim:draw-rectangle* pane 0 0 (1- width) (1- height)
                                :filled t :ink (smex-overlay-fill))
          (smex-draw-overlay-chrome pane width height 8)))
    (finish-output pane)))

(defun smex-overlay-refresh (frame overlay)
  "直接把浮层重画到它的 medium；SM2.4 的局部快路径。

不调用 `REDISPLAY-FRAME-PANE`：它重画前会清掉输出记录，局部只画几行时整块卡片
会被清成空白（2026-12-08 实测截图）。直接绘制不产生输出记录；下一轮外部补画
（`REDISPLAY-FRAME-OVERLAYS`）仍走整块 `REDISPLAY-FRAME-PANE`，像素不会丢。
"
  (clim:with-output-buffered (overlay)
    ;; 关键：临时关掉输出记录、直接画到 medium。否则每个 DRAW-* 都会被记成输出
    ;; 记录并各自 flush（实测每次 ~7 ms，16 个字符要 270 ms）。父层的
    ;; REDISPLAY-FRAME-PANE 会清输出记录，局部只画几行时又会把整块卡片清空，
    ;; 所以这条快路径不进 REDISPLAY-FRAME-PANE。
    (clim:with-output-recording-options (overlay :record nil :draw t)
      (let ((*smex-overlay-incremental-p* t))
        (display-smex-overlay frame overlay)))))

;;; ---------------------------------------------------------------------------
;;; 与 eikonal 的浮层栈对接（可选依赖）
;;; ---------------------------------------------------------------------------

(defun %eikonal-overlay-open (frame pane)
  "把浮层登记进 EIKONAL 的浮层栈；拿不到那个包就什么都不做。

位置和重画仍由 smex 自己管。登记是为了让 frame 在**别人重画之后**把浮层再落一遍笔：
浮层没有自己的 mirror，聊天输入框的光标闪烁/流式刷新会把它盖掉，看上去就像
「候选框停在输入框后面」（见 eikonal 的 OVERLAY-LAYER.LISP）。"
  (let* ((package (find-package "EIKONAL.EDITOR.BASE"))
         (function (and package (find-symbol "OPEN-OVERLAY" package))))
    (when (and function (fboundp function))
      ; swallow-ok: M-x 浮层是可选 UI；主题/字体/几何/读取失败回落到隐藏/取消，不影响命令循环
      (ignore-errors (funcall function frame :extended-command
                              :pane pane :raise t)))))

(defun %eikonal-overlay-close (frame)
  (let* ((package (find-package "EIKONAL.EDITOR.BASE"))
         (function (and package (find-symbol "CLOSE-OVERLAY" package))))
    (when (and function (fboundp function))
      ; swallow-ok: M-x 浮层是可选 UI；主题/字体/几何/读取失败回落到隐藏/取消，不影响命令循环
      (ignore-errors (funcall function frame :extended-command :restore-focus nil)))))

(defun smex-overlay-create (frame)
  "在迷你缓冲所在的那层 rack 上造一块加高的迷你缓冲；窗口没准备好时给 NIL。"
  (let* ((parent (smex-overlay-parent frame))
         ; swallow-ok: M-x 浮层是可选 UI；主题/字体/几何/读取失败回落到隐藏/取消，不影响命令循环
         (pane (ignore-errors (clim:frame-standard-input frame))))
    (when (and parent (clim:sheet-grafted-p parent))
      (let* ((window-width (round (clim:bounding-rectangle-width parent)))
             (window-height (round (clim:bounding-rectangle-height parent)))
             (reference (or pane parent))
             ;; 比整窗略窄并居中：两侧留白让浮层像一张浮起来的卡片。
             (width (min (smex-overlay-panel-width parent reference)
                         window-width))
             (x (max 0 (round (- window-width width) 2)))
             ;; 仍在 info 行 + 迷你缓冲之上（Doom 的列表也贴着底栏）。
             (gap (smex-overlay-bottom-gap frame reference))
             ;; 浮层继承 SHEET-OVERLAY-MIXIN：rack 不把它当排版客户，既不按
             ;; min-height 压成 1px（实测），也不会把 rack 撑得比窗口还高。
             ;; 大小由这里显式给，位置由下面的 MOVE-SHEET 与 rack 的
             ;; ALLOCATE-SPACE :AFTER 一起钉在窗口底部。
             ;;
             ;; **高度要用浮层自己的字号算**：参照 PANE（迷你缓冲）和浮层默认的
             ;; text-style 字号不同，按参照算出来的高度比实际画出来的矮，最后一行
             ;; 会被自己的窗格裁掉（截图里 chat-refresh-full 只剩半行）。
             (overlay (clim:make-pane 'smex-overlay-pane
                                      :smex-frame frame
                                      ;; SM2.2：窗格底色直接铺卡片色，整块圆角填充
                                      ;; 交给 WINDOW-CLEAR；四角再用小遮罩扣回页面色。
                                      :background (smex-overlay-fill)
                                      :width width :height 10))
             (height (min (smex-overlay-height overlay)
                          window-height)))
        (clim:sheet-adopt-child parent overlay)
        (clim:resize-sheet overlay width height)
        (clim:move-sheet overlay x (- window-height height gap))
        ;; 最后再 RAISE：真的迷你缓冲 / 聊天输入框都是普通 frame pane，必须盖住它们。
        (clim:raise-sheet overlay)
        overlay))))

(defun smex-overlay-show (frame command-table candidates selected query prompt)
  "把查询与候选表放进这一 frame 的浮层并重画；没有窗口时给 NIL（调用方退回单行）。"
  (let* ((session (smex-session-for-frame frame :create t))
         (parent (smex-overlay-parent frame))
         (previous (gethash frame *smex-overlays*))
         (existing (and previous parent
                        (eq (clim:sheet-parent previous) parent)
                        previous)))
    ;; 父 sheet 变了（窗口重排/换 frame）：先摘掉旧浮层，别把它留在别的 rack 上。
    (when (and previous (not existing))
      (smex-overlay-hide frame))
    (let ((overlay (or existing (smex-overlay-create frame))))
      (setf (smex-session-command-table session) command-table
            (smex-session-candidates session) candidates
            (smex-session-selected session) selected
            (smex-session-query session) query
            (smex-session-prompt session) prompt
            (smex-session-overlay session) overlay)
      (when overlay
        (setf (gethash frame *smex-overlays*) overlay)
        ;; SM2.1：登记/raise 只在新浮层时做一次。以前每键都调 OPEN-OVERLAY，它内部
        ;; 会再 REDISPLAY-FRAME-PANE 一次；再加上下面这次，每键整块重画两遍。
        ;; 已有浮层只更新会话字段，z-order/焦点在创建时已经定好。
        (unless existing
          (%eikonal-overlay-open frame overlay))
        ;; 刚挂上去时 rack 的 allocate-space 已经把它摆到了面板外；再排一次让它落到
        ;; 最底下。只在**新建**时做，打字时不再动父 rack。
        (when (and (null existing) parent)
          (clim:allocate-space parent
                               (clim:bounding-rectangle-width parent)
                               (clim:bounding-rectangle-height parent)))
        (smex-session-follow-selection session)
        ;; SM2.4：内容变了的行 + 表头才重画；几何/主题变了仍走整块。
        (smex-overlay-refresh frame overlay))
      overlay)))

(defun smex-overlay-hide (frame)
  "摘掉 FRAME 的浮层并重画底下那几块；别的 frame 的浮层与会话不动。"
  (let* ((session (gethash frame *smex-sessions*))
         (overlay (or (and session (smex-session-overlay session))
                      (gethash frame *smex-overlays*)
                      ;; 兜底：注册表已经清掉、但 sheet 还挂在 rack 上（上一次清理中途
                      ;; 失败就会这样）。不扫一遍的话它永远留在输入框后面
                      ;; （用户 2026-11-03 报「C-g 之后候选框还在」）。
                      ; swallow-ok: M-x 浮层是可选 UI；主题/字体/几何/读取失败回落到隐藏/取消，不影响命令循环
                      (loop for child in (ignore-errors
                                          (clim:sheet-children
                                           (smex-overlay-parent frame)))
                            when (typep child 'smex-overlay-pane)
                              return child))))
    (when overlay
      (remhash frame *smex-overlays*)
      (%eikonal-overlay-close frame)
      (when session
        (setf (smex-session-overlay session) nil))
      (let ((parent (clim:sheet-parent overlay)))
        (when parent
          ; swallow-ok: M-x 浮层是可选 UI；主题/字体/几何/读取失败回落到隐藏/取消，不影响命令循环
          (ignore-errors (clim:sheet-disown-child parent overlay))))
      ; swallow-ok: M-x 浮层是可选 UI；主题/字体/几何/读取失败回落到隐藏/取消，不影响命令循环
      (ignore-errors (clim:redisplay-frame-panes frame :force-p t)))
    ;; 找不到 sheet 也要重画一次：注册表被清掉、像素还留在屏幕上时（上一次收尾中途
    ;; 失败就会这样），只按注册表判断就永远收不掉。
    ; swallow-ok: M-x 浮层是可选 UI；主题/字体/几何/读取失败回落到隐藏/取消，不影响命令循环
    (ignore-errors (clim:redisplay-frame-panes frame :force-p t))
    overlay))

(defmethod clim:allocate-space :after ((pane clim:vrack-pane) width height)
  "浮层是 rack 的**额外**孩子（不在 :LAYOUTS 里），每次重排都会被摆到外面；
这里把它拉回窗口最底下那一条。只认浮层自己的父，不影响别的 rack。"
  (declare (ignore width))
  ; swallow-ok: M-x 浮层是可选 UI；主题/字体/几何/读取失败回落到隐藏/取消，不影响命令循环
  (let* ((frame (ignore-errors (clim:pane-frame pane)))
         (overlay (and frame (gethash frame *smex-overlays*))))
    (when (and overlay (eq (clim:sheet-parent overlay) pane))
      (let* ((rack-height (or height 0))
             ;; 加了浮层之后 rack 自己会变高（多出一个孩子）；贴的是**窗口**底，
             ;; 不是 rack 底。
             ; swallow-ok: M-x 浮层是可选 UI；主题/字体/几何/读取失败回落到隐藏/取消，不影响命令循环
             (top (and frame (ignore-errors
                               (clim:frame-top-level-sheet frame))))
             (window-height (if top
                                (clim:bounding-rectangle-height top)
                                rack-height))
             (bottom (min rack-height window-height))
             ; swallow-ok: M-x 浮层是可选 UI；主题/字体/几何/读取失败回落到隐藏/取消，不影响命令循环
             (reference (and frame (ignore-errors
                                     (clim:frame-standard-input frame))))
             ; swallow-ok: M-x 浮层是可选 UI；主题/字体/几何/读取失败回落到隐藏/取消，不影响命令循环
             (overlay-width (or (ignore-errors
                                  (round (clim:bounding-rectangle-width overlay)))
                                0))
             ; swallow-ok: M-x 浮层是可选 UI；主题/字体/几何/读取失败回落到隐藏/取消，不影响命令循环
             (parent-width (or (ignore-errors
                                 (round (clim:bounding-rectangle-width pane)))
                               0))
             (x (max 0 (round (- parent-width overlay-width) 2)))
             (gap (if frame (smex-overlay-bottom-gap frame reference) 0)))
        (when (plusp bottom)
          (clim:move-sheet
           overlay x (- bottom (clim:bounding-rectangle-height overlay) gap))
          (clim:raise-sheet overlay))))))

;;; ---------------------------------------------------------------------------
;;; 读取循环
;;; ---------------------------------------------------------------------------

(defun smex-gesture-char-or-key-name (gesture)
  "把手势规整成「字符或键名关键字」；真键盘与合成按键的形状不一样。"
  (cond ((characterp gesture) gesture)
        ((and (symbolp gesture) (keywordp gesture)) gesture)
        ((typep gesture 'clim:keyboard-event)
         (clim:keyboard-event-key-name gesture))
        (t nil)))

(defun smex-control-key-p (gesture key-names)
  "GESTURE 是不是按着 Control 的 KEY-NAMES 之一（例如 C-g / C-n / C-p）。"
  (and (typep gesture 'clim:keyboard-event)
       (plusp (logand (clim:event-modifier-state gesture)
                      (clim:make-modifier-state :control)))
       (some (lambda (name)
               (let ((actual (clim:keyboard-event-key-name gesture)))
                 (and actual
                      (string-equal (symbol-name actual) (symbol-name name)))))
             key-names)))

(defun smex-printable-gesture-p (gesture)
  (and (characterp gesture) (graphic-char-p gesture)))

(defun smex-read-command (command-table pane &key (prompt "M-x ") frame)
  "在 PANE 上读一条命令（ido/Emacs 风格）；返回（命令符号，显示名），取消给 NIL。

M-x 期间把迷你缓冲临时加高：第一行写查询与计数，下面列出匹配到的命令；可打印字符
收窄查询，TAB 把当前候选填进查询，↑/↓、C-n/C-p 或 C-s/C-r 换候选，RET 执行当前候选
（查询正好是某个名字时优先精确那条），Escape/C-g 取消。

查询、候选、选中、滚动都写进 FRAME 自己的 SMEX-SESSION；两个 frame 同时 M-x 不抢
浮层。历史/次数是共享的。
"
  (smex-ensure-loaded)
  ; swallow-ok: M-x 浮层是可选 UI；主题/字体/几何/读取失败回落到隐藏/取消，不影响命令循环
  (let* ((frame (or frame (ignore-errors (clim:pane-frame pane))))
         (session (smex-session-for-frame frame :create t)))
    (smex-session-reset session command-table prompt)
    (let ((chars (make-array 0 :adjustable t :fill-pointer 0))
          (overlay nil))
      (labels ((text () (coerce chars 'string))
               (replace-text (string)
                 (setf (fill-pointer chars) 0)
                 (loop for char across string do (vector-push-extend char chars)))
               (selected-candidate ()
                 (let ((selected (smex-session-selected session))
                       (candidates (smex-session-candidates session)))
                   (and (>= selected 0) (nth selected candidates))))
               (refresh ()
                 ;; 收窄查询时尽量把光标留在**同一条候选**上（ido 的行为）；它不再
                 ;; 匹配才落到新的第一条。
                 (let* ((previous (selected-candidate))
                        (previous-name (and previous
                                            (smex-candidate-name previous)))
                        (candidates (smex-candidates command-table (text))))
                   (setf (smex-session-query session) (text)
                         (smex-session-candidates session) candidates)
                   (smex-session-rebuild session :preserve-name previous-name)))
               (show-heightened-minibuffer ()
                 ;; 浮层画不出来时退回单行显示；错误不能把 M-x 一起带走。
                 (setf overlay
                       ; swallow-ok: M-x 浮层是可选 UI；主题/字体/几何/读取失败回落到隐藏/取消，不影响命令循环
                       (ignore-errors
                         (smex-overlay-show
                          frame command-table
                          (smex-session-candidates session)
                          (smex-session-selected session)
                          (text) (smex-session-prompt session))))
                 overlay)
               (redraw-fallback ()
                 ;; 没有顶层窗口（离屏审计 / 窗口正在拆）时退回原来那行单候选显示。
                 ;; 提示要记成**常驻**的（`SHOW-MINIBUFFER-PROMPT`）：直接 FORMAT 到窗格
                 ;; 上的字，别的窗格一重画就被 `DISPLAY-MINIBUFFER` 抹掉（用户 2026-11-03
                 ;; 报「M-x 点开就被刷走」）。
                 ;; 用 FIND-SYMBOL 而不是直接引用：SMEX 只依赖 EIKONAL.API 那一窄面，
                 ;; 不该在编译期就拴到迷你缓冲包上。
                 ; swallow-ok: M-x 浮层是可选 UI；主题/字体/几何/读取失败回落到隐藏/取消，不影响命令循环
                 (ignore-errors
                   (let ((show (find-symbol "SHOW-MINIBUFFER-PROMPT"
                                            "EIKONAL.ESCLADOS.MINIBUFFER")))
                     (when (and show (fboundp show))
                       (funcall show
                                (format nil "~a~a" (smex-session-prompt session) (text))
                                :pane pane))))
                 (clim:window-clear pane)
                 (format pane "~a~a" (smex-session-prompt session) (text))
                 (let ((candidate (selected-candidate)))
                   (cond
                     (candidate
                      (format pane "   → ~a~@[  ~a~]  (~d/~d)"
                              (smex-candidate-name candidate)
                              (smex-command-key-string
                               (smex-candidate-command candidate) command-table)
                              (1+ (smex-session-selected session))
                              (length (smex-session-candidates session))))
                     ((plusp (length (text)))
                      (format pane "   [没有匹配]"))
                     (t
                      (format pane "   [没有命令]"))))
                 (finish-output pane))
               (redraw ()
                 (unless (show-heightened-minibuffer)
                   (redraw-fallback)))
               (redraw-selection (old-scroll)
                 ;; SM2.4：查询与滚动都没变时，选中变化只重画变了两行。抬头
                 ;; `1/N` 会变，所以表头也在差分里；几何变了退回整块重画。
                 (let ((overlay (smex-overlay-for-frame frame)))
                   (if (and overlay
                            (eql old-scroll (smex-session-scroll session)))
                       (smex-overlay-refresh frame overlay)
                       (redraw))))
               (accept (candidate)
                 (when candidate
                   (let ((name (smex-candidate-name candidate)))
                     (smex-record-invocation name)
                     (return-from smex-read-command
                       (values (smex-candidate-command candidate) name))))))
        (refresh)
        (redraw)
        (let ((focus (smex-focus-open frame pane (smex-session-cursor session))))
        (unwind-protect
             (loop
               (let* ((raw (if *smex-focus-gesture-reader*
                               (funcall *smex-focus-gesture-reader*
                                        focus :timeout 0.05)
                               (clim:read-gesture :stream pane :timeout 0.05)))
                      (gesture (smex-gesture-char-or-key-name raw)))
                 (if (null raw)
                     ;; 键盘 50ms 没动静：什么都不做（M-x 不再响应鼠标 hover）。
                     nil
                   (cond
                   ;; **M-x 只按键盘选行**：移动/点击/滚轮都不改选中、不响铃、
                   ;; 不把事件漏给下面的缓冲区。2026-12-08 起取消鼠标 hover：
                   ;; 指针事件的坐标系随来源不同（浮层/迷你缓冲/状态栏），行号与
                   ;; 蓝色条很难长期保持一致。
                   ;;
                   ;; 但点击要能**聚焦**：把键盘焦点交回迷你缓冲（本循环正在读它），
                   ;; 否则点一下浮层焦点落到浮层上，后面的键就没人读了。
                   ((typep raw 'clim:pointer-event)
                    (when (typep raw 'clim:pointer-button-press-event)
                      ; swallow-ok: M-x 浮层是可选 UI；主题/字体/几何/读取失败回落到隐藏/取消，不影响命令循环
                      (ignore-errors (smex-focus-activate frame)))
                    nil)
                   ((or (and (characterp gesture) (char= gesture #\Escape))
                        (eq gesture :escape)
                        (smex-control-key-p raw '(:g)))
                    (return (values nil nil)))
                   ((or (clim:activation-gesture-p raw)
                        (and (characterp gesture)
                             (or (char= gesture #\Return)
                                 (char= gesture #\Newline)))
                        (member gesture '(:return :newline :enter :kp-enter :linefeed)
                                :test #'eq))
                    (let* ((exact (find (text)
                                        (smex-session-candidates session)
                                        :key #'smex-candidate-name
                                        :test #'string-equal))
                           ;; 敲符号名（save-buffer）时先认它，别让一条模糊候选抢先。
                           (named (and (plusp (length (text)))
                                       (find-command-by-name (text) command-table))))
                      (cond
                        (exact (accept exact))
                        (named
                         ;; 记历史也用 Emacs 函数名，不混进显示名。
                         (let ((name (smex-command-name named)))
                           (smex-record-invocation name)
                           (return (values named name))))
                        ((selected-candidate) (accept (selected-candidate)))
                        (t
                         (clim:beep)
                         (display-message "没有这条命令：~a" (text))
                         (redraw)))))
                   ((or (and (characterp gesture)
                             (or (char= gesture #\Backspace)
                                 (char= gesture #\Rubout)))
                        (member gesture '(:backspace :delete) :test #'eq))
                    (when (plusp (fill-pointer chars))
                      (decf (fill-pointer chars))
                      (refresh)
                      (redraw)))
                   ((or (and (characterp gesture) (char= gesture #\Tab))
                        (eq gesture :tab) (eq gesture :backtab)
                        (eq gesture :iso-left-tab))
                    (let ((candidate (selected-candidate)))
                      (if candidate
                          (progn
                            (replace-text (smex-candidate-name candidate))
                            (refresh)
                            (redraw))
                          (clim:beep))))
                   ;; ↑/↓、C-n/C-p 与 ido 的 C-s/C-r 都换候选；往下 = 更靠后的候选。
                   ((or (smex-control-key-p raw '(:n :s))
                        (eq gesture :down) (eq gesture :next))
                    (let ((candidates (smex-session-candidates session))
                          (old-scroll (smex-session-scroll session)))
                      (when candidates
                        (setf (smex-session-selected session)
                              (mod (1+ (smex-session-selected session))
                                   (length candidates)))
                        (smex-session-follow-selection session)
                        (redraw-selection old-scroll))))
                   ((or (smex-control-key-p raw '(:p :r))
                        (eq gesture :up) (eq gesture :prior))
                    (let ((candidates (smex-session-candidates session))
                          (old-scroll (smex-session-scroll session)))
                      (when candidates
                        (setf (smex-session-selected session)
                              (mod (1- (smex-session-selected session))
                                   (length candidates)))
                        (smex-session-follow-selection session)
                        (redraw-selection old-scroll))))
                   ((smex-printable-gesture-p gesture)
                    (vector-push-extend gesture chars)
                    ;; SM2.3 输入合帧：把已经排队的连续可打印字符一次吃掉，只
                    ;; REFRESH + REDRAW 一次。以前每个字符都同步重画一遍，20 cps
                    ;; 连打时事件排队、输入延迟线性叠加（实测 16 字符 568 ms）。
                    ;; 非打印键（Backspace/TAB/RET/Esc/C-n…）不并进来：
                    ;; UNREAD-GESTURE 放回，下一轮按原语义处理。
                    (loop
                      (let ((next (if *smex-focus-gesture-reader*
                                      (funcall *smex-focus-gesture-reader*
                                               focus :timeout 0)
                                      (clim:read-gesture :stream pane :timeout 0))))
                        (cond
                          ((null next) (return))
                          ((smex-printable-gesture-p
                            (smex-gesture-char-or-key-name next))
                           (vector-push-extend
                            (smex-gesture-char-or-key-name next)
                            chars))
                          (t
                           (if *smex-focus-gesture-unreader*
                               (funcall *smex-focus-gesture-unreader* focus next)
                               (clim:unread-gesture next :stream pane))
                           (return)))))
                    (refresh)
                    (redraw))
                   (t
                    (clim:beep))))))
          (smex-overlay-hide frame)
          (setf (smex-session-query session) (text))
          (smex-focus-close frame)))))))

;;; ---------------------------------------------------------------------------
;;; provider 的安装 / 摘除
;;; ---------------------------------------------------------------------------

(defun smex-extended-command-provider (frame command-table pane)
  "核心 M-x 的 provider 入口：接管选择器，返回（命令符号，显示名）。"
  (smex-read-command command-table pane :frame frame))

(defun smex-shutdown ()
  "摘掉所有 frame 的浮层与会话；手动摘下 provider 时用。"
  (let ((frames '()))
    (maphash (lambda (frame session)
               (declare (ignore session))
               (push frame frames))
             *smex-sessions*)
    (dolist (frame frames)
      ; swallow-ok: M-x 浮层是可选 UI；主题/字体/几何/读取失败回落到隐藏/取消，不影响命令循环
      (ignore-errors (smex-overlay-hide frame)))
    (clrhash *smex-overlays*)
    (clrhash *smex-sessions*)
    t))

(defun install-smex-provider ()
  "把 SMEX-READ-COMMAND 注册成 M-x 选择器；返回旧 provider。"
  (register-extended-command-provider #'smex-extended-command-provider))

(defun uninstall-smex-provider ()
  "摘掉 smex 的 M-x 选择器并清掉浮层；核心自动回到 minibuffer 回落。"
  (prog1 (unregister-extended-command-provider #'smex-extended-command-provider)
    (smex-shutdown)))

;;; ---------------------------------------------------------------------------
;;; 安装
;;; ---------------------------------------------------------------------------

;; SM1（2026-12-01）：smex 并入 core 后由 `eikonal.editor` 伞系统默认加载。
;; 本系统依赖 `eikonal.editor/commands`，所以加载到这里时 M-x 的注册表
;; （REGISTER-EXTENDED-COMMAND-PROVIDER）、EDITOR-STATE-DIRECTORY 与浮层宿主
;; 都已定义；直接接管 M-x。摘掉用 UNINSTALL-SMEX-PROVIDER（核心回落仍在）。
(install-smex-provider)
