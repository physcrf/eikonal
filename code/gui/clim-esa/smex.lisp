;;; smex：参考 Emacs smex 的 M-x 选择器。
;;;
;;; 和原来的「读一行 + TAB 前缀补全」相比，这里多三件事：
;;;
;;;   * 候选按**最近使用 + 使用次数 + 匹配质量**排序（历史/计数落在
;;;     `*SMEX-SAVE-FILE*`，下次启动还在）；
;;;   * 匹配不要求前缀：前缀、子串、按顺序出现的字符（fuzzy）都算；
;;;   * 当前候选旁边显示它的按键（`C-x C-s` 这种），不用再去 C-h w 查。
;;;
;;; 交互仍然是迷你缓冲里的一行：可打印字符收窄查询，TAB 把当前候选填进查询，
;;; C-n/C-p（或上下键）换候选，RET 执行，Escape/C-g 取消。空查询 RET 执行最近一条。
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
       (when (and (stringp name) (plusp (length name)))
         (unless (gethash name seen)
           (setf (gethash name seen) t)
           (push (cons name command) entries))))
     command-table)
    (sort entries #'string-lessp :key #'car)))

(defun command-line-names-of-table (command-table)
  "COMMAND-TABLE（含继承）里全部命令的显示名，去重后按字典序排。"
  (mapcar #'car (command-line-entries-of-table command-table)))

(defun find-command-by-name (name command-table)
  "按 NAME 找命令，返回命令符号；找不到给 NIL。

先按显示名精确找（补全给的正是显示名）；再退一步按**符号名**找 —— 照 Emacs 的
习惯敲 `save-buffer` 而不是菜单上的 `Save buffer` 也能找着。符号名比较时把 `-` 与
空格当同一个字符、大小写不敏感。"
  (or (eikonal.clim:find-command-from-command-line-name name command-table :errorp nil)
      (let ((needle (string-downcase (substitute #\Space #\- name))))
        (block found
          (eikonal.clim:map-over-command-table-names
           (lambda (line command)
             (declare (ignore line))
             (when (string= needle
                            (string-downcase
                             (climi::command-name-from-symbol command)))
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
  (merge-pathnames +smex-file-name+ (chat:chat-state-directory))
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
             (:constructor make-smex-candidate (name command)))
  (name "" :type string)
  (command nil))

(defun smex-history-position (name)
  (position name *smex-history* :test #'string=))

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
         (position (smex-history-position name))
         (history-score (if position (- *smex-history-limit* position) 0))
         (usage (min 99 (gethash name *smex-data* 0))))
    (+ (* 1000 history-score)
       (* 100 usage)
       (smex-match-bonus name query)
       (- (length name)))))

(defun smex-candidates (command-table query)
  "COMMAND-TABLE 里匹配 QUERY 的候选，按 SMEX-RANK 从高到低。

QUERY 为空时给全部命令（通常按最近使用/计数排）；匹配走 `BASE:COMPLETION-MATCH-P`
的 prefix/substring/flex 三档。结果最多 `*SMEX-CANDIDATE-LIMIT*` 条。"
  (smex-ensure-loaded)
  (let ((all (loop for (name . command) in (command-line-entries-of-table command-table)
                   collect (make-smex-candidate name command)))
        (query (or query "")))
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
;;; 读取
;;; ---------------------------------------------------------------------------

(defun smex-printable-gesture-p (gesture)
  (and (characterp gesture) (graphic-char-p gesture)))

(defun smex-read-command (command-table pane &key (prompt "M-x "))
  "在 PANE 上读一条命令（smex 风格）；返回（命令符号，显示名），取消给 NIL。

可打印字符收窄查询；TAB 把当前候选填进查询；C-n/C-p/上下键换候选；RET 执行当前
候选（查询正好是某个显示名时优先精确那条）；Escape/C-g 取消。"
  (smex-ensure-loaded)
  (let ((chars (make-array 0 :adjustable t :fill-pointer 0))
        (candidates '())
        (selected 0))
    (labels ((text () (coerce chars 'string))
             (replace-text (string)
               (setf (fill-pointer chars) 0)
               (loop for char across string do (vector-push-extend char chars)))
             (refresh ()
               (setf candidates (smex-candidates command-table (text)))
               (setf selected (if candidates 0 -1)))
             (selected-candidate ()
               (and (>= selected 0) (nth selected candidates)))
             (redraw ()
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
             (accept (candidate)
               (when candidate
                 (return-from smex-read-command
                   (values (smex-candidate-command candidate)
                           (smex-candidate-name candidate))))))
      (refresh)
      (redraw)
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
                  (return (values named
                                  (or (ignore-errors
                                        (eikonal.clim:command-line-name-for-command
                                         named command-table :errorp nil))
                                      (string (symbol-name named))))))
                 ((selected-candidate) (accept (selected-candidate)))
                 (t
                  (eikonal.clim:beep)
                  (mini:display-message "没有这条命令：~a" (text))
                  (redraw)))))
            ((or (and (characterp gesture)
                      (or (char= gesture #\Backspace) (char= gesture #\Rubout)))
                 (member gesture '(:backspace :delete) :test #'eq))
             (when (plusp (fill-pointer chars))
               (decf (fill-pointer chars))
               (refresh)
               (redraw)))
            ((or (and (characterp gesture) (char= gesture #\Tab))
                 (eq gesture :tab) (eq gesture :backtab) (eq gesture :iso-left-tab))
             (let ((candidate (selected-candidate)))
               (if candidate
                   (progn
                     (replace-text (smex-candidate-name candidate))
                     (refresh)
                     (redraw))
                   (eikonal.clim:beep))))
            ((or (gesture-control-key-p raw '(:n)) (eq gesture :down))
             (when candidates
               (setf selected (mod (1+ selected) (length candidates)))
               (redraw)))
            ((or (gesture-control-key-p raw '(:p)) (eq gesture :up))
             (when candidates
               (setf selected (mod (1- selected) (length candidates)))
               (redraw)))
            ((smex-printable-gesture-p gesture)
             (vector-push-extend gesture chars)
             (refresh)
             (redraw))
            (t
             (eikonal.clim:beep))))))))
