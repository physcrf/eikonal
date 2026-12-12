;;; 2026-11-02 LF1：本文件保留位置/spec、一轮会话、provider 与匹配；
;;; 写回与自带词/路径源见 COMPLETION-SOURCES.LISP。
;;; 补全（COMPLETION）：光标处一段区间的候选，以及把候选换回去的那一步。
;;;
;;; 这一层只回答「补什么」，不认识窗格、不认识浮层，也不画任何东西。模式或扩展挂一个
;;; **provider**（一个 `(buffer point)` 的函数）到编辑器变量 `COMPLETION-FUNCTIONS` 上，
;;; 返回一个 `COMPLETION-SPEC`：区间从哪到哪、候选从哪来。界面层（GUI 的
;;; COMPLETION.LISP）负责取候选、补公共前缀、循环与显示。
;;;
;;; 这是 Emacs 的 `completion-at-point-functions` 的简化形状：CAPF 返回
;;; `(START END COLLECTION . PROPS)`，这里返回一个带同样信息、但可以被子类扩展的对象；
;;; `COLLECTION` 既可以是字符串列表，也可以是一个 `(lambda (prefix) ...)` —— 后者给
;;; 「必须自己按前缀过滤」的源（文件路径、LSP）留口。
;;;
;;; 位置用 `(行 . 列)` 的不可变值，不存 cursor：cursor 会被编辑移动，而且
;;; 左右粘性不同；补全期间每按一次键都要按**当时**的缓冲区重新算区间。
;;;
;;; v1 只支持**单行**区间（START 与 END 在同一行）。跨行替换要处理拆行/合行与装饰的
;;; 整段映射，等真有源需要时再做；越界时这里明确报错，不静默改错位置。
(cl:in-package #:eikonal.base)

;;; ---------------------------------------------------------------------------
;;; 位置与 spec
;;; ---------------------------------------------------------------------------

(defstruct (completion-position
            (:constructor make-completion-position (line column)))
  "补全区间里的一个位置：从零开始的行号与列号。

不可变；补全命令每一轮都重新从缓冲区和光标算，不缓存 cursor。"
  (line   0 :read-only t :type (integer 0 *))
  (column 0 :read-only t :type (integer 0 *)))

(defmethod print-object ((object completion-position) stream)
  (print-unreadable-object (object stream :type t)
    (format stream "~a:~a" (completion-position-line object)
            (completion-position-column object))))

(defclass completion-spec ()
  ((%start :initarg :start :reader completion-spec-start)
   (%end :initarg :end :reader completion-spec-end)
   (%collection :initarg :collection :reader completion-spec-collection)
   ;; 给呈现层看的类别：:word / :path / :command / :buffer / :symbol … 只用于图标、
   ;; 排序与说明，补全逻辑不解释它。
   (%kind :initarg :kind :initform nil :reader completion-spec-kind)
   ;; 单个候选的附加说明（字符串或 `(lambda (candidate) ...)`）；呈现层决定放哪。
   (%annotation :initarg :annotation :initform nil
                :reader completion-spec-annotation)
   ;; 选中某个候选时的说明文字；M1 不用，留给浮层的第二行。
   (%documentation :initarg :documentation :initform nil
                   :reader completion-spec-documentation)
   ;; 接受候选后跑：`(lambda (candidate) ...)`。例如函数名补完后补一个空格或括号。
   (%exit :initarg :exit :initform nil :reader completion-spec-exit)
   ;; 异步源：COLLECTION 是 `(lambda (prefix then) ...)`，结果（字符串列表）通过 THEN
   ;; 交回来，可能来自另一个线程。会话负责把结果投回 frame 线程并按 token 丢弃过期结果。
   (%async :initarg :async :initform nil :reader completion-spec-async)))

(defmethod print-object ((object completion-spec) stream)
  (print-unreadable-object (object stream :type t)
    (format stream "~a..~a ~:[~s~;~:*~a~]"
            (completion-spec-start object)
            (completion-spec-end object)
            (completion-spec-kind object))))

(defun make-completion-spec (&key start end collection kind annotation
                                  documentation exit async)
  "造一个补全 spec。START/END 是 `COMPLETION-POSITION`，COLLECTION 是字符串列表、
一个 `(lambda (prefix) ...)`，或者 `:ASYNC T` 时的 `(lambda (prefix then) ...)`。"
  (make-instance 'completion-spec
                 :start start :end end :collection collection
                 :kind kind :annotation annotation
                 :documentation documentation :exit exit :async async))

;;; ---------------------------------------------------------------------------
;;; 一轮补全的会话
;;; ---------------------------------------------------------------------------
;;;
;;; 候选表、选中项、滚动位置和锚点（哪块缓冲区、哪一行、从哪一列开始）放在这里；
;;; 界面层把会话挂在 frame 上，呈现层（VIEW）通过 `COMPLETION-SESSION-FOR-PANE`
;;; 拿到它来画候选框。BASE 不认识像素，也不认识窗格类型：`PANE` 槽只存一个不透明
;;; 的指针，`COMPLETION-SESSION-FOR-PANE` 的默认方法返回 NIL。

(defstruct (completion-session
            (:constructor %make-completion-session
                (&key buffer pane line start-column spec prefix item-list
                      (scroll 0) (async nil))))
  buffer
  pane
  (line 0)
  (start-column 0)
  spec
  (prefix "")
  (item-list '())
  ;; FM1.4：选中项是 EIKONAL.FOCUS 的 list cursor（派生 navigable），不再另存裸
  ;; index；`completion-session-index` 是派生访问器。
  (cursor nil)
  (navigable nil)
  (scroll 0)
  ;; FM1.4：异步请求生命周期收进 eikonal.focus:async-session；pending/token 是
  ;; 派生访问器。
  (async nil))

(defun completion-session-items (session)
  (completion-session-item-list session))

(defun (setf completion-session-items) (value session)
  (setf (completion-session-item-list session) value)
  (when (fboundp 'completion-session-rebuild)
    (completion-session-rebuild session))
  value)

(defun completion-session-pending (session)
  "异步源还没交结果（派生自 async-session）。"
  (let ((async (completion-session-async session)))
    (and async (eikonal.focus:async-session-pending-p async))))

(defun (setf completion-session-pending) (value session)
  (let ((async (completion-session-async session)))
    (cond
      (value
       (unless async
         (setf async (make-instance 'eikonal.focus:async-session)
               (completion-session-async session) async))
       (eikonal.focus:async-session-begin async)
       t)
      (async
       (eikonal.focus:async-session-cancel async)
       nil)
      (t nil))))

(defun completion-session-token (session)
  "这一轮异步请求的 generation；没有 async 给 NIL。"
  (let ((async (completion-session-async session)))
    (and async (eikonal.focus:async-session-generation async))))

(defun completion-session-index (session)
  "选中项序号；没有选中（pending/空表）给 -1（派生自 cursor）。"
  (let* ((cursor (completion-session-cursor session))
         (location (and cursor (eikonal.focus:cursor-location cursor))))
    (if location (eikonal.focus:location-position location) -1)))

(defun (setf completion-session-index) (value session)
  (let* ((cursor (completion-session-cursor session))
         (location (and cursor (eikonal.focus:cursor-location cursor))))
    (when location
      (setf (eikonal.focus:cursor-location cursor)
            (eikonal.focus:make-location
             :navigable (eikonal.focus:location-navigable location)
             :position value
             :revision 0))))
  value)

(defun completion-session-rebuild (session &key (index 0))
  "按 ITEMS 重建派生 navigable/cursor；默认选中 0（调用方随后可 setf -1）。"
  (let* ((items (completion-session-item-list session))
         (rows (coerce (loop for item in items
                             for position from 0
                             collect (eikonal.focus:make-list-row
                                      :label (princ-to-string item)
                                      :id position
                                      :source-index position))
                       'vector))
         (navigable (eikonal.focus:make-list-navigable :rows rows :wrap-p t))
         (cursor (or (completion-session-cursor session)
                     (make-instance 'eikonal.focus:list-cursor :location nil))))
    (setf (completion-session-navigable session) navigable)
    (setf (eikonal.focus:cursor-location cursor)
          (eikonal.focus:make-location
           :navigable navigable
           :position (if (zerop (length rows)) -1
                         (min (max index 0) (1- (length rows))))
           :revision 0))
    (setf (completion-session-cursor session) cursor)
    session))

(defun make-completion-session (&key buffer pane line start-column spec prefix
                                     (items '()) (index 0) (scroll 0)
                                     (pending nil) token)
  (let* ((async (and (or pending token)
                     (make-instance 'eikonal.focus:async-session)))
         (session (%make-completion-session
                   :buffer buffer :pane pane :line line
                   :start-column start-column :spec spec :prefix prefix
                   :item-list items :scroll scroll :async async)))
    (when async (eikonal.focus:async-session-begin async))
    (completion-session-rebuild session :index index)
    session))

(defgeneric completion-session-for-pane (pane)
  (:documentation
   "PANE 上正在显示的那一轮补全会话，没有就 NIL。

默认 NIL；界面层给文本窗格加方法，从 frame 的槽里取。VIEW 通过它决定画不画候选框。")
  (:method (pane)
    (declare (ignore pane))
    nil))

;;; ---------------------------------------------------------------------------
;;; provider 挂在哪
;;; ---------------------------------------------------------------------------

(defun completion-functions (buffer)
  "BUFFER 的 provider 列表。

值本身是一个编辑器变量 `COMPLETION-FUNCTIONS`（`(buffer point) -> spec 或 NIL`）：
major/minor mode 用 `:VARIABLES` 给默认值，用户可以用
`(setf (BASE:EDITOR-VARIABLE buffer 'BASE:COMPLETION-FUNCTIONS) ...)` 只改这个缓冲区
（**变量名要写 `BASE:COMPLETION-FUNCTIONS`**，不能在别的包里写裸符号 —— 编辑器变量按
符号 `EQ` 存，包不同就是两个变量）。单个函数也收，按一项的列表处理。"
  (let ((value (editor-variable buffer 'completion-functions nil)))
    (etypecase value
      (null '())
      (function (list value))
      (list value))))

(defun %completion-spec-valid-p (spec point)
  "SPEC 的区间是否落在 POINT 所在的那一行，并且包住 POINT。"
  (let ((start (completion-spec-start spec))
        (end (completion-spec-end spec)))
    (and (completion-position-p start)
         (completion-position-p end)
         (= (completion-position-line start)
            (completion-position-line end)
            (edit:cursor-line-number point))
         (<= (completion-position-column start)
             (edit:cursor-column point)
             (completion-position-column end)))))

(defun completion-at-point (buffer &optional (point (edit:point buffer)))
  "问 BUFFER 的 provider 要一个 spec，返回（spec，当前前缀）两个值；没有给 NIL。

按 `COMPLETION-FUNCTIONS` 的顺序问，**第一个返回合法 spec 的赢**（Emacs 的 CAPF 也是
这个语义）。返回 NIL 表示这个源在光标处不适用，继续问下一个；非法 spec 直接跳过，
不让一个坏扩展把补全整个弄挂。"
  (let ((line-number (edit:cursor-line-number point))
        (column      (edit:cursor-column point)))
    (dolist (function (completion-functions buffer))
      (let ((spec (funcall function buffer point)))
        (when (and spec (%completion-spec-valid-p spec point))
          (let ((prefix (completion-region-string
                         buffer line-number
                         (completion-position-column
                          (completion-spec-start spec))
                         column)))
            ;; 区间里有非字符对象时前缀不是字符串，这个源在光标处就不适用。
            (when prefix
              (return-from completion-at-point (values spec prefix)))))))
    nil))

;;; ---------------------------------------------------------------------------
;;; 从缓冲区取文本
;;; ---------------------------------------------------------------------------

(defun completion-line-string (buffer line-number)
  "LINE-NUMBER 的正文；行里有非字符对象（内联公式、图片）时给 NIL。

补全的候选是字符串，所以这种行直接不参与，不去猜对象的打印形式。行文本的读取
走 TEXT-EDITING 的后端中立访问器（DS1 P2），应用层不认识存储后端。"
  (edit:buffer-line-string buffer line-number))

(defun completion-region-string (buffer line-number start-column end-column)
  "BUFFER 第 LINE-NUMBER 行 [START-COLUMN, END-COLUMN) 的字符串。

区间不合法、或者里面不是字符时给 NIL。"
  (let ((string (completion-line-string buffer line-number)))
    (when (and string
               (<= 0 start-column end-column (length string)))
      (subseq string start-column end-column))))

;;; ---------------------------------------------------------------------------
;;; 匹配
;;; ---------------------------------------------------------------------------

(defun completion-prefix-match-p (prefix candidate)
  "CANDIDATE 是否以 PREFIX 开头。按**字符**比，不按字节（CJK 候选不会砍出半个字）。

大小写敏感。匹配风格（`COMPLETION-MATCH-P`）在它之上再加 `:substring` / `:flex` 与
smart case；provider 自己的候选过滤仍用这个严格前缀，免得把「按前缀过滤」和「按风格
过滤」混在一起。"
  (and (stringp candidate)
       (<= (length prefix) (length candidate))
       (string= prefix candidate :end2 (length prefix))))

(defparameter +completion-styles+ '(:prefix)
  "默认匹配风格。`:prefix` 前缀；`:substring` 子串；`:flex` 按顺序出现即可（fuzzy）。

用户或模式可以用编辑器变量 `COMPLETION-STYLES` 覆盖，例如
`(:prefix :substring)` 两档都收。")

(defun completion-styles (buffer)
  "BUFFER 的匹配风格列表；没设过就是 `+COMPLETION-STYLES+`。"
  (let ((styles (editor-variable buffer 'completion-styles nil)))
    (cond ((null styles) +completion-styles+)
          ((listp styles) styles)
          (t (list styles)))))

(defun completion-smart-case-p (prefix)
  "PREFIX 里有大写就区分大小写（Emacs 的 smart case）。"
  (some #'upper-case-p prefix))

(defun completion-flex-match-p (prefix candidate smart-case-p)
  "PREFIX 的每个字符是否按顺序出现在 CANDIDATE 里（Lem 的 fuzzy-match-p）。"
  (let ((test (if smart-case-p #'char= #'char-equal))
        (start 0))
    (loop for character across prefix
          for position = (position character candidate :start start :test test)
          do (if position (setf start (1+ position)) (return nil))
          finally (return t))))

(defun completion-match-p (prefix candidate styles)
  "CANDIDATE 是否按 STYLES 里的任一风格匹配 PREFIX。"
  (and (stringp candidate)
       (let* ((smart-case-p (completion-smart-case-p prefix))
              (string-test (if smart-case-p #'string= #'string-equal))
              (char-test (if smart-case-p #'char= #'char-equal)))
         (some (lambda (style)
                 (ecase style
                   (:prefix
                    (and (<= (length prefix) (length candidate))
                         (funcall string-test prefix candidate
                                  :end2 (length prefix))))
                   (:substring
                    (not (null (search prefix candidate :test char-test))))
                   (:flex
                    (completion-flex-match-p prefix candidate smart-case-p))))
               styles))))

(defun completion-common-prefix (strings)
  "STRINGS 的最长公共前缀；空表给空串。按字符比。"
  (if (null strings)
      ""
      (let ((first (reduce (lambda (a b) (if (< (length a) (length b)) a b))
                           strings)))
        (subseq first 0
                (loop for i from 0 below (length first)
                      while (every (lambda (string)
                                     (char= (char string i) (char first i)))
                                   strings)
                      finally (return i))))))

(defun completion-rank (prefix candidate)
  "候选的排序档：完全相等 0，前缀 1，子串 2，其它（fuzzy）3。

排序用 `COMPLETION-SORT`，同档按长度、再按字典序，保证补全时候选不跳。"
  (let* ((smart-case-p (completion-smart-case-p prefix))
         (string-test (if smart-case-p #'string= #'string-equal))
         (char-test (if smart-case-p #'char= #'char-equal)))
    (cond ((funcall string-test prefix candidate) 0)
          ((and (<= (length prefix) (length candidate))
                (funcall string-test prefix candidate :end2 (length prefix))) 1)
          ((search prefix candidate :test char-test) 2)
          (t 3))))

(defparameter +completion-candidate-limit+ 200
  "一次最多交多少个候选给界面层。源再多也只取前这么多，按 `COMPLETION-SORT` 排。")

(defun completion-sort (candidates prefix)
  "按 `COMPLETION-RANK`、长度、字典序排 CANDIDATES，去掉重复，截到上限。"
  (let ((unique '())
        (seen (make-hash-table :test #'equal)))
    (dolist (candidate candidates)
      (when (and (stringp candidate) (plusp (length candidate))
                 (not (gethash candidate seen)))
        (setf (gethash candidate seen) t)
        (push candidate unique)))
    (let ((sorted (stable-sort unique
                               (lambda (a b)
                                 (let ((ra (completion-rank prefix a))
                                       (rb (completion-rank prefix b)))
                                   (cond ((/= ra rb) (< ra rb))
                                         ((/= (length a) (length b))
                                          (< (length a) (length b)))
                                         (t (string-lessp a b))))))))
      (if (> (length sorted) +completion-candidate-limit+)
          (subseq sorted 0 +completion-candidate-limit+)
          sorted))))

(defun completion-candidates (spec prefix &key styles)
  "SPEC 在 PREFIX 下的候选，已按 STYLES 过滤、去重、排序。

`COLLECTION` 是函数就把它交给源（源可能自己过滤，比如 LSP）；是列表就在这里过滤。
两种都允许返回 NIL。STYLES 缺省是 `(:prefix)`。"
  (unless (stringp prefix)
    (return-from completion-candidates '()))
  (let* ((styles (or styles +completion-styles+))
         (collection (completion-spec-collection spec))
         (raw (typecase collection
                (function (funcall collection prefix))
                (vector   (coerce collection 'list))
                (list     collection)
                (t        nil))))
    (when raw
      (completion-sort
       (remove-if-not (lambda (candidate)
                        (completion-match-p prefix candidate styles))
                      raw)
       prefix))))

(defun completion-filter (candidates prefix &key styles)
  "把 CANDIDATES 按 STYLES 过滤、去重、排序；异步源交回来的结果也走这里。"
  (let ((styles (or styles +completion-styles+)))
    (completion-sort
     (remove-if-not (lambda (candidate)
                      (completion-match-p prefix candidate styles))
                    candidates)
     prefix)))

(defun completion-request-candidates (spec prefix then)
  "把 SPEC 在 PREFIX 下的候选交给 THEN。

同步源立即调用 THEN；`:ASYNC` 的源把 THEN 记住，稍后（可能从另一个线程）用字符串
列表调用它。调用方负责 THEN 的线程安全 —— 界面层会再投回 frame 线程。"
  (if (completion-spec-async spec)
      (funcall (completion-spec-collection spec) prefix then)
      (funcall then (completion-candidates spec prefix))))

