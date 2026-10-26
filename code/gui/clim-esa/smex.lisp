;;; smex：参考 Emacs ido / smex 的 M-x 选择器。
;;;
;;; 和原来的「读一行 + TAB 前缀补全」相比，这里多这几件事：
;;;
;;;   * 候选按**最近使用 + 使用次数 + 匹配质量**排序（历史/计数落在
;;;     `*SMEX-SAVE-FILE*`，下次启动还在）；
;;;   * 匹配不要求前缀：前缀、子串、按顺序出现的字符（fuzzy）都算；
;;;   * M-x 期间迷你缓冲**临时加高**，列出多条候选和它们的按键（`C-x C-s` 这种），
;;;     不用再去 C-h w 查；退出时恢复原高度；
;;;   * 候选名是 **Emacs 风格的函数名**（`save-buffer`、`execute-extended-command`），
;;;     不是菜单里的标题式显示名（`Save buffer`）。CLIM 命令符号的 `COM-` 前缀在这里
;;;     去掉（见 SMEX-COMMAND-NAME）；菜单 / C-h 仍用显示名。
;;;
;;; 交互：可打印字符收窄查询，TAB 把当前候选填进查询，↑/↓、C-n/C-p 或 ido 的
;;; C-s/C-r 换候选，RET 执行，Escape/C-g 取消。空查询 RET 执行最近一条。
;;;
;;; 这一层只做「选哪条命令」；命令的必填参数仍由 EXTENDED-COMMAND.LISP 逐个读。
(cl:in-package #:eikonal.editor.base)

;;; ---------------------------------------------------------------------------
;;; 命令名：从命令表里取
;;; ---------------------------------------------------------------------------

(defun command-line-entries-of-table (command-table)
  "COMMAND-TABLE（含继承）里全部 `(显示名 . 命令)`，去重后按显示名排序。

命令表用**显示名**当键（见 CLIM 的 `ADD-COMMAND-TO-COMMAND-TABLE`：只有 `:name`
给了才会进 `command-line-names`）；菜单、M-x、C-h 用的是同一份。"
  (let ((entries '())
        (seen (make-hash-table :test #'equal)))
    (eikonal.clim:map-over-command-table-names
     (lambda (name command)
       (when (and (stringp name)
                  (plusp (length name))
                  (command-visible-p command))
         (unless (gethash name seen)
           (setf (gethash name seen) t)
           (push (cons name command) entries))))
     command-table)
    (sort entries #'string-lessp :key #'car)))

(defun command-line-names-of-table (command-table)
  "COMMAND-TABLE（含继承）里全部命令的显示名，去重后按字典序排。"
  (mapcar #'car (command-line-entries-of-table command-table)))

(defun smex-command-name (command)
  "COMMAND 在 M-x 里的名字：**Emacs 风格的函数名**（`save-buffer` 这种）。

CLIM 的命令符号按惯例带 `com-` 前缀（`COM-SAVE-BUFFER`），菜单 / C-h 用的是
`:name` 那串可读标题（`\"Save buffer\"`）。Emacs 的 M-x 列的是函数符号；这里把同一个
习惯搬过来：去掉 `com-`、转小写、保留连字符。没带 `com-` 的命令就整段符号名转小写。"
  (let* ((name (symbol-name command))
         (size (length name)))
    (string-downcase
     (if (and (>= size 4) (string-equal "COM-" name :end2 4))
         (subseq name 4)
         name))))

(defun find-command-by-name (name command-table)
  "按 NAME 找命令，返回命令符号；找不到给 NIL。

先按显示名精确找（`Save buffer` 这种菜单名）；再按 **Emacs 函数名**找 ——
`save-buffer`、`execute-extended-command` 这种直接能找着。"
  (or (let ((command (eikonal.clim:find-command-from-command-line-name
                      name command-table :errorp nil)))
        (and command (command-visible-p command) command))
      ;; 空格也当连字符：`save buffer` / `Save Buffer` 一样能找着。
      (let ((needle (substitute #\- #\Space (string-downcase name))))
        (block found
          (eikonal.clim:map-over-command-table-names
           (lambda (line command)
             (declare (ignore line))
             (when (and (command-visible-p command)
                        (string= needle (smex-command-name command)))
               (return-from found command)))
           command-table)
          nil))))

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
  "最近使用过的命令显示名，最新的在前。")

(defvar *smex-data* (make-hash-table :test #'equal)
  "显示名 -> 使用次数。")

(defvar *smex-loaded-p* nil
  "是否已经尝试读过保存文件；第一次 M-x 时读。")

(defvar *smex-save-file*
  (merge-pathnames +smex-file-name+ (eikonal.chat:chat-state-directory))
  "历史与计数的保存路径；审计会把它绑到临时文件。")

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
                             (integerp (cdr pair)))
                    (setf (gethash (car pair) *smex-data*) (cdr pair))))))))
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
  "把历史与计数写回 PATH；写不出去就返回 NIL，不打断 M-x。"
  (when path
    (handler-case
        (progn
          (ensure-directories-exist path)
          (with-open-file (out path :direction :output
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
                     out)))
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
;;; 候选与排序
;;; ---------------------------------------------------------------------------

(defstruct (smex-candidate
             (:constructor make-smex-candidate (name command
                                                &optional display-name)))
  (name "" :type string)
  (command nil)
  ;; 命令表里的可读名（`Save buffer`）。M-x 不显示它，但旧 `smex.sexp` 的历史/计数
  ;; 是按显示名存的；排序时拿它做一次兼容查找，用户升级后历史不会突然清零。
  (display-name nil))

(defun smex-history-position (name &optional display-name)
  "NAME 在历史里的位置；没有时退一步找旧版存下来的 DISPLAY-NAME。"
  (or (position name *smex-history* :test #'string=)
      (and display-name
           (position display-name *smex-history* :test #'string=))))

(defun smex-match-bonus (name query)
  (cond ((zerop (length query)) 0)
        ((base:completion-match-p query name '(:prefix)) 30)
        ((base:completion-match-p query name '(:substring)) 20)
        ((base:completion-match-p query name '(:flex)) 10)
        (t 0)))

(defun smex-rank (candidate query)
  "CANDIDATE 在 QUERY 下的分数；越大越靠前。

最近使用排在计数前面：`*SMEX-HISTORY-LIMIT*` 的权重是 1000，计数最多贡献 9900；
这样「刚刚用过」永远不会被一条很久以前用得很勤的命令盖掉。"
  (let* ((name (smex-candidate-name candidate))
         (display-name (smex-candidate-display-name candidate))
         (position (smex-history-position name display-name))
         (history-score (if position (- *smex-history-limit* position) 0))
         (usage (min 99 (max (gethash name *smex-data* 0)
                             (if display-name
                                 (gethash display-name *smex-data* 0)
                                 0)))))
    (+ (* 1000 history-score)
       (* 100 usage)
       (smex-match-bonus name query)
       (- (length name)))))

(defun smex-candidates (command-table query)
  "COMMAND-TABLE 里匹配 QUERY 的候选，按 SMEX-RANK 从高到低。

QUERY 为空时给全部命令（通常按最近使用/计数排）；匹配走 `BASE:COMPLETION-MATCH-P`
的 prefix/substring/flex 三档。结果最多 `*SMEX-CANDIDATE-LIMIT*` 条。"
  (smex-ensure-loaded)
  (let ((all '())
        (seen (make-hash-table :test #'equal))
        (query (or query "")))
    ;; 候选名用 Emacs 函数名（`save-buffer`），显示名只留着做旧历史的兼容查找。
    (dolist (entry (command-line-entries-of-table command-table))
      (let* ((display-name (car entry))
             (command (cdr entry))
             (name (smex-command-name command)))
        (cond
          ((null (gethash name seen))
           (let ((candidate (make-smex-candidate name command display-name)))
             (setf (gethash name seen) candidate)
             (push candidate all)))
          ;; 两条命令去掉 com- 后撞名（很少见）：加 -2/-3 后缀，别让第二条从 M-x
          ;; 里消失；绝不能退回带 COM- 的完整符号名，那是用户不该看到的内部名。
          ((not (eq command (smex-candidate-command (gethash name seen))))
           (loop for index from 2
                 for unique = (format nil "~a-~d" name index)
                 unless (gethash unique seen)
                   do (let ((candidate (make-smex-candidate
                                        unique command display-name)))
                        (setf (gethash unique seen) candidate)
                        (push candidate all))
                      (return))))))
    (setf all (nreverse all))
    (let ((matched
            (if (zerop (length query))
                all
                (remove-if-not
                 (lambda (candidate)
                   (base:completion-match-p
                    query (smex-candidate-name candidate) *smex-styles*))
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

;;; ---------------------------------------------------------------------------
;;; 按键显示
;;; ---------------------------------------------------------------------------

(defparameter +smex-gesture-names+
  '((:return . "RET") (:newline . "RET") (:linefeed . "RET")
    (:escape . "ESC") (:tab . "TAB") (:backspace . "BS") (:delete . "DEL")
    (:rubout . "DEL") (:space . "SPC")
    (:left . "<left>") (:right . "<right>") (:up . "<up>") (:down . "<down>")
    (:home . "<home>") (:end . "<end>") (:prior . "<prior>") (:next . "<next>")
    (:page-up . "<prior>") (:page-down . "<next>")
    (:insert . "<insert>") (:menu . "<menu>") (:help . "<help>")))

(defparameter +smex-modifier-names+
  '((:control . "C") (:meta . "M") (:shift . "S") (:super . "s") (:hyper . "H")))

(defun smex-key-string (key)
  (cond
    ((characterp key)
     (case key
       (#\Space "SPC") (#\Return "RET") (#\Newline "RET")
       (#\Tab "TAB") (#\Escape "ESC") (#\Backspace "BS")
       (t (string key))))
    ((symbolp key)
     (or (cdr (assoc key +smex-gesture-names+ :test #'eq))
         (format nil "<~(~a~)>" key)))
    (t (princ-to-string key))))

(defun smex-gesture-string (gesture)
  "把一个手势写成 `C-x` / `C-S-<left>` 这样的短名。"
  (if (consp gesture)
      (let* ((key (first gesture))
             (modifiers (rest gesture))
             (prefix (loop for modifier in modifiers
                           for name = (cdr (assoc modifier +smex-modifier-names+
                                                  :test #'eq))
                           when name collect name))
             (key-string (smex-key-string key)))
        (if prefix
            (format nil "~{~a~}-~a" prefix key-string)
            key-string))
      (smex-key-string gesture)))

(defun smex-sequence-string (sequence)
  (format nil "~{~a~^ ~}" (mapcar #'smex-gesture-string sequence)))

(defun smex-command-item-command (item)
  "菜单项里指向的命令符号；`:MENU` / `:FUNCTION` / `:ACTION` 给 NIL。"
  (when (and item
             (eq (eikonal.clim:command-menu-item-type item) :command))
    (let ((value (eikonal.clim:command-menu-item-value item)))
      (if (consp value) (first value) value))))

(defun smex-command-keys (command command-table)
  "COMMAND 在 COMMAND-TABLE（含继承与前缀子表）里的按键序列。"
  (let ((root (ignore-errors
                (eikonal.clim:find-command-table command-table :errorp nil)))
        (result '())
        (seen '()))
    (when root
      (labels ((walk (table prefix inherited-p)
                 (unless (member (cons table prefix) seen :test #'equal)
                   (push (cons table prefix) seen)
                   (when inherited-p
                     (dolist (parent (eikonal.clim:command-table-inherit-from table))
                       (let ((parent-table
                               (ignore-errors
                                 (eikonal.clim:find-command-table parent
                                                                 :errorp nil))))
                         (when parent-table
                           (walk parent-table prefix t)))))
                   (eikonal.clim:map-over-command-table-keystrokes
                    (lambda (menu-name keystroke item)
                      (declare (ignore menu-name))
                      (let ((sequence (append prefix (list keystroke))))
                        (if (eq (eikonal.clim:command-menu-item-type item) :menu)
                            (let ((subtable
                                    (eikonal.clim:command-menu-item-value item)))
                              (when subtable
                                (walk subtable sequence nil)))
                            (when (eq (smex-command-item-command item) command)
                              (push sequence result)))))
                    table :inherited nil))))
        (walk root '() t)))
    (nreverse result)))

(defun smex-command-key-string (command command-table)
  "COMMAND 的第一个按键，写成 `C-x C-s`；没有绑定给 NIL。"
  (let ((sequence (first (smex-command-keys command command-table))))
    (and sequence (smex-sequence-string sequence))))

;;; ---------------------------------------------------------------------------
;;; 加高的迷你缓冲（Emacs 风格）
;;; ---------------------------------------------------------------------------
;;;
;;; 迷你缓冲只有一行，写不下候选列表。照 Emacs 的习惯，M-x 期间把它**临时加高**：
;;; 第一行仍是 `M-x 查询 (n/m)`，下面列出匹配到的命令，打字即时收窄、↑/↓ 或 C-s/C-r
;;; 选、RET 执行、TAB 填入当前候选；退出时恢复原高度并重画底下那几块。
;;;
;;; 实现上用的是一块**临时 pane**（不是把真的迷你缓冲拉高）：这个 frame 的主区
;;; （聊天 rack / 编辑区）高度是固定的，直接拉高迷你缓冲会让它顶出窗口、或触发整窗
;;; 重排（实测迷你缓冲会停在 y=1253、下半截被裁掉）。临时 pane 挂在迷你缓冲所在的
;;; 那层 rack 上、占窗口最底下那一条；视觉上就是「迷你缓冲变高了」，但主布局不动。
;;; 键盘仍由真正的迷你缓冲读（见 SMEX-READ-COMMAND）—— 它只是被这块 pane 盖住，
;;; 读完照旧收起来。

(defparameter +smex-overlay-rows+ 8
  "候选一次显示几行；选中项走到边上时整页滚（见 SMEX-OVERLAY-FOLLOW-SELECTION）。")

(defparameter +smex-overlay-padding+ 6
  "浮层内边距（像素）。")

(defparameter +smex-overlay-row-gap+ 2
  "候选行之间的空隙（像素）。")

(defparameter +smex-overlay-row-height+ (max 22 (round (* 1.25 *font-size*)))
  "一行候选的高度：够放 26pt 的字，又比正文行紧一点。")

(defparameter +smex-overlay-height+
  (+ (* (1+ +smex-overlay-rows+) +smex-overlay-row-height+) ; 查询行 + 候选行
     (* +smex-overlay-rows+ +smex-overlay-row-gap+)
     (* 2 +smex-overlay-padding+))
  "加高后的迷你缓冲高度；行数固定，候选少了就留白，免得选一项就跳一下。")

(defparameter +smex-overlay-border-ink+ (eikonal.clim:make-gray-color 0.70)
  "浮层外框的颜色；白底上要看得见，又别抢候选的字。")

(defun smex-overlay-border-ink ()
  (or (ignore-errors (theme:face-ink :completion-overlay-border :foreground nil))
      +smex-overlay-border-ink+))

(defparameter +smex-overlay-selected-ink+ (eikonal.clim:make-rgb-color 0.86 0.92 1.00)
  "选中那一行的浅蓝底（和聊天里用户气泡同一档的浅蓝）。")

(defun smex-overlay-selected-ink ()
  (or (ignore-errors (theme:face-ink :completion-overlay-selected :background nil))
      +smex-overlay-selected-ink+))

(defparameter +smex-overlay-key-ink+ (eikonal.clim:make-gray-color 0.45)
  "候选右边那个按键提示的灰。")

(defun smex-overlay-key-ink ()
  (or (ignore-errors (theme:face-ink :shadow :foreground nil))
      +smex-overlay-key-ink+))

(defvar *smex-overlay* nil
  "正在显示的候选浮层；没有 M-x 时为 NIL。同一时刻只会有一层（M-x 是命令循环里的一条命令）。")

(defclass smex-overlay-pane (eikonal.clim:application-pane)
  ((candidates :initform '() :accessor smex-overlay-candidates)
   (selected :initform -1 :accessor smex-overlay-selected)
   (scroll :initform 0 :accessor smex-overlay-scroll)
   (query :initform "" :accessor smex-overlay-query)
   (prompt :initform "M-x " :accessor smex-overlay-prompt)
   ;; 候选右边要写按键；按键按命令表查（M-x 用的是 frame 的 APPLICABLE-COMMAND-TABLE）。
   (command-table :initform nil :accessor smex-overlay-command-table))
  (:default-initargs
   :background eikonal.clim:+white+
   :text-style *info-pane-text-style*
   :display-function 'display-smex-overlay
   :display-time t
   :incremental-redisplay nil))

(defun smex-overlay-text-width (pane string &optional style)
  "STRING 在 PANE 上按 STYLE（缺省用窗格默认样式）排出来多宽；量不到按半字号估。"
  (or (ignore-errors
        (eikonal.clim:with-text-style (pane (or style *info-pane-text-style*))
          (eikonal.clim:stream-string-width pane string)))
      (round (* (length string) 0.5 *font-size*))))

(defun smex-overlay-fit-string (pane string max-width &optional style)
  "把 STRING 截到 MAX-WIDTH 像素以内，尾巴补省略号；放得下就原样返回。"
  (if (<= (smex-overlay-text-width pane string style) max-width)
      string
      (let* ((ellipsis "…")
             (ellipsis-width (smex-overlay-text-width pane ellipsis style))
             (limit (max 0 (- max-width ellipsis-width)))
             (low 0)
             (high (length string)))
        ;; 二分找放得下的最长前缀；候选名是命令名，几十个字符，二分足够。
        (loop while (< low high)
              for middle = (ceiling (+ low high) 2)
              do (if (<= (smex-overlay-text-width
                          pane (subseq string 0 middle) style)
                         limit)
                     (setf low middle)
                     (setf high (1- middle))))
        (concatenate 'string (subseq string 0 low) ellipsis))))

(defun smex-overlay-follow-selection (overlay)
  "让选中项落在浮层可见的那几行里。"
  (let* ((candidates (smex-overlay-candidates overlay))
         (count (length candidates))
         (selected (smex-overlay-selected overlay))
         (scroll (smex-overlay-scroll overlay))
         (limit (max 0 (- count +smex-overlay-rows+))))
    (when (minusp selected)
      (setf selected 0))
    (when (< selected scroll)
      (setf scroll selected))
    (when (>= selected (+ scroll +smex-overlay-rows+))
      (setf scroll (- selected (1- +smex-overlay-rows+))))
    (setf (smex-overlay-scroll overlay) (max 0 (min scroll limit)))))

(defun smex-overlay-range (count selected scroll)
  "浮层要画的 [START, END) 与选中行；纯函数，审计直接验。"
  (declare (ignore selected))
  (let* ((count (max 0 count))
         (scroll (max 0 (min scroll (max 0 (- count +smex-overlay-rows+)))))
         (start scroll)
         (end (min count (+ scroll +smex-overlay-rows+))))
    (values start end)))

(defun display-smex-overlay (frame pane)
  "画加高的迷你缓冲：第一行是 `M-x 查询 (n/m)`，下面每行「命令名 …… 按键」，选中行垫浅蓝。"
  (declare (ignore frame))
  (eikonal.clim:window-clear pane)
  (let* ((width (or (ignore-errors (round (eikonal.clim:bounding-rectangle-width pane)))
                    800))
         (height (or (ignore-errors (round (eikonal.clim:bounding-rectangle-height pane)))
                     +smex-overlay-height+))
         (candidates (smex-overlay-candidates pane))
         (count (length candidates))
         (selected (smex-overlay-selected pane))
         (scroll (smex-overlay-scroll pane))
         (key-style (eikonal.clim:make-text-style
                     :fix :roman (max 14 (- *font-size* 6))))
         (name-x (+ +smex-overlay-padding+ (round (* 1.2 *font-size*))))
         (prompt-y (+ +smex-overlay-padding+
                      (floor +smex-overlay-row-height+ 2)))
         (first-row-y (+ +smex-overlay-padding+
                         +smex-overlay-row-height+
                         +smex-overlay-row-gap+)))
    ;; 外框：只画一圈 1 像素，底色由 WINDOW-CLEAR 铺白。
    (eikonal.clim:with-drawing-options
        (pane :ink (smex-overlay-border-ink) :line-thickness 1)
      (eikonal.clim:draw-rectangle* pane 0 0 (max 0 (1- width)) (max 0 (1- height))
                                    :filled nil))
    ;; 第一行：查询与计数，照迷你缓冲的读法；候选列表从第二行开始。
    (let* ((query (smex-overlay-query pane))
           (prompt (smex-overlay-prompt pane))
           (prompt-text (format nil "~a~a" prompt query))
           ;; 没有匹配时只在候选区写一次，别在右边再重复一遍。
           (count-text (and (plusp count)
                            (format nil "(~d/~d)" (max 1 (1+ selected)) count)))
           (count-width (and count-text
                             (smex-overlay-text-width pane count-text key-style))))
      (eikonal.clim:draw-text* pane prompt-text
                               +smex-overlay-padding+ prompt-y
                               :align-y :center
                               :ink eikonal.clim:+black+)
      ;; 查询末尾那根细光标：真的迷你缓冲被这块 pane 盖住了，光标要自己画一个，
      ;; 否则打字时看不出字会从哪里接着长。
      (eikonal.clim:with-drawing-options
          (pane :ink eikonal.clim:+blue+ :line-thickness 2)
        (let ((caret-x (+ +smex-overlay-padding+
                          (smex-overlay-text-width pane prompt-text))))
          (eikonal.clim:draw-line* pane caret-x (- prompt-y 10)
                                   caret-x (+ prompt-y 10))))
      (when count-text
        (eikonal.clim:with-text-style (pane key-style)
          (eikonal.clim:draw-text* pane count-text
                                   (- width +smex-overlay-padding+ count-width)
                                   prompt-y
                                   :align-y :center
                                   :ink (smex-overlay-key-ink)))))
    (if (zerop count)
        (eikonal.clim:draw-text* pane "[没有匹配]" name-x
                                 (+ first-row-y
                                    (floor +smex-overlay-row-height+ 2))
                                 :align-y :center
                                 :ink (smex-overlay-key-ink))
        (multiple-value-bind (start end)
            (smex-overlay-range count selected scroll)
          (loop for index from start below end
                for row-y = (+ first-row-y
                               (* (- index start)
                                  (+ +smex-overlay-row-height+
                                     +smex-overlay-row-gap+)))
                for candidate = (nth index candidates)
                ;; 画的时候再从命令符号归一化一次：候选名/历史即使被旧数据污染，
                ;; M-x 里也绝不显示 com- 前缀。
                for command = (smex-candidate-command candidate)
                for name = (smex-command-name command)
                for key = (smex-command-key-string
                           command (smex-overlay-command-table pane))
                do (progn
                     (when (= index selected)
                       ;; 选中行：浅蓝底 + 左边一条蓝杠。
                       (eikonal.clim:with-drawing-options
                           (pane :ink (smex-overlay-selected-ink))
                         (eikonal.clim:draw-rectangle*
                          pane 1 row-y (max 1 (1- width))
                          (+ row-y +smex-overlay-row-height+)
                          :filled t))
                       (eikonal.clim:with-drawing-options
                           (pane :ink eikonal.clim:+blue+)
                         (eikonal.clim:draw-rectangle*
                          pane 1 row-y (+ 1 (round (* 0.15 *font-size*)))
                          (+ row-y +smex-overlay-row-height+)
                          :filled t)))
                     (let* ((key-width (and key
                                            (smex-overlay-text-width
                                             pane key key-style)))
                            (name-limit (- width name-x
                                           +smex-overlay-padding+
                                           (if key (+ key-width 16) 0))))
                       (eikonal.clim:draw-text*
                        pane (smex-overlay-fit-string
                              pane name (max 40 name-limit))
                        name-x (+ row-y (floor +smex-overlay-row-height+ 2))
                        :align-y :center
                        :ink (if (= index selected)
                                 eikonal.clim:+black+
                                 (eikonal.clim:make-gray-color 0.25)))
                       (when key
                         (eikonal.clim:with-text-style (pane key-style)
                           (eikonal.clim:draw-text*
                            pane key
                            (- width +smex-overlay-padding+ key-width)
                            (+ row-y (floor +smex-overlay-row-height+ 2))
                            :align-y :center
                            :ink (smex-overlay-key-ink)))))))))
    (finish-output pane)))

(defun smex-overlay-parent (frame)
  "浮层的父：迷你缓冲所在的那个 VRACK（顶层 sheet 只支持一个孩子，挂不上去）。"
  (let ((minibuffer (ignore-errors (eikonal.clim:frame-standard-input frame))))
    (and minibuffer (eikonal.clim:sheet-parent minibuffer))))

(defun smex-overlay-create (frame)
  "在迷你缓冲所在的那层 rack 上造一块加高的迷你缓冲，返回它；窗口没准备好时给 NIL。"
  (let* ((parent (smex-overlay-parent frame)))
    (when (and parent (eikonal.clim:sheet-grafted-p parent))
      (let* ((width (round (eikonal.clim:bounding-rectangle-width parent)))
             (window-height (round (eikonal.clim:bounding-rectangle-height parent)))
             (height (min +smex-overlay-height+ window-height))
             (overlay (eikonal.clim:make-pane 'smex-overlay-pane
                                              :width width :height height)))
        (eikonal.clim:sheet-adopt-child parent overlay)
        (eikonal.clim:resize-sheet overlay width height)
        ;; 占窗口最底下那一条：视觉上就是迷你缓冲从一行变成一块。
        (eikonal.clim:move-sheet overlay 0 (- window-height height))
        ;; 最后再 RAISE：真的迷你缓冲 / 聊天输入框都是普通 frame pane，必须盖住它们。
        (eikonal.clim:raise-sheet overlay)
        overlay))))

(defun smex-overlay-show (frame command-table candidates selected query prompt)
  "把查询与候选表放进加高的迷你缓冲并重画；没有窗口时给 NIL（调用方退回单行显示）。"
  (let* ((parent (smex-overlay-parent frame))
         (existing (and *smex-overlay*
                        parent
                        (eq (eikonal.clim:sheet-parent *smex-overlay*) parent)
                        *smex-overlay*))
         (overlay (or existing (smex-overlay-create frame))))
    (when overlay
      (setf *smex-overlay* overlay
            (smex-overlay-command-table overlay) command-table
            (smex-overlay-candidates overlay) candidates
            (smex-overlay-selected overlay) selected
            (smex-overlay-query overlay) query
            (smex-overlay-prompt overlay) prompt)
      ;; 刚挂上去时 rack 的 allocate-space 已经把它摆到了面板外（见那条 :AFTER 方法）；
      ;; 再排一次让它落到最底下。只在**新建**时做，打字时不再动父 rack。
      (when (and (null existing) parent)
        (eikonal.clim:allocate-space
         parent
         (eikonal.clim:bounding-rectangle-width parent)
         (eikonal.clim:bounding-rectangle-height parent)))
      (smex-overlay-follow-selection overlay)
      (eikonal.clim:redisplay-frame-pane frame overlay :force-p t))
    overlay))

(defun smex-overlay-hide (frame)
  "摘掉浮层，并让底下那几块重画一遍（浮层不是常规 pane，摘掉后要自己补这一下）。"
  (let ((overlay *smex-overlay*))
    (when overlay
      (setf *smex-overlay* nil)
      (let ((parent (eikonal.clim:sheet-parent overlay)))
        (when parent
          (eikonal.clim:sheet-disown-child parent overlay)))
      (ignore-errors
        (eikonal.clim:redisplay-frame-panes frame :force-p t)))))

(defmethod eikonal.clim:allocate-space :after ((pane eikonal.clim:vrack-pane)
                                               width height)
  "浮层是 rack 的**额外**孩子（不在 :LAYOUTS 里），rack 每次重排都会把它摆到外面；
  这里把它拉回窗口最底下那一条。只认浮层自己的父，不影响别的 rack。"
  (declare (ignore width))
  (when (and *smex-overlay*
             (eq (eikonal.clim:sheet-parent *smex-overlay*) pane))
    (let* ((overlay *smex-overlay*)
           (rack-height (or height 0))
           ;; 加了浮层之后 rack 自己会变高（多出一个孩子）；贴的是**窗口**底，不是
           ;; rack 底 —— 否则浮层会落到窗口外面（实测 rack 1614、窗口 1300）。
           (frame (ignore-errors (eikonal.clim:pane-frame pane)))
           (top (and frame (ignore-errors
                             (eikonal.clim:frame-top-level-sheet frame))))
           (window-height (if top
                              (eikonal.clim:bounding-rectangle-height top)
                              rack-height))
           (bottom (min rack-height window-height)))
      (when (plusp bottom)
        (eikonal.clim:move-sheet
         overlay 0 (- bottom (eikonal.clim:bounding-rectangle-height overlay)))
        (eikonal.clim:raise-sheet overlay)))))

;;; ---------------------------------------------------------------------------
;;; 读取
;;; ---------------------------------------------------------------------------

(defun smex-printable-gesture-p (gesture)
  (and (characterp gesture) (graphic-char-p gesture)))

(defun smex-read-command (command-table pane &key (prompt "M-x "))
  "在 PANE 上读一条命令（ido/Emacs 风格）；返回（命令符号，显示名），取消给 NIL。

M-x 期间把迷你缓冲临时加高：第一行写查询与计数，下面列出匹配到的命令；可打印字符
收窄查询，TAB 把当前候选填进查询，↑/↓、C-n/C-p 或 C-s/C-r 换候选，RET 执行当前候选
（查询正好是某个显示名时优先精确那条），Escape/C-g 取消。"
  (smex-ensure-loaded)
  (let ((chars (make-array 0 :adjustable t :fill-pointer 0))
        (candidates '())
        (selected 0)
        (frame (eikonal.clim:pane-frame pane))
        (overlay nil))
    (labels ((text () (coerce chars 'string))
             (replace-text (string)
               (setf (fill-pointer chars) 0)
               (loop for char across string do (vector-push-extend char chars)))
             (selected-candidate ()
               (and (>= selected 0) (nth selected candidates)))
             (refresh ()
               ;; 收窄查询时尽量把光标留在**同一条候选**上（ido 的行为）；它不再匹配
               ;; 才落到新的第一条。否则每敲一个字选中项都跳回顶部。
               (let ((previous (and (selected-candidate)
                                    (smex-candidate-name (selected-candidate)))))
                 (setf candidates (smex-candidates command-table (text)))
                 (setf selected
                       (if (null candidates)
                           -1
                           (or (position previous candidates
                                         :key #'smex-candidate-name
                                         :test #'string-equal)
                               0)))))
             (show-heightened-minibuffer ()
               (setf overlay
                     (ignore-errors
                       (smex-overlay-show frame command-table candidates
                                          selected (text) prompt)))
               overlay)
             (redraw-fallback ()
               ;; 没有顶层窗口（离屏审计 / 窗口正在拆）时退回原来那行单候选显示。
               (eikonal.clim:window-clear pane)
               (format pane "~a~a" prompt (text))
               (let ((candidate (selected-candidate)))
                 (cond
                   (candidate
                    (format pane "   → ~a~@[  ~a~]  (~d/~d)"
                            (smex-candidate-name candidate)
                            (smex-command-key-string
                             (smex-candidate-command candidate) command-table)
                            (1+ selected) (length candidates)))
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
                 (return-from smex-read-command
                   (values (smex-candidate-command candidate)
                           (smex-candidate-name candidate))))))
      (refresh)
      (redraw)
      (unwind-protect
           (loop
             (let* ((raw (eikonal.clim:read-gesture :stream pane))
                    (gesture (gesture-char-or-key-name raw)))
               (cond
                 ((or (and (characterp gesture) (char= gesture #\Escape))
                      (eq gesture :escape)
                      (gesture-control-key-p raw '(:g)))
                  (return (values nil nil)))
                 ((or (eikonal.clim:activation-gesture-p raw)
                      (and (characterp gesture)
                           (or (char= gesture #\Return) (char= gesture #\Newline)))
                      (member gesture '(:return :newline :enter :kp-enter :linefeed)
                              :test #'eq))
                  (let* ((exact (find (text) candidates
                                      :key #'smex-candidate-name
                                      :test #'string-equal))
                         ;; 敲符号名（save-buffer）时先认它，别让一条模糊候选抢先。
                         (named (and (plusp (length (text)))
                                     (find-command-by-name (text) command-table))))
                    (cond
                      (exact (accept exact))
                      (named
                       ;; 记历史也用 Emacs 函数名，不混进显示名。
                       (return (values named (smex-command-name named))))
                      ((selected-candidate) (accept (selected-candidate)))
                      (t
                       (eikonal.clim:beep)
                       (mini:display-message "没有这条命令：~a" (text))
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
                        (eikonal.clim:beep))))
                 ;; ↑/↓、C-n/C-p 与 ido 的 C-s/C-r 都换候选；往下 = 更靠后的候选。
                 ((or (gesture-control-key-p raw '(:n :s))
                      (eq gesture :down) (eq gesture :next))
                  (when candidates
                    (setf selected (mod (1+ selected) (length candidates)))
                    (redraw)))
                 ((or (gesture-control-key-p raw '(:p :r))
                      (eq gesture :up) (eq gesture :prior))
                  (when candidates
                    (setf selected (mod (1- selected) (length candidates)))
                    (redraw)))
                 ((smex-printable-gesture-p gesture)
                  (vector-push-extend gesture chars)
                  (refresh)
                  (redraw))
                 (t
                  (eikonal.clim:beep)))))
        (smex-overlay-hide frame)))))
