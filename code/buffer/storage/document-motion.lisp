;;; DOCUMENT-MOTION：纯层的 document 位置运动引擎（DC1）。
;;;
;;; 这个文件只回答一个问题：**给定一个 document 位置、一个单位和方向，下一个
;;; 位置是什么**。它不写 cursor、不认识 GUI、不把位置换成 GUI 的 buffer 文本偏移；
;;; `edit:move` / `apply-from-cursor`（EIKONAL.BUFFER 的 cursor 适配器）和
;;; `eikonal.focus:navigable-*`（EIKONAL.BASE 的焦点适配器）都只是它的消费者。
;;;
;;; 位置真相是 document 的 canonical gap（见 eikonal.document 的缝隙代数）：
;;;
;;;   * 每个函数都先 canonical 化再走；run 末尾 (i, len) 与下一个 (i+1, 0)
;;;     是同一个 gap，运动不能把它们当两步；
;;;   * 单位边界用 `document-gap-atoms` 判断，不 typecase 内容类型；
;;;   * 返回 NIL 表示「这个方向没有下一个位置」，边界错误由适配器 signal
;;;     （引擎本身是纯函数，不写 cursor、不发条件）。
;;;
;;; 单位语义（DC1 §2.3）：
;;;
;;;   item / semi-line / line / line-boundary  结构单位，text-document 的
;;;                                            line 用它的行索引（列保留）；
;;;   buffer / semi-buffer / buffer-boundary   只到文档首/尾，端点是 no-op；
;;;   word / sentence / paragraph              散文单位；paragraph 分
;;;                                            :blank-line（text-document /
;;;                                            扁平文档）与 :block（结构文档）；
;;;   page                                     未实现：明确
;;;                                            DOCUMENT-CURSOR-UNSUPPORTED-UNIT。
;;;
;;; 非目标：视觉行/软换行/goal column（view 层）、mode-aware 分词（纯层只留
;;; `document-word-boundary-provider` hook；GUI 的 WB1 以后接这里）、tree
;;; document 的完整 line 语义（本任务只保证 text-document 的 line）。
(cl:in-package #:eikonal.buffer)

;;; ---------------------------------------------------------------------------
;;; 条件（cursor 适配器与探针共用；放这里是因为 document-motion 先于
;;; document-cursor.lisp 加载）
;;; ---------------------------------------------------------------------------

(define-condition document-cursor-detached
    (edit:editing-condition eikonal.conditions:eikonal.error)
  ((operation :initarg :operation :reader document-cursor-detached-operation))
  (:report (lambda (condition stream)
             (format stream "document cursor 没有挂载位置，不能执行 ~a。"
                     (document-cursor-detached-operation condition))))
  (:documentation
   "光标被 detach 之后还想移动/编辑。DC1 统一成一个条件，避免各方法各自 type-error。"))

(define-condition document-cursor-unsupported-unit
    (edit:editing-condition eikonal.conditions:eikonal.error)
  ((unit :initarg :unit :reader document-cursor-unsupported-unit))
  (:report (lambda (condition stream)
             (format stream "document cursor 不支持 ~a 单位（DC1 未实现 page）。"
                     (document-cursor-unsupported-unit condition))))
  (:documentation
   "单位在这个后端没有实现。page 是唯一显式不做的单位；将来 tree line 也走这里。"))

;;; ---------------------------------------------------------------------------
;;; 位置工具
;;; ---------------------------------------------------------------------------

(defun document-position-gap (document position)
  "POSITION 的 canonical gap；不是合法位置时返回 NIL（不 signal）。"
  (and position
       ; swallow-ok: document position/gap 查询回落；文档数据不变
       (ignore-errors
         (and (doc:document-position-valid-p document position)
              (doc:document-position-canonical document position)))))

(defun document-position-start (document)
  "文档的第一个 caret 缝隙。空文档就是尾隙。"
  ; swallow-ok: document position/gap 查询回落；文档数据不变
  (ignore-errors
    (doc:document-position-canonical
     document (doc:make-document-position 0 0))))

(defun document-position-end (document)
  "文档的尾隙。"
  ; swallow-ok: document position/gap 查询回落；文档数据不变
  (ignore-errors
    (doc:document-position-canonical
     document (doc:make-document-position
               (doc:document-node-count document) 0))))

(defun document-position-clamp (document position)
  "把 POSITION 夹到最近的合法缝隙：非法位置退到尾隙，空文档退到首隙。"
  (or (document-position-gap document position)
      (document-position-end document)
      (document-position-start document)))

(defun document-position-caret-start (document)
  "第一个真正可停的 caret 缝隙（块文档要进入第一个块，而不是停在块节点前）。"
  (let ((start (document-position-start document)))
    (or (and start
             ; swallow-ok: document position/gap 查询回落；文档数据不变
             (let ((node (ignore-errors
                           (doc:document-node-at-path
                            document (doc:document-position-path start)))))
               (if (typep node 'doc:block)
                   (doc:document-gap-next document start)
                   start)))
        start)))

(defun document-position-caret-end (document)
  "最后一个真正可停的 caret 缝隙（块文档是最后一个块的内侧尾隙，不是块后的根隙）。"
  (let ((end (document-position-end document))
        (count (doc:document-node-count document)))
    (if (and end
             (plusp count)
             (typep (doc:document-node-at document (1- count)) 'doc:block))
        (or (doc:document-gap-prev document end) end)
        end)))

(defun %document-motion-forward-terminal (document gap)
  "向前运动到头时的落点；已经在头（最后一个 caret 缝隙）时 NIL。"
  (let ((end (document-position-caret-end document)))
    (and end
         (not (doc:position-same-gap-p document gap end))
         end)))

(defun %document-motion-backward-terminal (document gap)
  (let ((start (document-position-caret-start document)))
    (and start
         (not (doc:position-same-gap-p document gap start))
         start)))

(defun document-position-boundary-p (document position direction unit)
  "从 POSITION 按 UNIT/DIRECTION 走一步是否到边界/不动。"
  (let* ((gap (document-position-gap document position))
         ; swallow-ok: document position/gap 查询回落；文档数据不变
         (target (and gap (ignore-errors
                            (document-position-move document gap unit direction)))))
    (or (null gap)
        (null target)
        (doc:position-same-gap-p document gap target))))

;;; ---------------------------------------------------------------------------
;;; 缝隙两边的 item / atom
;;; ---------------------------------------------------------------------------

(defun %document-motion-atom (document gap side)
  "GAP 左/右侧的 atom plist；文档边缘/结构点返回 NIL。"
  (multiple-value-bind (left right)
      ; swallow-ok: document position/gap 查询回落；文档数据不变
      (ignore-errors (doc:document-gap-atoms document gap))
    (if (eq side :left) left right)))

(defun %document-motion-atom-kind (document gap side)
  (let ((atom (%document-motion-atom document gap side)))
    (and atom (getf atom :kind))))

(defun %document-motion-atom-character (document gap side)
  (let ((atom (%document-motion-atom document gap side)))
    (and atom (getf atom :character))))

(defun document-motion-item-after (document gap)
  "GAP 右侧的 item：字符 / inline object / 行间 #\\Newline；文档尾 NIL。"
  (let ((atom (%document-motion-atom document gap :right)))
    (case (and atom (getf atom :kind))
      (:text (getf atom :character))
      (:object (getf atom :object))
      (:line-break #\Newline)
      (t nil))))

(defun document-motion-item-before (document gap)
  "GAP 左侧的 item（同上，方向相反）。"
  (let ((atom (%document-motion-atom document gap :left)))
    (case (and atom (getf atom :kind))
      (:text (getf atom :character))
      (:object (getf atom :object))
      (:line-break #\Newline)
      (t nil))))

;;; ---------------------------------------------------------------------------
;;; Character
;;; ---------------------------------------------------------------------------

(defun document-position-character-next (document position)
  "下一个缝隙；文档尾 NIL。"
  (let ((gap (document-position-gap document position)))
    (and gap (document-position-gap document
                                    (doc:document-gap-next document gap)))))

(defun document-position-character-prev (document position)
  "上一个缝隙；文档首 NIL。"
  (let ((gap (document-position-gap document position)))
    (and gap (document-position-gap document
                                    (doc:document-gap-prev document gap)))))

;;; ---------------------------------------------------------------------------
;;; 行：text-document 用行索引（精确、O(1) 级）；其他 document 用缝隙走
;;; 行界（line-break 原子），与 FM2 的 focus :line 一致。
;;; ---------------------------------------------------------------------------

(defun %document-line-index (document gap)
  (if (typep document 'text-document)
      (nth-value 0 (text-document-line-column document gap))
      ;; 树文档的 line 语义不在 DC1 范围，这里只给「按 line-break 数出来的行」。
      (let ((line 0))
        (loop for probe = (document-position-start document)
                then (doc:document-gap-next document probe)
              while (and probe (doc:position< probe gap))
              do (when (eq :line-break
                           (%document-motion-atom-kind document probe :left))
                   (incf line))
              finally (return line)))))

(defun %document-line-start-gap (document gap)
  "缝隙走的当前行行首（不依赖行索引）。"
  (loop with current = gap
        for previous = (doc:document-gap-prev document current)
        for left = (%document-motion-atom-kind document current :left)
        do (cond
             ((or (null left) (eq left :line-break)) (return current))
             ((null previous) (return current))
             (t (setf current previous)))))

(defun %document-line-end-gap (document gap)
  "缝隙走的当前行行尾（右原子是 line-break 或文档尾的那个缝隙）。"
  (loop with current = gap
        for right = (%document-motion-atom-kind document current :right)
        do (cond
             ((or (null right) (eq right :line-break)) (return current))
             (t (let ((next (doc:document-gap-next document current)))
                  (if next (setf current next) (return current)))))))

(defun document-position-line-start (document position)
  "当前行的行首。"
  (let ((gap (document-position-gap document position)))
    (when gap
      (if (typep document 'text-document)
          (text-document-position document
                                  (nth-value 0 (text-document-line-column document gap))
                                  0)
          (%document-line-start-gap document gap)))))

(defun document-position-line-end (document position)
  "当前行的行尾（行尾缺口；最后一行是文档尾）。"
  (let ((gap (document-position-gap document position)))
    (when gap
      (if (typep document 'text-document)
          (multiple-value-bind (line column)
              (text-document-line-column document gap)
            (declare (ignore column))
            (text-document-position document line
                                    (%line-item-count document line)))
          (%document-line-end-gap document gap)))))

(defun document-position-line-next (document position)
  "严格下一行的行首；没有下一行 NIL。"
  (let ((gap (document-position-gap document position)))
    (when gap
      (if (typep document 'text-document)
          (let ((line (nth-value 0 (text-document-line-column document gap))))
            (and (< (1+ line) (text-document-line-count document))
                 (text-document-position document (1+ line) 0)))
          (let ((root (aref (doc:document-position-path gap) 0))
                (candidate (doc:document-gap-next document gap)))
            (loop while candidate
                  do (cond
                       ((and (> (length (doc:document-position-path candidate)) 1)
                             (/= root (aref (doc:document-position-path candidate) 0)))
                        (return nil))
                       ((eq :line-break
                            (%document-motion-atom-kind document candidate :left))
                        (return (document-position-gap document candidate)))
                       (t (setf candidate
                                (doc:document-gap-next document candidate))))
                  finally (return nil)))))))

(defun document-position-line-prev (document position)
  "严格上一行的行首；已经是第一行 NIL。"
  (let ((gap (document-position-gap document position)))
    (when gap
      (if (typep document 'text-document)
          (let ((line (nth-value 0 (text-document-line-column document gap))))
            (and (plusp line)
                 (text-document-position document (1- line) 0)))
          (let* ((start (%document-line-start-gap document gap))
                 (previous (doc:document-gap-prev document start)))
            (and previous
                 (document-position-gap
                  document (%document-line-start-gap document previous))))))))

(defun document-position-line-start-p (document position)
  (let ((gap (document-position-gap document position)))
    (and gap
         (let ((start (document-position-line-start document gap)))
           (and start (doc:position-same-gap-p document gap start))))))

(defun document-position-line-end-p (document position)
  (let ((gap (document-position-gap document position)))
    (and gap
         (let ((end (document-position-line-end document gap)))
           (and end (doc:position-same-gap-p document gap end))))))

(defun %document-line-advance (document line-start column)
  "从 LINE-START 向右走 COLUMN 个 item；列超出本行时夹到行尾。"
  (if (typep document 'text-document)
      (multiple-value-bind (line ignored)
          (text-document-line-column document line-start)
        (declare (ignore ignored))
        (text-document-position document line
                                (min column (%line-item-count document line))))
      (let ((end (%document-line-end-gap document line-start))
            (gap line-start))
        (loop repeat column
              while (and gap (not (doc:position-same-gap-p document gap end)))
              do (setf gap (doc:document-gap-next document gap)))
        (or gap end))))

(defun %document-line-step (document gap direction)
  "edit:line 的一步：换行并保留列（列夹到目标行宽）。"
  (let ((column (if (typep document 'text-document)
                    (nth-value 1 (text-document-line-column document gap))
                    (let ((start (%document-line-start-gap document gap))
                          (column 0))
                      (loop for probe = start
                              then (doc:document-gap-next document probe)
                            while (and probe
                                       (not (doc:position-same-gap-p
                                             document probe gap)))
                            do (incf column)
                            finally (return column))))))
    (let ((next (ecase direction
                  (:forward (document-position-line-next document gap))
                  (:backward (document-position-line-prev document gap)))))
      (and next (%document-line-advance document next column)))))

;;; ---------------------------------------------------------------------------
;;; 词：纯层默认分类 + 可选 provider hook
;;; ---------------------------------------------------------------------------

(defgeneric document-word-boundary-provider (document)
  (:documentation
   "可选 hook：(lambda (document position direction) ...) → 新位置或 NIL。
GUI 的 WB1 模式分词以后通过它注入；纯层默认是下面的 prose 分类。")
  (:method ((document t)) nil))

(defun %document-word-whitespace-p (character)
  (member character '(#\Space #\Tab #\Newline #\Return #\Page) :test #'char=))

(defun %document-word-punctuation-p (character)
  "非 ASCII 标点（CJK 标点/全角符号）不算词字符；ASCII 由 alphanumericp 判断。

U+FF00–FF65 里有全角字母（FF21–FF3A / FF41–FF5A），它们按词字符处理，只排除
全角标点段。"
  (let ((code (char-code character)))
    (or (<= #x2000 code #x206F)
        (<= #x3000 code #x303F)
        (<= #xFE30 code #xFE4F)
        (<= #xFF01 code #xFF0F)
        (<= #xFF1A code #xFF20)
        (<= #xFF3B code #xFF40)
        (<= #xFF5B code #xFF65))))

(defun document-word-character-p (character)
  "纯层 prose 词字符：字母数字，或非空白、非标点的非 ASCII 字符。"
  (and character
       (not (%document-word-whitespace-p character))
       (not (%document-word-punctuation-p character))
       (or (alphanumericp character)
           (>= (char-code character) #x80))))

(defun %document-word-gap-p (document gap side)
  (document-word-character-p
   (%document-motion-atom-character document gap side)))

(defun %document-word-next-default (document gap)
  (let ((start gap))
    (loop
      (let ((right (%document-motion-atom document gap :right)))
        (cond
          ((null right)
           (return (%document-motion-forward-terminal document gap)))
          ((and (eq :text (getf right :kind))
                (document-word-character-p (getf right :character)))
           (loop while (%document-word-gap-p document gap :right)
                 do (setf gap (doc:document-gap-next document gap)))
           (return gap))
          (t
           (let ((next (doc:document-gap-next document gap)))
             (if next (setf gap next) (return nil)))))))))

(defun %document-word-prev-default (document gap)
  (let ((start gap))
    (loop
      (let ((left (%document-motion-atom document gap :left)))
        (cond
          ((null left)
           (return (%document-motion-backward-terminal document gap)))
          ((and (eq :text (getf left :kind))
                (document-word-character-p (getf left :character)))
           (loop while (%document-word-gap-p document gap :left)
                 do (setf gap (doc:document-gap-prev document gap)))
           (return gap))
          (t
           (let ((previous (doc:document-gap-prev document gap)))
             (if previous (setf gap previous) (return nil)))))))))

(defun document-position-word-next (document position)
  (let ((gap (document-position-gap document position)))
    (when gap
      (let ((provider (document-word-boundary-provider document)))
        (if provider
            (document-position-gap document
                                   (funcall provider document gap :forward))
            (%document-word-next-default document gap))))))

(defun document-position-word-prev (document position)
  (let ((gap (document-position-gap document position)))
    (when gap
      (let ((provider (document-word-boundary-provider document)))
        (if provider
            (document-position-gap document
                                   (funcall provider document gap :backward))
            (%document-word-prev-default document gap))))))

;;; ---------------------------------------------------------------------------
;;; 句：`。！？.!?` + 收尾引号/括号，与 GUI document-unit-motion 同口径
;;; ---------------------------------------------------------------------------

(defun %document-sentence-terminator-p (character)
  (and character (member character '(#\. #\! #\? #\。 #\！ #\？) :test #'char=)))

(defun %document-sentence-closer-p (character)
  (and character
       (member character '(#\" #\' #\) #\] #\} #\） #\】 #\」 #\』) :test #'char=)))

(defun %document-sentence-whitespace-p (character)
  (%document-word-whitespace-p character))

(defun document-position-sentence-next (document position)
  "句末标点 + 收尾引号之后；没有下一句到文档尾（已在尾 NIL）。"
  (let ((gap (document-position-gap document position)))
    (when gap
      (let ((start gap))
        (loop
          (let ((right (%document-motion-atom document gap :right)))
            (cond
              ((null right)
               (return (%document-motion-forward-terminal document gap)))
              ((and (eq :text (getf right :kind))
                    (%document-sentence-terminator-p (getf right :character)))
               (setf gap (doc:document-gap-next document gap))
               (loop while (and gap
                                (%document-sentence-closer-p
                                 (%document-motion-atom-character
                                  document gap :right)))
                     do (setf gap (doc:document-gap-next document gap)))
               (return (or gap (document-position-end document))))
              (t
               (let ((next (doc:document-gap-next document gap)))
                 (if next (setf gap next) (return nil)))))))))))

(defun %document-sentence-start-after (document gap-after)
  "GAP-AFTER 是句末标点之后的缝隙：跳过收尾引号/括号与空白。"
  (let ((gap gap-after))
    (loop while (and gap
                     (%document-sentence-closer-p
                      (%document-motion-atom-character document gap :right)))
          do (setf gap (doc:document-gap-next document gap)))
    (loop while (and gap
                     (%document-sentence-whitespace-p
                      (%document-motion-atom-character document gap :right)))
          do (setf gap (doc:document-gap-next document gap)))
    (or gap (document-position-end document))))

(defun %document-sentence-separators-only-p (document from to)
  "FROM 到 TO 之间只有收尾引号/括号、空白或换行。"
  (let ((gap from))
    (loop while (and gap (doc:position< gap to))
          do (let ((atom (%document-motion-atom document gap :right)))
               (unless (and atom
                            (or (eq :line-break (getf atom :kind))
                                (and (eq :text (getf atom :kind))
                                     (or (%document-sentence-closer-p
                                          (getf atom :character))
                                         (%document-sentence-whitespace-p
                                          (getf atom :character))))))
                 (return nil)))
             (setf gap (doc:document-gap-next document gap))
          finally (return t))))

(defun document-position-sentence-prev (document position)
  "上一句句首；已经在句首时回到再上一句；没有上一句到文档首。

Emacs 语义（GUI `%sentence-backward-offset` 的同一口径）：句末标点 + 收尾
引号/空白之后算句首。位置本身就停在句末标点后面时，先跳过这个标点再找更早
的句子，否则 M-a 会原地不动。"
  (let ((gap (document-position-gap document position)))
    (when gap
      (let ((start gap)
            (current gap))
        (loop
          (let ((left (%document-motion-atom document current :left)))
            (cond
              ((null left)
               (return (%document-motion-backward-terminal document current)))
              ((and (eq :text (getf left :kind))
                    (%document-sentence-terminator-p (getf left :character)))
               (let ((after (doc:document-gap-next document current)))
                 (if (or (null after)
                         (%document-sentence-separators-only-p
                          document after start))
                     ;; 当前句就在 START 结束：继续找更早的句末标点。
                     (let ((previous (doc:document-gap-prev document current)))
                       (if previous
                           (setf current previous)
                           (return (document-position-start document))))
                     (return (%document-sentence-start-after document after)))))
              (t
               (let ((previous (doc:document-gap-prev document current)))
                 (if previous
                     (setf current previous)
                     (return nil)))))))))))

;;; ---------------------------------------------------------------------------
;;; 段：A 方案（text-document/扁平文档按空行；结构文档按根层 block）
;;; ---------------------------------------------------------------------------

(defgeneric document-paragraph-mode (document)
  (:documentation
   "PARAGRAPH 单位的语义：:blank-line（空行分段）或 :block（根层 block 分段）。
DC1 §2.3 的口径：text-document/扁平文档用 :blank-line，结构文档覆盖 :block。")
  (:method ((document doc:document))
    (if (loop for index below (doc:document-node-count document)
              thereis (typep (doc:document-node-at document index) 'doc:block))
        :block
        :blank-line))
  (:method ((document text-document))
    :blank-line))

(defun %document-line-blank-p (document line-start)
  "行内没有非空白字符、也没有 inline object 时为空白行。"
  (let ((end (document-position-line-end document line-start))
        (gap line-start))
    (loop while (and gap (not (doc:position-same-gap-p document gap end)))
          do (let ((item (document-motion-item-after document gap)))
               (when (or (null item)
                         (and (characterp item)
                              (not (%document-word-whitespace-p item)))
                         (not (characterp item)))
                 (return nil)))
             (setf gap (doc:document-gap-next document gap))
          finally (return t))))

(defun %document-paragraph-next-blank (document gap)
  (let* ((start (document-position-line-start document gap))
         (start-blank (%document-line-blank-p document start)))
    (if start-blank
        ;; 在段间空行里：跳过连续空行，下一段的首行就是答案。
        (let ((candidate (document-position-line-next document start)))
          (loop while (and candidate
                           (%document-line-blank-p document candidate))
                do (setf candidate (document-position-line-next document candidate)))
          candidate)
        ;; 在段内：找当前段之后的第一个空行，再跳过空行。
        (let ((candidate (document-position-line-next document start)))
          (loop while (and candidate
                           (not (%document-line-blank-p document candidate)))
                do (setf candidate (document-position-line-next document candidate)))
          (when candidate
            (loop while (and candidate
                             (%document-line-blank-p document candidate))
                  do (setf candidate (document-position-line-next document candidate)))
            candidate)))))

(defun %document-paragraph-start-of-line (document line-start)
  "LINE-START 所在段的首行行首（向上走到前一行是空行为止）。"
  (let ((current line-start))
    (loop for previous = (document-position-line-prev document current)
          while (and previous
                     (not (%document-line-blank-p document previous)))
          do (setf current previous))
    current))

(defun %document-paragraph-prev-blank (document gap)
  (let* ((start (document-position-line-start document gap))
         (blank (%document-line-blank-p document start)))
    (labels ((previous-paragraph (line-start)
               (let ((previous (document-position-line-prev document line-start)))
                 (loop while (and previous
                                  (%document-line-blank-p document previous))
                       do (setf previous (document-position-line-prev
                                          document previous)))
                 (and previous
                      (%document-paragraph-start-of-line document previous)))))
      (if blank
          (previous-paragraph start)
          (let ((paragraph-start (%document-paragraph-start-of-line
                                  document start)))
            (if (doc:position-same-gap-p document paragraph-start gap)
                (previous-paragraph paragraph-start)
                paragraph-start))))))

;;; :block（结构文档）：根层 block 就是段。

(defun %document-root-block-p (document index)
  (and (integerp index)
       (< -1 index (doc:document-node-count document))
       (typep (doc:document-node-at document index) 'doc:block)))

(defun %document-root-gap (document index)
  (document-position-gap
   document (doc:make-document-position index 0)))

(defun %document-block-first-gap (document index)
  (let ((before (%document-root-gap document index)))
    (or (and before (doc:document-gap-next document before))
        before)))

(defun %document-word-root-index (gap)
  (aref (doc:document-position-path gap) 0))

(defun %document-paragraph-next-block (document gap)
  (let* ((root (%document-word-root-index gap))
         (count (doc:document-node-count document))
         (start (if (%document-root-block-p document root) (1+ root) root)))
    (loop for index from start below count
          when (%document-root-block-p document index)
            do (return (%document-block-first-gap document index))
          finally (return nil))))

(defun %document-paragraph-prev-block (document gap)
  (let* ((root (%document-word-root-index gap))
         (first (document-position-caret-start document)))
    (cond
      ((and first (doc:position-same-gap-p document gap first)) nil)
      ((and (%document-root-block-p document root)
            (let ((before (doc:document-gap-prev document gap)))
              (and before (eql root (%document-word-root-index before)))))
       ;; 在块内但不在段首：先回本段。
       (%document-block-first-gap document root))
      (t
       (let ((start (if (%document-root-block-p document root)
                        root
                        (min root (1- (doc:document-node-count document))))))
         (loop for index from (1- start) downto 0
               when (%document-root-block-p document index)
                 do (return (%document-block-first-gap document index))
               finally (return (document-position-start document))))))))

(defun document-position-paragraph-next (document position)
  (let ((gap (document-position-gap document position)))
    (when gap
      (ecase (document-paragraph-mode document)
        (:blank-line (%document-paragraph-next-blank document gap))
        (:block (%document-paragraph-next-block document gap))))))

(defun document-position-paragraph-prev (document position)
  (let ((gap (document-position-gap document position)))
    (when gap
      (ecase (document-paragraph-mode document)
        (:blank-line (%document-paragraph-prev-blank document gap))
        (:block (%document-paragraph-prev-block document gap))))))

;;; ---------------------------------------------------------------------------
;;; 单位分派：一个入口，适配器只做「算目标 → 原子写 cursor / 报边界」
;;; ---------------------------------------------------------------------------

(defun document-position-move (document position unit direction)
  "从 POSITION 按 UNIT 走一步，返回目标 canonical gap 或 NIL（没有下一步）。

PAGE 显式 signal `document-cursor-unsupported-unit'；非法位置 signal
`document-cursor-detached'（纯引擎不写 cursor，但位置无效是调用方错误）。"
  (let ((gap (document-position-gap document position))
        (forward (ecase direction (:forward t) (:backward nil))))
    (unless gap
      (error 'document-cursor-detached :operation 'document-position-move))
    (flet ((end () (document-position-end document))
           (start () (document-position-start document)))
      (cond
        ((typep unit 'edit:item)
         (if forward
             (document-position-character-next document gap)
             (document-position-character-prev document gap)))
        ((typep unit 'edit:line)
         (%document-line-step document gap direction))
        ((typep unit 'edit:semi-line)
         ;; text.editing 语义：行首/行尾再退化为 item（退格合并行）。
         (if forward
             (if (document-position-line-end-p document gap)
                 (document-position-character-next document gap)
                 (document-position-line-end document gap))
             (if (document-position-line-start-p document gap)
                 (document-position-character-prev document gap)
                 (document-position-line-start document gap))))
        ((typep unit 'edit:line-boundary)
         (if forward
             (document-position-line-end document gap)
             (document-position-line-start document gap)))
        ((typep unit 'edit:buffer)
         (if forward (end) (start)))
        ((typep unit 'edit:semi-buffer)
         (if forward (end) (start)))
        ((typep unit 'edit:buffer-boundary)
         (if forward (end) (start)))
        ((typep unit 'edit:word)
         (if forward
             (document-position-word-next document gap)
             (document-position-word-prev document gap)))
        ((typep unit 'edit:sentence)
         (if forward
             (document-position-sentence-next document gap)
             (document-position-sentence-prev document gap)))
        ((typep unit 'edit:paragraph)
         (if forward
             (document-position-paragraph-next document gap)
             (document-position-paragraph-prev document gap)))
        ((typep unit 'edit:region)
         (error 'document-cursor-unsupported-unit :unit unit))
        ((typep unit 'edit::page)
         (error 'document-cursor-unsupported-unit :unit unit))
        ((eq unit t)
         ;; 兼容旧 (move cursor t dir)：整篇当 buffer 单位。
         (if forward (end) (start)))
        (t
         (error 'document-cursor-unsupported-unit :unit unit))))))

(defun document-position-range (document position unit direction)
  "UNIT/DIRECTION 覆盖的 document 区间（已按文档顺序）；没有位移给 NIL。

移动与删词共用 `DOCUMENT-POSITION-MOVE`：M-d/M-BS 的范围和 C-左/C-右 的目标
由同一个引擎回答，不再各算一套扫描。"
  (let* ((start (document-position-gap document position))
         (target (and start
                      (document-position-move document start unit direction))))
    (when (and start target
               (not (doc:position-same-gap-p document start target)))
      (if (eq direction :forward)
          (doc:make-document-range start target)
          (doc:make-document-range target start)))))

(defun document-motion-item-distance (document from to)
  "FROM 到 TO 之间的 item 步数（FROM 必须在 TO 之前或同一 gap）。"
  (let ((start (document-position-gap document from))
        (end (document-position-gap document to)))
    (unless (and start end)
      (error 'document-cursor-detached :operation 'document-motion-item-distance))
    (loop with gap = start
          for count from 0
          while (and gap (doc:position< gap end))
          do (setf gap (doc:document-gap-next document gap))
          finally (return count))))
