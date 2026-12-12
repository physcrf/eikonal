;;; TEXT-DOCUMENT：document 自己拥有纯文本的存储（DS1 P1 的 text 后端）。
;;;
;;; 存储就是 SIMPLE-DOCUMENT 的节点向量：每行一个 text-run（非空时），行间一个
;;; line-break。纯文本是只有这两类节点的退化 document，与 buffer 的投影形状一致；
;;; 区别只在「谁是存储」——这里把正文直接放在 document 的节点向量里。
;;;
;;; 本文件只加三件事：
;;;
;;;   1. 从字符串/流建 document、写回流（P3 的 FILL-BUFFER-FROM-STREAM 会用它）；
;;;   2. 行索引：line-start 向量，让 (行, 列) ↔ document position 是
;;;      「二分找行 + 行内节点」而不是每次扫全篇（adapter 的 %BUFFER-LINE-NODE-STARTS
;;;      是同类预计算；这里把它留在 backend 自己身上）；
;;;   3. 编辑/撤销/回滚后让行索引失效——节点是原地向量替换，索引不能跟着猜。
;;;
;;; **行语义与 buffer 逐项对齐**（P1 conformance 的基准）：
;;;
;;;   * 文本按 #\Newline 切行；CRLF 里的 #\Return 是行内容的最后一个字符，不吞掉；
;;;   * 空行不产生 text-run，但每行（包括最后一个空行）都占一个 line-start；
;;;   * 行的「末尾缺口」是它后面那个 line-break 的位置；最后一行是文档末尾；
;;;   * 一行里的列 = 字符数（行内对象算一列）；位置只落在 text-run 内部或节点边界。
;;;
;;; 与 EIKONAL.DOCUMENT:MAKE-TEXT-DOCUMENT 的关系：那个函数建的是一般
;;; SIMPLE-DOCUMENT（给帮助页/聊天投影用）；本类在同样的节点形状上补行/列换算与
;;; 文件序列化。两者节点序列可以直接逐项比较（conformance 审计就是这么做的）。
(cl:in-package #:eikonal.buffer)

(defclass text-document (doc:simple-document)
  ((%line-starts
    :initform nil
    :accessor %text-document-line-starts
    :documentation
    "line -> 该行第一个节点的下标；长度 = 行数 + 1，最后一项是节点总数。
空行也占一项：它的起止是同一个 line-break 下标。")
   (%line-index-epoch
    :initform nil
    :accessor %text-document-line-index-epoch
    :documentation
    "The DOCUMENT-EDIT-EPOCH the cached line starts were built from.  A query
whose epoch differs rebuilds them, so a write path that forgets to invalidate can
only cost time, never answer stale line numbers (IN1.0)."))
  (:documentation
   "A document whose own node vector is the text storage (DS1 target D)."))

;;; ---------------------------------------------------------------------------
;;; 从文本建 document / 写回文本
;;; ---------------------------------------------------------------------------

(defun %text-nodes (text)
  "TEXT 的节点序列：每行一个 text-run（空行不给空 run），换行处一个 line-break。
末尾换行会多出一个空行，沿用旧 Cluffer 的行模型（`a\\n` 是两行）。"
  (let ((nodes '())
        (start 0)
        (length (length text)))
    (loop
      (let ((newline (position #\Newline text :start start)))
        (let ((line (subseq text start (or newline length))))
          (unless (zerop (length line))
            (push (doc:make-text-run line) nodes)))
        (if newline
            (progn
              (push (doc:make-line-break) nodes)
              (setf start (1+ newline)))
            (return))))
    (nreverse nodes)))

(defun buffer-text-nodes (text)
  "Public wrapper for %TEXT-NODES: split TEXT into text-run/line-break nodes."
  (%text-nodes text))

(defun make-text-document-from-string (text)
  "A TEXT-DOCUMENT over TEXT (one text run per non-empty line, line breaks between).
The text is the storage: DOCUMENT-PLAIN-TEXT answers the same characters."
  (make-instance 'text-document :nodes (%text-nodes text)))

(defun make-text-document-from-stream (stream)
  "Read STREAM to its end and build a TEXT-DOCUMENT; the stream's external format
decides the characters, exactly like FILL-BUFFER-FROM-STREAM."
  (let ((chunk (make-string 8192)))
    (make-text-document-from-string
     (with-output-to-string (out)
       (loop for count = (read-sequence chunk stream)
             while (plusp count)
             do (write-string chunk out :end count))))))

(defun write-text-document-to-stream (document stream)
  "Write DOCUMENT's plain text to STREAM.  Answers DOCUMENT."
  (write-string (doc:document-plain-text document) stream)
  document)

;;; ---------------------------------------------------------------------------
;;; 行索引
;;; ---------------------------------------------------------------------------

(defun %compute-line-starts (document)
  "One pass over the nodes; every line break ends a line, and the end of the
document is always appended (a trailing newline therefore names the empty last
line with the same index as the end)."
  (let* ((count (doc:document-node-count document))
         (starts (make-array 16 :adjustable t :fill-pointer 0)))
    (vector-push-extend 0 starts)
    (loop for index below count
          do (when (eq (doc:node-kind (doc:document-node-at document index))
                       :line-break)
               (vector-push-extend (1+ index) starts)))
    (vector-push-extend count starts)
    (coerce starts 'vector)))

(defun %line-starts (document)
  "DOCUMENT 的行索引，按 DOCUMENT-EDIT-EPOCH 惰性重建。

The edit path may still update the vector incrementally (one line edit on 200k
lines must not rescan), but that update records the epoch it corresponds to.  A
query whose epoch differs rebuilds from the nodes, so invalidation is structural:
no write path has to remember to call an invalidator (IN1.0)."
  (let ((cached (%text-document-line-starts document))
        (epoch (doc:document-edit-epoch document)))
    (if (and cached
             (%text-document-line-index-epoch document)
             (= epoch (%text-document-line-index-epoch document)))
        cached
        (let ((starts (%compute-line-starts document)))
          (setf (%text-document-line-starts document) starts
                (%text-document-line-index-epoch document) epoch)
          starts))))

(defun %invalidate-line-index (document)
  "Force a rebuild on the next query (tests and repair paths only)."
  (setf (%text-document-line-starts document) nil
        (%text-document-line-index-epoch document) nil)
  document)

(defun text-document-line-count (document)
  "DOCUMENT 的行数（`a\\n` 是 2 行：第二行是空行）。"
  (1- (length (%line-starts document))))

(defun %line-start (starts line)
  (aref starts line))

(defun %line-end-index (starts line)
  "该行内容之后那个节点的下标：非最后一行是它的 line-break，最后一行是节点总数。
空行的起止相同。"
  (let ((lines (1- (length starts))))
    (if (= line (1- lines))
        (aref starts lines)
        (1- (aref starts (1+ line))))))

(defun %line-item-count (document line)
  "一行的列数：text-run 的字符数 + 每个行内对象 1 列。"
  (let* ((starts (%line-starts document))
         (start (%line-start starts line))
         (end (%line-end-index starts line)))
    (loop for index from start below end
          sum (let ((node (doc:document-node-at document index)))
                (case (doc:node-kind node)
                  (:text (length (doc:node-text node)))
                  (:inline-object 1)
                  (t 0))))))

(defun %line-of-index (starts index)
  "下标 INDEX 所在的行：最后一个 starts[line] <= INDEX 的行。"
  (let ((lines (1- (length starts))))
    (loop with low = 0
          with high = (1- lines)
          while (< low high)
          do (let ((middle (floor (+ low high 1) 2)))
               (if (<= (aref starts middle) index)
                   (setf low middle)
                   (setf high (1- middle))))
          finally (return low))))

(defun %line-column-of-index (document starts line index)
  "INDEX 在 LINE 内的列：它前面节点的列数；INDEX 是行尾时返回整行宽度。"
  (let ((start (%line-start starts line)))
    (loop for node-index from start below index
          sum (let ((node (doc:document-node-at document node-index)))
                (case (doc:node-kind node)
                  (:text (length (doc:node-text node)))
                  (:inline-object 1)
                  (t 0))))))

;;; ---------------------------------------------------------------------------
;;; (行, 列) ↔ document position
;;; ---------------------------------------------------------------------------

(defun text-document-position (document line column)
  "LINE / COLUMN 处的 document position（COLUMN 按字符数，行内对象算一列）。

列超出该行宽度时贴到行尾缺口，与 BUFFER-DOCUMENT-POSITION 的 clamp 一致；
行超出范围时贴到最后一行。行的末尾缺口是 line-break 的位置（最后一行是文档末尾），
所以「行尾」只有一种拼法。"
  (let* ((starts (%line-starts document))
         (lines (1- (length starts)))
         (line (max 0 (min line (1- lines))))
         (index (%line-start starts line))
         (end (%line-end-index starts line))
         (remaining (max 0 column))
         (found
           (loop while (< index end)
                 do (let ((node (doc:document-node-at document index)))
                      (case (doc:node-kind node)
                        (:text
                         (let ((length (length (doc:node-text node))))
                           (if (< remaining length)
                               (return (doc:make-document-position index remaining))
                               (progn
                                 (decf remaining length)
                                 (incf index)))))
                        (:inline-object
                         (if (zerop remaining)
                             (return (doc:make-document-position index 0))
                             (progn
                               (decf remaining)
                               (incf index))))
                        (t
                         (error 'doc:document-boundary-error
                                :document document
                                :position (doc:make-document-position index 0))))))))
    (or found (doc:make-document-position end 0))))

(defun text-document-line-column (document position)
  "POSITION 的 (values LINE COLUMN)；不是节点边界时按 document 协议的规则报错。

行内 text-run 的偏移必须在 run 内，行尾/line-break 上的偏移必须是 0；空行的
起止都指向同一个 line-break。"
  (let* ((starts (%line-starts document))
         (lines (1- (length starts)))
         (index (doc:document-position-index position))
         (offset (doc:document-position-offset position))
         (count (aref starts lines)))
    (unless (<= 0 index count)
      (error 'doc:document-boundary-error :document document :position position))
    (let* ((line (%line-of-index starts index))
           (end (%line-end-index starts line)))
      (if (= index end)
          (progn
            (unless (zerop offset)
              (error 'doc:document-boundary-error
                     :document document :position position))
            (values line (%line-item-count document line)))
          (let ((node (doc:document-node-at document index)))
            (case (doc:node-kind node)
              (:text
               (unless (< offset (length (doc:node-text node)))
                 (error 'doc:document-boundary-error
                        :document document :position position))
               (values line
                       (+ (%line-column-of-index document starts line index)
                          offset)))
              (:inline-object
               (unless (zerop offset)
                 (error 'doc:document-boundary-error
                        :document document :position position))
               (values line
                       (%line-column-of-index document starts line index)))
              (t
               (error 'doc:document-boundary-error
                      :document document :position position))))))))

(defun text-document-line-text (document line)
  "LINE 的纯文本（不含行尾换行）；行号超出范围时报错。"
  (let* ((starts (%line-starts document))
         (lines (1- (length starts))))
    (unless (<= 0 line (1- lines))
      (error 'doc:document-boundary-error
             :document document
             :position (doc:make-document-position
                        (aref starts lines) 0)))
    (let ((start (%line-start starts line))
          (end (%line-end-index starts line)))
      (with-output-to-string (out)
        (loop for index from start below end
              do (write-string (doc:node-plain-text
                                (doc:document-node-at document index))
                               out))))))

;;; ---------------------------------------------------------------------------
;;; 应用层共用的 «position -> (行, 列)»
;;; ---------------------------------------------------------------------------

(defgeneric document-position-line-column (document position)
  (:documentation
   "POSITION 在 DOCUMENT 里的 (values 行 列)；所有 document（含 text-buffer）
共用同一个入口，应用层不要按后端类型分两条路。"))


(defmethod document-position-line-column ((document doc:document) position)
  "Tree/builder document 的退化投影：按 text-run 的字符数与 line-break 数行。

块节点按它的纯文本计入行内列；块内位置请用 DOCUMENT-POSITION-PATH 的调用方
自己解释（这里只给界面层「大致在第几行」用，和 main-surface 原来的回落一致）。"
  (let ((index (doc:document-position-index position))
        (offset (doc:document-position-offset position))
        (line 0)
        (column 0))
    (loop for position-index below index
          for node = (doc:document-node-at document position-index)
          do (case (doc:node-kind node)
               (:line-break (incf line) (setf column 0))
               (t (incf column (length (doc:node-plain-text node))))))
    (values line (+ column offset))))

(defmethod document-position-line-column ((document text-document) position)
  ;; 显示层会把“整篇末尾”折成最后一个文字节点的末尾（(index, len)），这个位置
  ;; 在节点边界检查里不是规范位置；先折成协议规范位置再查行/列。
  (text-document-line-column
   document (eikonal.document:document-position-canonical document position)))

(defgeneric document-line-column-position (document line column)
  (:documentation
   "DOCUMENT 里 (LINE, COLUMN) 的 document position；与
DOCUMENT-POSITION-LINE-COLUMN 互为逆。列超出本行时贴到行尾。"))


(defmethod document-line-column-position ((document text-document) line column)
  (text-document-position document line column))
