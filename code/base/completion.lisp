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
;;; 位置用 `(行 . 列)` 的不可变值，不存 cluffer 的 cursor：cursor 会被编辑移动，而且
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
            (:constructor make-completion-session
                (&key buffer pane line start-column spec prefix items
                      (index 0) (scroll 0) (pending nil) token)))
  buffer
  pane
  (line 0)
  (start-column 0)
  spec
  (prefix "")
  (items '())
  (index 0)
  (scroll 0)
  ;; 异步源还没交结果：候选表是空的，呈现层画一个「正在查找」的占位。
  (pending nil)
  ;; 这一轮请求的令牌。异步结果回来时对不上就丢掉（用户又打了字、换了缓冲区、取消了）。
  token)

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
            (eikonal.cluffer:line-number point))
         (<= (completion-position-column start)
             (eikonal.cluffer:cursor-position point)
             (completion-position-column end)))))

(defun completion-at-point (buffer &optional (point (edit:point buffer)))
  "问 BUFFER 的 provider 要一个 spec，返回（spec，当前前缀）两个值；没有给 NIL。

按 `COMPLETION-FUNCTIONS` 的顺序问，**第一个返回合法 spec 的赢**（Emacs 的 CAPF 也是
这个语义）。返回 NIL 表示这个源在光标处不适用，继续问下一个；非法 spec 直接跳过，
不让一个坏扩展把补全整个弄挂。"
  (let ((line-number (eikonal.cluffer:line-number point))
        (column      (eikonal.cluffer:cursor-position point)))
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

补全的候选是字符串，所以这种行直接不参与，不去猜对象的打印形式。"
  (let* ((line (eikonal.cluffer:find-line buffer line-number))
         (items (eikonal.cluffer:items line)))
    (when (every #'characterp items)
      (coerce items 'string))))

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

;;; ---------------------------------------------------------------------------
;;; 把候选写回缓冲区
;;; ---------------------------------------------------------------------------

(defun replace-completion-region (buffer spec new-text)
  "把 SPEC 的区间换成 NEW-TEXT，返回替换后光标所在的列。

**直接走 cluffer 的原语**，不走 `EDIT:DELETE`：那条路会往 kill ring 里塞东西。撤销是
挂在 cluffer 四个原语上的，所以照样可撤销；装饰则要像 COM-DELETE / COM-INSERT-ITEM
那样手动调整。只读检查也在这里做 —— 直接调 cluffer 会绕过 buffer 上的 `:AROUND`。"
  (check-buffer-writable buffer)
  (let* ((start (completion-spec-start spec))
         (end   (completion-spec-end spec))
         (line-number (completion-position-line start))
         (start-column (completion-position-column start))
         (end-column (completion-position-column end)))
    (unless (and (completion-position-p start)
                 (completion-position-p end)
                 (= line-number (completion-position-line end)))
      (error "补全区间必须是同一行：~a .. ~a" start end))
    (unless (<= start-column end-column)
      (error "补全区间反了：~a .. ~a" start end))
    (unless (completion-line-string buffer line-number)
      (error "补全区间里有非字符对象，不能按文本替换"))
    (let ((line (eikonal.cluffer:find-line buffer line-number))
          (count (- end-column start-column)))
      ;; 从右往左删，位置不会因为前面的删除而漂。
      (loop for column from (1- end-column) downto start-column
            do (eikonal.cluffer:delete-item-at-position line column))
      (when (plusp count)
        (adjust-decorations-for-deletion buffer line-number start-column count))
      (loop for i from 0 below (length new-text)
            for character = (char new-text i)
            do (eikonal.cluffer:insert-item-at-position
                line character (+ start-column i)))
      (when (plusp (length new-text))
        (adjust-decorations-for-insertion buffer line-number start-column
                                          (length new-text)))
      ;; 光标在区间里（调用者保证 point 在 start..end 之间）；替换后落在新文本末尾。
      (let ((point (edit:point buffer)))
        (when (= (eikonal.cluffer:line-number point) line-number)
          (setf (eikonal.cluffer:cursor-position point)
                (+ start-column (length new-text)))))
      (+ start-column (length new-text)))))

;;; ---------------------------------------------------------------------------
;;; 一个不依赖语言模式的源：当前缓冲区里的词
;;; ---------------------------------------------------------------------------

(defun completion-word-character-p (character)
  "词字符：字母数字、下划线与连字符。符号里的 `*`、`+` 等留给语言模式自己的源。"
  (or (alphanumericp character)
      (member character '(#\- #\_) :test #'char=)))

(defparameter +completion-word-line-window+ 256
  "单词源从光标所在行往上下各扫多少行。补全是手动触发的，这个范围够用，也不至于每次
按键扫整块缓冲区。")

(defparameter +completion-word-candidate-limit+ 2000
  "单词源最多收集多少个不同的词。排序/截断在 `COMPLETION-CANDIDATES` 里做，这里只挡
「几十万字的缓冲区一次收一屋子词」。")

(defun completion-map-line-words (buffer line-number function)
  "对 BUFFER 第 LINE-NUMBER 行里的每个词调用 FUNCTION；行里有非字符对象就跳过整行。"
  (let ((text (completion-line-string buffer line-number)))
    (when text
      (loop with length = (length text)
            with i = 0
            while (< i length)
            do (if (completion-word-character-p (char text i))
                   (let ((start i))
                     (loop while (and (< i length)
                                      (completion-word-character-p (char text i)))
                           do (incf i))
                     (funcall function (subseq text start i)))
                   (incf i))))))

(defun completion-buffer-words (buffer point)
  "当前缓冲区里以光标前那段词开头的词；没有可补的前缀就给 NIL。

Emacs 的 dabbrev 也是从光标附近往外找：这里先扫当前行，再扫上下各
`+COMPLETION-WORD-LINE-WINDOW+` 行。候选去重、排序由 `COMPLETION-CANDIDATES` 做。"
  (let* ((line-number (eikonal.cluffer:line-number point))
         (column      (eikonal.cluffer:cursor-position point))
         (string      (completion-line-string buffer line-number)))
    (when (and string (<= column (length string)))
      (let ((start column)
            (end column))
        (loop while (and (plusp start)
                         (completion-word-character-p (char string (1- start))))
              do (decf start))
        ;; 光标可能停在词中间：END 要一直扫到词尾，替换时才会把整个旧词换掉，而不是
        ;; 只换光标前那半截（否则 "al|pha" 补成 "alphalpha"）。
        (loop while (and (< end (length string))
                         (completion-word-character-p (char string end)))
              do (incf end))
        (let ((prefix (subseq string start column)))
          (when (plusp (length prefix))
            (let ((candidates '())
                  (line-count (eikonal.cluffer:line-count buffer)))
              (flet ((collect (word)
                       ;; 不在这里按前缀过滤：匹配风格（前缀/子串/fuzzy）是
                       ;; COMPLETION-CANDIDATES 的事。只把「跟当前词一模一样」的候选去掉。
                       (when (and (< (length candidates)
                                     +completion-word-candidate-limit+)
                                  (plusp (length word))
                                  (not (string= prefix word)))
                         (push word candidates))))
                (completion-map-line-words buffer line-number #'collect)
                (loop for delta from 1 to +completion-word-line-window+
                      do (let ((before (- line-number delta))
                               (after  (+ line-number delta)))
                           (when (>= before 0)
                             (completion-map-line-words buffer before #'collect))
                           (when (< after line-count)
                             (completion-map-line-words buffer after #'collect)))))
              (when candidates
                (make-completion-spec
                 :start (make-completion-position line-number start)
                 :end   (make-completion-position line-number end)
                 :collection candidates
                 :kind :word)))))))))

;;; ---------------------------------------------------------------------------
;;; 另一个不依赖语言模式的源：文件路径
;;; ---------------------------------------------------------------------------
;;;
;;; 只在光标前那段 token 里**有斜杠**时才出手（`src/fo`、`/usr/lo`、`~/Doc`）：没有
;;; 斜杠的词交给单词源，否则每个普通词都会去列当前目录，既慢又吵。候选是**从 token
;;; 起点开始的整段路径**，所以替换区间就是整个 token。

(defun completion-path-character-p (character)
  "路径 token 里允许的字符：非空白、非引号/括号/分隔标点。"
  (not (or (member character
                   '(#\Space #\Tab #\Newline #\Return
                     #\" #\' #\( #\) #\[ #\] #\{ #\}
                     #\, #\; #\:)
                   :test #'char=))))

(defun completion-path-token (buffer point)
  "光标前那段路径 token 的（起点列，token 字符串），没有就 NIL。"
  (let* ((line-number (eikonal.cluffer:line-number point))
         (column (eikonal.cluffer:cursor-position point))
         (string (completion-line-string buffer line-number)))
    (when (and string (<= column (length string)))
      (let ((start column))
        (loop while (and (plusp start)
                         (completion-path-character-p (char string (1- start))))
              do (decf start))
        (let ((token (subseq string start column)))
          (when (and (plusp (length token))
                     (find #\/ token))
            (values start token)))))))

(defun completion-file-paths (buffer point)
  "光标前的文件路径 token 展开成候选；token 里没有斜杠就给 NIL。

目录部分原样留在候选前面（`src/fo` → `src/foo.lisp`），所以调用方替换整个 token 就是
对的。相对路径按进程当前目录算 —— 和 `C-x C-f` 的默认目录一致。"
  (multiple-value-bind (start token) (completion-path-token buffer point)
    (when token
      (let* ((slash (position #\/ token :from-end t))
             (directory-part (and slash (subseq token 0 (1+ slash))))
             )
        (when directory-part
          (let* ((directory (ignore-errors
                              (uiop:ensure-directory-pathname directory-part)))
                 (files (and directory
                             (ignore-errors (uiop:directory-files directory))))
                 (subdirs (and directory
                               (ignore-errors (uiop:subdirectories directory)))))
            (when (or files subdirs)
              (let ((candidates '()))
                (dolist (path subdirs)
                  (push (concatenate 'string directory-part
                                     (car (last (pathname-directory path)))
                                     "/")
                        candidates))
                (dolist (path files)
                  (push (concatenate 'string directory-part
                                     (file-namestring path))
                        candidates))
                (make-completion-spec
                 :start (make-completion-position
                         (eikonal.cluffer:line-number point) start)
                 :end (make-completion-position
                       (eikonal.cluffer:line-number point)
                       (eikonal.cluffer:cursor-position point))
                 :collection candidates
                 :kind :path)))))))))

;;; 默认给所有缓冲区挂上路径源与单词源；路径源排在前面（它更具体，只在有斜杠时出手）。
;;; 模式可以用 `:VARIABLES` 换掉或叠加，用户也可以只改某一个缓冲区。
(setf (global-editor-variable 'completion-functions)
      (list #'completion-file-paths #'completion-buffer-words))
