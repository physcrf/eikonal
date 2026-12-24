;;; 词边界：一个协议 + 一个默认 provider（WB1）。
;;;
;;; 这里只回答「同一段纯文本里，从偏移 X 往 DIRECTION 走，下一个词边在哪个偏移」。
;;; 位置算术不在这里：buffer 用 point、document 用 (节点, 偏移)，两个适配器各自把
;;; 偏移换回自己的位置（见 WORD-MOTION.LISP 与 MOTION-TABLE.LISP）。
;;;
;;; 默认 provider 只用 Unicode 字符类，不装词典：
;;;   * 空白、标点、符号是分隔；
;;;   * 拉丁字母/数字/下划线连成 run，整段一个词（英文/代码不回归）；
;;;   * 汉字（script=Han）**每字一个单元**，不再整句跳；
;;;   * 假名/谚文等其它字母仍按 run（日文不逐字，避免更碎）；
;;;   * 组合记号/变体选择符/ZWJ 序列不拆半个 grapheme。
;;; 按词而不是按字的中文分词是可选 provider（WB1 §3.8），core 不依赖。
(cl:in-package #:eikonal.editor.base)

;;; ---------------------------------------------------------------------------
;;; Motion context 与协议
;;; ---------------------------------------------------------------------------

(defstruct motion-context
  "一次词位移的输入：文本 + 偏移 + 内容类型（WB1 §3.1）。

TEXT/OFFSET 是当前文本与字符偏移；MODE/KIND 决定用哪个 provider（阶段 1 只有默认的
:PROSE）；DOCUMENT/PANE 给位置适配器留位 —— document 用于位置转换，pane 用于
apply/refresh。"
  (text "" :type string :read-only t)
  (offset 0 :type fixnum :read-only t)
  (mode nil)
  (kind :prose)
  ;; 可选 :subword（WB1 Stage 3 余项）：:CODE run 里再按 camelCase 拆。
  (subword nil)
  (document nil)
  (pane nil))

(defgeneric next-word-boundary (context direction)
  (:documentation
   "返回 CONTEXT 在 DIRECTION（:FORWARD / :BACKWARD）方向的下一个词边偏移。

边界函数是纯函数：同 context + direction 给同一个偏移，不移动光标、不改 document。
到文本头/尾给 0 / 长度；调用方把「没有位移」当 no-op。"))

(defun word-boundary-offset (text offset direction &key (kind :prose) subword)
  "纯文本入口：TEXT 里从 OFFSET 往 DIRECTION 的下一个词边。

SUBWORD 为真且 KIND 是 :CODE 时，标识符里再按 camelCase 拆（`fooBar` → `foo|Bar`）；
默认不拆（WB1 的可选项，不改变默认行为）。"
  (next-word-boundary (make-motion-context :text text :offset offset :kind kind
                                          :subword subword)
                      direction))

;;; ---------------------------------------------------------------------------
;;; 字符类（默认 provider 的唯一判断依据）
;;; ---------------------------------------------------------------------------

(defun %char-category (character)
  "CHARACTER 的 Unicode 大类（SBCL 的 SB-UNICODE）。"
  (sb-unicode:general-category character))

(defun %han-character-p (character)
  "汉字（含扩展区/兼容区）：一个字符就是一个词单元。"
  (eq (sb-unicode:script character) :han))

(defun %grapheme-extender-p (character)
  "能并进前一个 grapheme 的字符：组合记号、变体选择符、肤色修饰、keycap、ZWJ。

ZWJ 本身也算：它后面那个字符由 `%CLUSTER-END` 的第二个分支接上。"
  (let ((code (char-code character)))
    (or (member (%char-category character) '(:mn :mc :me))
        (<= #xFE00 code #xFE0F)
        (<= #x1F3FB code #x1F3FF)
        (= code #x20E3)
        (= code #x200D))))

(defun %cluster-end (text index)
  "TEXT 里 INDEX 处字符所在 grapheme 簇的结束偏移（不含）。"
  (let ((length (length text))
        (end (1+ index)))
    (loop while (< end length)
          do (let ((character (char text end)))
               (cond ((%grapheme-extender-p character)
                      (incf end))
                     ;; ZWJ 后面那个字符也属于同一簇。
                     ((= (char-code (char text (1- end))) #x200D)
                      (incf end))
                     (t (return end))))
          finally (return end))))

(defun %cluster-start (text offset)
  "TEXT 里结束于 OFFSET 的 grapheme 簇的开始偏移。"
  (let ((start (1- offset)))
    (loop
      (cond ((<= start 0) (return 0))
            ((%grapheme-extender-p (char text start)) (decf start))
            ((= (char-code (char text (1- start))) #x200D) (decf start))
            (t (return start))))))

(defparameter +code-word-characters+ "-_$!?*%+=&"
  "代码 provider 里算标识符一部分的标点（`_` 之外的那些）。")

(defparameter +path-separator-characters+ "/\\.:"
  "路径 provider 的分隔符：路径段之间断词。")

(defun %code-word-character-p (character)
  "代码里的标识符字符：字母/数字/下划线 + 常见标识符标点。"
  (or (alphanumericp character)
      (char= character #\_)
      (find character +code-word-characters+ :test #'char=)))

(defun %path-separator-character-p (character)
  (find character +path-separator-characters+ :test #'char=))

(defun %cluster-class (text start &optional (kind :prose))
  "簇的边界类别：:SEPARATOR / :RUN（连续同类字符）/ :SINGLE（汉字，一字一元）。

KIND 决定什么算词（WB1 §3.6）：
  * :PROSE / :CELL —— 默认 Unicode 规则，汉字按字；
  * :CODE —— 标识符连续（含 `- _ $ ! ? * % + = &`），汉字也算 run；
  * :PATH —— `/ \\ . :` 是分隔，其余（含 `-`）算段内。

Marks 落在簇首只可能是坏序列，按分隔算，不把半个 grapheme 当词。"
  (let* ((character (char text start))
         (category (%char-category character)))
    (cond
      ((eq kind :code)
       (cond ((null category)
              (if (%code-word-character-p character) :run :separator))
             ((member category '(:zs :zl :zp :cc :cf :mn :mc :me))
              :separator)
             ((member category '(:lu :ll :lt :lm :lo :nd :nl :no :pc))
              :run)
             ((member category '(:pd :po :ps :pe :sc :sm))
              (if (%code-word-character-p character) :run :separator))
             (t :separator)))
      ((eq kind :path)
       (cond ((null category)
              (if (%path-separator-character-p character) :separator :run))
             ((member category '(:zs :zl :zp :cc :cf :mn :mc :me))
              :separator)
             (t (if (%path-separator-character-p character) :separator :run))))
      ((null category)
       (if (or (alphanumericp character) (char= character #\_)) :run :separator))
      ((member category '(:zs :zl :zp :cc :cf :mn :mc :me)) :separator)
      ((eq category :pc) :run)
      ((member category '(:lu :ll :lt :lm :lo :nd :nl :no))
       (if (%han-character-p character) :single :run))
      (t :separator))))

;;; ---------------------------------------------------------------------------
;;; 默认 provider
;;; ---------------------------------------------------------------------------

(defun %skip-class-forward (text index class &optional (kind :prose))
  (let ((length (length text)))
    (loop while (and (< index length)
                     (eq (%cluster-class text index kind) class))
          do (setf index (%cluster-end text index)))
    index))

(defun %skip-class-backward (text index class &optional (kind :prose))
  "从 INDEX 往回走，跳过一串 CLASS 类簇（INDEX 是簇边界）。"
  (loop while (plusp index)
        do (let ((start (%cluster-start text index)))
             (if (eq (%cluster-class text start kind) class)
                 (setf index start)
                 (return index)))
        finally (return index)))

(defun %camel-boundary-p (text index)
  "TEXT 在 INDEX 处该拆吗：小写/数字 → 大写，或大写缩写 → 大写+小写（HTTPServer）。"
  (and (> index 0) (< index (length text))
       (let* ((char (char text index))
              (prev (char text (1- index)))
              (next (and (< (1+ index) (length text)) (char text (1+ index)))))
         (and (upper-case-p char)
              (or (lower-case-p prev)
                  (digit-char-p prev)
                  (and (upper-case-p prev) next (lower-case-p next)))))))

(defun %subword-forward (text start end)
  "START..END 的 run 里，第一个 camel 边界；没有给 END。"
  (or (loop for index from (1+ start) below end
            when (%camel-boundary-p text index) return index)
      end))

(defun %subword-backward (text start end)
  "START..END 的 run 里，END 之前最后一个 camel 边界；没有给 START。"
  (or (loop for index from (1- end) downto (1+ start)
            when (%camel-boundary-p text index) return index)
      start))

(defun %word-forward (text offset &optional (kind :prose) subword)
  "DIRECTION = :FORWARD 的边界：在 run 里走到 run 尾，在汉字单元上走一个单元，
在分隔符上先跳过分隔再吃一个词。

SUBWORD 为真且 KIND 是 :CODE 时，run 里再按 camelCase 拆（`fooBar` → `foo`）。
"
  (let ((length (length text))
        (index (min (max offset 0) (length text))))
    (flet ((run-end (start)
             (let ((end (%skip-class-forward text start :run kind)))
               (if (and subword (eq kind :code))
                   (%subword-forward text start end)
                   end))))
      (loop
        (when (>= index length) (return length))
        (case (%cluster-class text index kind)
          (:run (return (run-end index)))
          (:single (return (%cluster-end text index)))
          (t (setf index (%skip-class-forward text index :separator kind))
             (when (>= index length) (return length))
             (case (%cluster-class text index kind)
               (:run (return (run-end index)))
               (:single (return (%cluster-end text index)))
               (t (return index)))))))))

(defun %word-backward (text offset &optional (kind :prose) subword)
  "DIRECTION = :BACKWARD 的边界，与 `%WORD-FORWARD` 对称。"
  (let ((index (min (max offset 0) (length text))))
    (flet ((run-start (end)
             (let ((start (%skip-class-backward text end :run kind)))
               (if (and subword (eq kind :code))
                   (%subword-backward text start end)
                   start))))
      (loop
        (when (<= index 0) (return 0))
        (let* ((start (%cluster-start text index))
               (class (%cluster-class text start kind)))
          (case class
            (:run (return (run-start start)))
            (:single (return start))
            (t (setf index (%skip-class-backward text index :separator kind))
               (when (<= index 0) (return 0))
               (let* ((start (%cluster-start text index))
                      (class (%cluster-class text start kind)))
                 (case class
                   (:run (return (run-start start)))
                   (t (return start)))))))))))

(defgeneric mode-word-boundary-provider (mode)
  (:documentation
   "可选**分词** provider（WB1 Stage 4）：返回一个函数或 NIL。

函数签名 `(LAMBDA (TEXT OFFSET DIRECTION) …)`，返回下一个词边偏移（整数）或 NIL；
抛错/NIL/越界都回落默认 Unicode 规则，不阻断编辑。默认没注册 —— core 不带词典，
中文/日文/泰文分词包在加载时给某个 mode 挂上（或在 mode 里实现这个方法）。
   ")
  (:method ((mode t))
    (declare (ignore mode))
    nil))

(defun %provider-boundary (context direction)
  "问 MODE 的分词 provider 要下一个边界；没注册/失败/没挪动都给 NIL（回落默认）。

只对散文/单元格尝试：代码/路径有自己的词法，不该被自然语言分词器改道。"
  (when (member (motion-context-kind context) '(:prose :cell) :test #'eq)
    (let* ((mode (motion-context-mode context))
           (text (motion-context-text context))
           (offset (motion-context-offset context))
           (provider (and mode
                          (with-noted-errors () (mode-word-boundary-provider mode)))))
      (when (functionp provider)
        (with-noted-errors ()
         (let ((next (funcall provider text offset direction)))
           (when (and (integerp next)
                      (<= 0 next (length text))
                      (/= next offset))
             next)))))))

(defmethod next-word-boundary ((context motion-context) direction)
  "按 `MOTION-CONTEXT-KIND` 选 provider。

:PROSE / :CELL 先用 mode 的分词 provider（**可选**，没注册就跳过），再回落默认
Unicode/脚本规则（WB1 §3.3）；:CODE 整标识符一个词；:PATH 按路径段。没有注册的
kind 一律回落到 :PROSE。"
  (let ((text (motion-context-text context))
        (offset (motion-context-offset context))
        (kind (motion-context-kind context)))
    (or (%provider-boundary context direction)
        (let ((kind (if (member kind '(:code :path)) kind :prose))
              (subword (and (motion-context-subword context) t)))
          (ecase direction
            (:forward (%word-forward text offset kind subword))
            (:backward (%word-backward text offset kind subword)))))))

;;; ---------------------------------------------------------------------------
;;; kind 从哪来：mode 优先，其次节点类型
;;; ---------------------------------------------------------------------------

(defgeneric mode-word-boundary-subword-p (mode)
  (:documentation
   "MODE 要不要在 :CODE 标识符里按 camelCase 再拆（WB1 可选项，默认 NIL）。

只影响 `:CODE`：散文/路径/单元格不受影响；命令与 C-左/右 共用这个意见。
   ")
  (:method ((mode t))
    (declare (ignore mode))
    nil))

(defgeneric mode-word-boundary-kind (mode document text offset)
  (:documentation
   "MODE 对 (DOCUMENT, TEXT, OFFSET) 的词边界 kind 给出意见；没意见给 NIL。

返回 :PROSE / :CODE / :PATH / :CELL 之一。默认方法没意见 —— 由节点类型兜底。
Markdown 模式用它把围栏内的位置判成 :CODE（WB1 §3.6）。")
  (:method ((mode t) document text offset)
    (declare (ignore mode document text offset))
    nil))

(defun %node-word-boundary-kind (document caret)
  "按光标所在节点的类型猜 kind：代码块/代码格源码 → :CODE，表格 → :CELL，其余 :PROSE。"
  (multiple-value-bind (cell cell-path)
      (eikonal.code-cell:nearest-code-cell document caret)
    (when cell
      (let ((path (doc:document-position-path caret)))
        (return-from %node-word-boundary-kind
          (if (and (> (length path) (length cell-path))
                   (zerop (aref path (length cell-path))))
              :code
              :prose)))))
  (let* ((index (doc:document-position-index caret))
         (count (doc:document-node-count document))
         (node (and (< index count)
                    (doc:document-node-at document index))))
    (case (and node (doc:node-kind node))
      (:block
       (case (doc:node-block-kind node)
         (:code :code)
         (:table :cell)
         (t :prose)))
      (t :prose))))

(defun document-word-boundary-kind (mode document caret text offset)
  "词边界 kind：mode 的意见优先，其次节点类型，最后 :PROSE。"
  (or (and mode (mode-word-boundary-kind mode document text offset))
      (and document caret (%node-word-boundary-kind document caret))
      :prose))

(defun document-word-boundary-kind-at (document position)
  "POSITION 处的词边界 kind（FM1.7.1：document-motion 的 provider 用）。

mode 还没有实现 `MODE-WORD-BOUNDARY-KIND`，所以这里只有节点类型这一层；
有 mode 意见时由命令层另算。
"
  (%node-word-boundary-kind document position))
