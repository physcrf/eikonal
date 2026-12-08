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

(defparameter +smex-overlay-rows+ 8
  "候选一次显示几行；选中项走到边上时整页滚。")

(defparameter +smex-overlay-padding+ 10
  "浮层内边距（像素）。")

(defparameter +smex-overlay-shadow-margin+ 4
  "浮层卡片外侧留给伪阴影的宽度（像素）。")

(defparameter +smex-overlay-row-gap+ 2
  "候选行之间的空隙（像素）。")

;;; ---------------------------------------------------------------------------
;;; 每 frame 的会话（候选/选中/滚动/键入串）
;;; ---------------------------------------------------------------------------

(defstruct (smex-session
             (:constructor make-smex-session
                 (frame &key command-table prompt)))
  frame
  (command-table nil)
  (prompt "M-x ")
  (query "" :type string)
  (candidates '())
  (selected -1 :type integer)
  (scroll 0 :type integer)
  (overlay nil))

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
        (smex-session-selected session) -1
        (smex-session-scroll session) 0
        (smex-session-overlay session) nil)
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
;;; 浮层：按 frame 存
;;; ---------------------------------------------------------------------------

(defvar *smex-overlays* (make-hash-table :test #'eq)
  "frame -> 正在显示的候选浮层。每个 frame 只挂自己那一层。")

(defun smex-overlay-fill ()
  (or (ignore-errors (theme-face-ink :completion-overlay :background nil))
      clim:+white+))

(defun smex-overlay-foreground-ink ()
  (or (ignore-errors (theme-face-ink :completion-overlay :foreground nil))
      clim:+black+))

(defun smex-overlay-backdrop-ink ()
  "阴影四周的页面底色；主题没有 default 时用白。"
  (or (ignore-errors (theme-face-background-ink :default nil))
      clim:+white+))

(defun smex-overlay-shadow-ink ()
  (or (ignore-errors (theme-face-background-ink :overlay-shadow nil))
      (clim:make-gray-color 0.88)))

(defun smex-overlay-border-ink ()
  (or (ignore-errors
        (theme-face-ink :completion-overlay-border :foreground nil))
      (clim:make-gray-color 0.70)))

(defun smex-overlay-selected-ink ()
  (or (ignore-errors
        (theme-face-ink :completion-overlay-selected :background nil))
      (clim:make-rgb-color 0.86 0.92 1.00)))

(defun smex-overlay-selected-text-ink ()
  (or (ignore-errors
        (theme-face-ink :completion-overlay-selected :foreground nil))
      clim:+black+))

(defun smex-overlay-key-ink ()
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
  "命令面板的宽度：最多 760@26px，两侧至少留 32@26px 的边。"
  (let* ((scale (smex-overlay-scale reference))
         (parent-width (or (ignore-errors
                             (round (clim:bounding-rectangle-width parent)))
                           800))
         (margin (round (* 32 scale)))
         (max-width (round (* 760 scale))))
    (max 240 (min max-width (- parent-width margin margin)))))

(defun smex-overlay-bottom-gap (frame reference)
  "面板底边离窗口底部的距离：迷你缓冲 + 底部 info 条 + 10@26px 的缝。

frame 底下是两层同样高的横条（info 行 + 迷你缓冲）。只减迷你缓冲那一层的话，
面板会压进 info 行里（截图里最后一行被状态栏盖住）。
"
  (let* ((scale (smex-overlay-scale reference))
         (gap (round (* 10 scale)))
         (minibuffer (ignore-errors (clim:frame-standard-input frame)))
         (minibuffer-height (if minibuffer
                                (or (ignore-errors
                                      (round (clim:bounding-rectangle-height
                                              minibuffer)))
                                    0)
                                0)))
    (+ (* 2 minibuffer-height) gap)))

(defun smex-pane-font-size (pane)
  "PANE 的正文字号；读不到就按本树默认的 26px 估。"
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
  (let* ((frame (ignore-errors (clim:pane-frame pane)))
         (mini (and frame (ignore-errors (clim:frame-standard-input frame))))
         (style (and mini (or (ignore-errors (clim:pane-text-style mini))
                              (ignore-errors (clim:medium-text-style mini))))))
    (or (and style (ignore-errors (clim:text-style-family style)))
        (ignore-errors (clim:text-style-family (clim:pane-text-style pane)))
        :fix)))

(defun smex-overlay-text-style (pane)
  "浮层文字样式：PANE 自己的字号/face + 迷你缓冲的族。

给 RENDER-NODE 的 context 与 SMEX-KEY-TEXT-STYLE 共用，测量与绘制因此同族。
PANE 还没 engraft、读不到样式时按 PANE 的字号拼一个。"
  (let ((own (or (ignore-errors (clim:pane-text-style pane))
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
  ((%frame :initarg :smex-frame :reader smex-overlay-pane-frame))
  (:default-initargs
   :background clim:+white+
   :display-function 'display-smex-overlay
   :display-time t
   :incremental-redisplay nil))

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

(defun display-smex-overlay (frame pane)
  "画加高的迷你缓冲：第一行 `M-x 查询 (n/m)`，下面每行「命令名 …… 按键」。

外层留一圈 PADDING 给伪阴影；卡片本身在 inset 内。文字全部走核心 rich-text 的
text-run/RENDER-NODE；选中底色、边框和光标这些 chrome 才直接画 CLIM。
"
  (clim:window-clear pane)
  (let ((session (gethash frame *smex-sessions*))
        (inset +smex-overlay-shadow-margin+))
    (when session
      (let* ((outer-width (or (ignore-errors
                                (round (clim:bounding-rectangle-width pane)))
                              800))
             (outer-height (or (ignore-errors
                                 (round (clim:bounding-rectangle-height pane)))
                               (smex-overlay-height pane)))
             (width (max 10 (- outer-width (* 2 inset))))
             (height (max 10 (- outer-height (* 2 inset))))
             (radius (max 6 (round (* 0.55 (smex-pane-font-size pane))))))
        ;; 页面底色：浮层比卡片大一圈，margin 不能是窗格默认的白。
        (clim:draw-rectangle* pane 0 0 outer-width outer-height
                              :filled t :ink (smex-overlay-backdrop-ink))
        ;; 右下 3px 伪阴影（CLIM ink 没有 alpha，用预混合色）。
        (eikonal.clim.extensions:draw-rounded-rectangle*
         pane (+ inset 3) (+ inset 2) (+ inset width 3) (+ inset height 3)
         :radius radius :filled t :ink (smex-overlay-shadow-ink))
        (clim:with-translation (pane inset inset)
          (let* ((row-height (smex-overlay-row-height pane))
                 (key-style (smex-key-text-style pane))
                 (name-x (+ +smex-overlay-padding+
                            (round (* 1.2 (smex-pane-font-size pane)))))
                 (prompt-y (smex-row-baseline pane "M" +smex-overlay-padding+
                                              row-height
                                              :ink (smex-overlay-foreground-ink)))
                 (first-row-y (+ +smex-overlay-padding+ row-height
                                 +smex-overlay-row-gap+))
                 (candidates (smex-session-candidates session))
                 (count (length candidates))
                 (selected (smex-session-selected session))
                 (scroll (smex-session-scroll session))
                 (card-right (max 1 (1- width)))
                 (card-bottom (max 1 (1- height))))
            ;; 卡片：圆角底色 + 1 像素圆角描边。
            (eikonal.clim.extensions:draw-rounded-rectangle*
             pane 0 0 card-right card-bottom
             :radius radius :filled t :ink (smex-overlay-fill))
            (eikonal.clim.extensions:draw-rounded-rectangle*
             pane 0 0 card-right card-bottom
             :radius radius :filled nil
             :ink (smex-overlay-border-ink) :line-thickness 1)
            ;; 表头下一条细分隔线。
            (let ((line-y (max 2 (- first-row-y 2))))
              (clim:draw-line* pane (+ +smex-overlay-padding+ radius) line-y
                               (- card-right +smex-overlay-padding+ radius) line-y
                               :ink (smex-overlay-border-ink)
                               :line-thickness 1))
            ;; 第一行：查询与计数。
            (let* ((query (smex-session-query session))
                   (prompt (smex-session-prompt session))
                   (prompt-text (format nil "~a~a" prompt query))
                   (count-text (and (plusp count)
                                    (format nil "(~d/~d)" (max 1 (1+ selected)) count)))
                   (count-width (and count-text
                                     (smex-text-width pane count-text
                                                      :ink (smex-overlay-key-ink)
                                                      :text-style key-style))))
              (smex-draw-text pane prompt-text +smex-overlay-padding+ prompt-y
                              :ink (smex-overlay-foreground-ink))
              (clim:with-drawing-options
                  (pane :ink clim:+blue+ :line-thickness 2)
                (let ((caret-x (+ +smex-overlay-padding+
                                  (smex-text-width
                                   pane prompt-text
                                   :ink (smex-overlay-foreground-ink)))))
                  (clim:draw-line* pane caret-x (- prompt-y 10)
                                   caret-x (+ prompt-y 10))))
              (when count-text
                (smex-draw-text pane count-text
                                (- card-right +smex-overlay-padding+ count-width)
                                prompt-y
                                :ink (smex-overlay-key-ink) :text-style key-style)))
            (if (zerop count)
                (smex-draw-text pane "[没有匹配]" name-x
                                (smex-row-baseline pane "[没有匹配]" first-row-y
                                                   row-height
                                                   :ink (smex-overlay-key-ink))
                                :ink (smex-overlay-key-ink))
                (multiple-value-bind (start end)
                    (smex-overlay-range count selected scroll)
                  (loop for index from start below end
                        for row-y = (+ first-row-y
                                       (* (- index start)
                                          (+ row-height +smex-overlay-row-gap+)))
                        for candidate = (nth index candidates)
                        for command = (smex-candidate-command candidate)
                        for name = (smex-candidate-name candidate)
                        for key = (smex-command-key-string
                                   command (smex-session-command-table session))
                        for name-ink = (if (= index selected)
                                           (smex-overlay-selected-text-ink)
                                           (smex-overlay-foreground-ink))
                        do (progn
                             (when (= index selected)
                               (eikonal.clim.extensions:draw-rounded-rectangle*
                                pane 2 row-y (max 3 (- card-right 2))
                                (+ row-y row-height)
                                :radius (min 6 (floor row-height 2))
                                :filled t
                                :ink (smex-overlay-selected-ink)))
                             (let* ((key-width (and key
                                                    (smex-text-width
                                                     pane key :ink (smex-overlay-key-ink)
                                                     :text-style key-style)))
                                    (name-limit (- card-right name-x
                                                   +smex-overlay-padding+
                                                   (if key (+ key-width 16) 0))))
                               (smex-draw-text
                                pane (smex-overlay-fit-string
                                      pane name (max 40 name-limit) nil name-ink)
                                name-x
                                (smex-row-baseline pane name row-y row-height
                                                   :ink name-ink)
                                :ink name-ink)
                               (when key
                                 (smex-draw-text
                                  pane key
                                  (- card-right +smex-overlay-padding+ key-width)
                                  (smex-row-baseline pane key row-y row-height
                                                     :ink (smex-overlay-key-ink)
                                                     :text-style key-style)
                                  :ink (smex-overlay-key-ink)
                                  :text-style key-style))))))))
        (finish-output pane))))))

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
      (ignore-errors (funcall function frame :extended-command
                              :pane pane :raise t)))))

(defun %eikonal-overlay-close (frame)
  (let* ((package (find-package "EIKONAL.EDITOR.BASE"))
         (function (and package (find-symbol "CLOSE-OVERLAY" package))))
    (when (and function (fboundp function))
      (ignore-errors (funcall function frame :extended-command :restore-focus nil)))))

(defun smex-overlay-create (frame)
  "在迷你缓冲所在的那层 rack 上造一块加高的迷你缓冲；窗口没准备好时给 NIL。"
  (let* ((parent (smex-overlay-parent frame))
         (pane (ignore-errors (clim:frame-standard-input frame))))
    (when (and parent (clim:sheet-grafted-p parent))
      (let* ((window-width (round (clim:bounding-rectangle-width parent)))
             (window-height (round (clim:bounding-rectangle-height parent)))
             (reference (or pane parent))
             (width (+ (smex-overlay-panel-width parent reference)
                       (* 2 +smex-overlay-shadow-margin+)))
             (x (max 0 (round (- window-width width) 2)))
             ;; 卡片底边保持原来的缝：浮层多出来的 margin 从 gap 里扣掉。
             (gap (max 0 (- (smex-overlay-bottom-gap frame reference)
                            +smex-overlay-shadow-margin+)))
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
                                      :width width :height 10))
             (height (min (+ (smex-overlay-height overlay)
                             (* 2 +smex-overlay-shadow-margin+))
                          window-height)))
        (clim:sheet-adopt-child parent overlay)
        (clim:resize-sheet overlay width height)
        ;; 浮在迷你缓冲上方的一块居中面板（离底一条缝），不再是贴着窗口两边的长条。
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
        (%eikonal-overlay-open frame overlay)
        ;; 刚挂上去时 rack 的 allocate-space 已经把它摆到了面板外；再排一次让它落到
        ;; 最底下。只在**新建**时做，打字时不再动父 rack。
        (when (and (null existing) parent)
          (clim:allocate-space parent
                               (clim:bounding-rectangle-width parent)
                               (clim:bounding-rectangle-height parent)))
        (smex-session-follow-selection session)
        (clim:redisplay-frame-pane frame overlay :force-p t))
      overlay)))

(defun smex-overlay-hide (frame)
  "摘掉 FRAME 的浮层并重画底下那几块；别的 frame 的浮层与会话不动。"
  (let* ((session (gethash frame *smex-sessions*))
         (overlay (or (and session (smex-session-overlay session))
                      (gethash frame *smex-overlays*)
                      ;; 兜底：注册表已经清掉、但 sheet 还挂在 rack 上（上一次清理中途
                      ;; 失败就会这样）。不扫一遍的话它永远留在输入框后面
                      ;; （用户 2026-11-03 报「C-g 之后候选框还在」）。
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
          (ignore-errors (clim:sheet-disown-child parent overlay))))
      (ignore-errors (clim:redisplay-frame-panes frame :force-p t)))
    ;; 找不到 sheet 也要重画一次：注册表被清掉、像素还留在屏幕上时（上一次收尾中途
    ;; 失败就会这样），只按注册表判断就永远收不掉。
    (ignore-errors (clim:redisplay-frame-panes frame :force-p t))
    overlay))

(defmethod clim:allocate-space :after ((pane clim:vrack-pane) width height)
  "浮层是 rack 的**额外**孩子（不在 :LAYOUTS 里），每次重排都会被摆到外面；
这里把它拉回窗口最底下那一条。只认浮层自己的父，不影响别的 rack。"
  (declare (ignore width))
  (let* ((frame (ignore-errors (clim:pane-frame pane)))
         (overlay (and frame (gethash frame *smex-overlays*))))
    (when (and overlay (eq (clim:sheet-parent overlay) pane))
      (let* ((rack-height (or height 0))
             ;; 加了浮层之后 rack 自己会变高（多出一个孩子）；贴的是**窗口**底，
             ;; 不是 rack 底。
             (top (and frame (ignore-errors
                               (clim:frame-top-level-sheet frame))))
             (window-height (if top
                                (clim:bounding-rectangle-height top)
                                rack-height))
             (bottom (min rack-height window-height))
             (reference (and frame (ignore-errors
                                     (clim:frame-standard-input frame))))
             (overlay-width (or (ignore-errors
                                  (round (clim:bounding-rectangle-width overlay)))
                                0))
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

(defun smex-overlay-pointer-row (pane event)
  "指针在候选区第几行（0 起，已含浮层 margin/滚动前的可视行）；不在候选区给 NIL。"
  (let* ((inset +smex-overlay-shadow-margin+)
         (x (clim:pointer-event-x event))
         (y (clim:pointer-event-y event))
         (width (or (ignore-errors
                      (round (clim:bounding-rectangle-width pane)))
                    0))
         (inner-x (- x inset))
         (inner-y (- y inset))
         (row-height (smex-overlay-row-height pane))
         (first-row-y (+ +smex-overlay-padding+ row-height
                         +smex-overlay-row-gap+)))
    (when (and (>= inner-x 0) (< inner-x (- width inset))
               (>= inner-y first-row-y))
      (let ((row (floor (- inner-y first-row-y)
                        (+ row-height +smex-overlay-row-gap+))))
        (and (< row +smex-overlay-rows+) row)))))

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

(defun smex-drain-pointer-events (overlay session redraw)
  "把浮层队里积压的指针移动读掉；命中候选行就挪高亮。REDRAW 是调用方的重画闭包。"
  (when overlay
    (loop for event = (ignore-errors (clim:event-read-no-hang overlay))
          while event
          do (when (typep event 'clim:pointer-motion-event)
               (let* ((row (smex-overlay-pointer-row overlay event))
                      (scroll (smex-session-scroll session))
                      (index (and row (+ scroll row)))
                      (candidates (smex-session-candidates session)))
                 (when (and index (< index (length candidates))
                            (/= index (smex-session-selected session)))
                   (setf (smex-session-selected session) index)
                   (funcall redraw)))))))

(defun smex-read-command (command-table pane &key (prompt "M-x ") frame)
  "在 PANE 上读一条命令（ido/Emacs 风格）；返回（命令符号，显示名），取消给 NIL。

M-x 期间把迷你缓冲临时加高：第一行写查询与计数，下面列出匹配到的命令；可打印字符
收窄查询，TAB 把当前候选填进查询，↑/↓、C-n/C-p 或 C-s/C-r 换候选，RET 执行当前候选
（查询正好是某个名字时优先精确那条），Escape/C-g 取消。

查询、候选、选中、滚动都写进 FRAME 自己的 SMEX-SESSION；两个 frame 同时 M-x 不抢
浮层。历史/次数是共享的。
"
  (smex-ensure-loaded)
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
                         (smex-session-candidates session) candidates
                         (smex-session-selected session)
                         (if (null candidates)
                             -1
                             (or (position previous-name candidates
                                           :key #'smex-candidate-name
                                           :test #'string-equal)
                                 0)))))
               (show-heightened-minibuffer ()
                 ;; 浮层画不出来时退回单行显示；错误不能把 M-x 一起带走。
                 (setf overlay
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
               (accept (candidate)
                 (when candidate
                   (let ((name (smex-candidate-name candidate)))
                     (smex-record-invocation name)
                     (return-from smex-read-command
                       (values (smex-candidate-command candidate) name))))))
        (refresh)
        (redraw)
        (unwind-protect
             (loop
               (let* ((raw (clim:read-gesture :stream pane :timeout 0.05))
                      (gesture (smex-gesture-char-or-key-name raw)))
                 (if (null raw)
                     ;; 键盘 50ms 没动静：顺手把浮层收到的指针移动读掉，做 hover。
                     (smex-drain-pointer-events
                      (smex-session-overlay session) session #'redraw)
                   (cond
                   ;; 指针在候选行上移动：把高亮挪过去（只改 selected，不改查询）。
                   ((typep raw 'clim:pointer-motion-event)
                    (let* ((row (smex-overlay-pointer-row pane raw))
                           (scroll (smex-session-scroll session))
                           (index (and row (+ scroll row)))
                           (candidates (smex-session-candidates session)))
                      (when (and index (< index (length candidates))
                                 (/= index (smex-session-selected session)))
                        (setf (smex-session-selected session) index)
                        (redraw))))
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
                    (let ((candidates (smex-session-candidates session)))
                      (when candidates
                        (setf (smex-session-selected session)
                              (mod (1+ (smex-session-selected session))
                                   (length candidates)))
                        (redraw))))
                   ((or (smex-control-key-p raw '(:p :r))
                        (eq gesture :up) (eq gesture :prior))
                    (let ((candidates (smex-session-candidates session)))
                      (when candidates
                        (setf (smex-session-selected session)
                              (mod (1- (smex-session-selected session))
                                   (length candidates)))
                        (redraw))))
                   ((smex-printable-gesture-p gesture)
                    (vector-push-extend gesture chars)
                    (refresh)
                    (redraw))
                   (t
                    (clim:beep))))))
          (smex-overlay-hide frame)
          (setf (smex-session-query session) (text)))))))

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
