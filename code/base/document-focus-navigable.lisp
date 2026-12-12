;;; document-focus-navigable.lisp --- FM2 S4a：文档实现的 navigable 协议。
;;;
;;; SESSION-FOCUS-CURSOR 的 text-cursor 一直把 location 指向 document 本身
;;; （见 DOCUMENT-SESSION.LISP），但 document 没有实现 eikonal.focus 的
;;; navigable 方法，于是 `navigable-capabilities` 是 NIL、`cursor-move` 不动。
;;; 这里补上纯层实现（不碰 GUI/session 状态）：
;;;
;;;   :character   document-gap-next/prev（CM3 的缝隙代数，边界总函数）
;;;   :word        Emacs 风格：forward 到词尾，backward 到词首
;;;   :line        以 line-break 节点为行界；next 到下一行首，prev 到本行/上一行首
;;;   :paragraph   根层 block 为段；next 到下一段首，prev 到本段/上一段首
;;;
;;; 词/行/段的实现只调用 document 协议（gap-prev/next、gap-atoms、position-path），
;;; 不复制第二份位置真相。GUI 移动命令是否改走 cursor-move 是后续切片；这里先让
;;; 纯层 cursor-move 真的会动，并把“caps=NIL、move 不动”的现状变红。

(cl:in-package #:eikonal.base)

;;; ---------------------------------------------------------------------------
;;; 1. 位置与字符分类
;;; ---------------------------------------------------------------------------

(defun %document-character-gap (document position)
  "把 POSITION 规范化成合法缝隙；非法返回 NIL。"
  (and position
       (ignore-errors
         (and (doc:document-position-valid-p document position)
              (doc:document-position-canonical document position)))))

(defun %document-start-gap (document)
  (ignore-errors
    (doc:document-position-canonical document (doc:make-document-position 0 0))))

(defun %document-end-gap (document)
  (ignore-errors
    (doc:document-position-canonical
     document (doc:make-document-position (doc:document-node-count document) 0))))

(defun %document-gap-character (document gap side)
  "GAP 左/右侧的文本字符；结构点或文档边缘返回 NIL。"
  (multiple-value-bind (left right)
      (ignore-errors (doc:document-gap-atoms document gap))
    (let ((atom (if (eq side :left) left right)))
      (and atom
           (eq :text (getf atom :kind))
           (getf atom :character)))))

(defun %document-word-character-p (character)
  "词字符：字母/数字，或非空白的非 ASCII 字符（够用的默认，不是分词器）。"
  (and character
       (not (member character '(#\Space #\Tab #\Newline #\Return #\Page)))
       (or (alphanumericp character)
           (>= (char-code character) #x80))))

(defun %document-word-gap-p (document gap side)
  (%document-word-character-p (%document-gap-character document gap side)))

;;; ---------------------------------------------------------------------------
;;; 2. 单位移动（纯函数；返回位置或 NIL）
;;; ---------------------------------------------------------------------------

(defun %document-character-forward (document position)
  (let ((gap (%document-character-gap document position)))
    (and gap (doc:document-gap-next document gap))))

(defun %document-character-backward (document position)
  (let ((gap (%document-character-gap document position)))
    (and gap (doc:document-gap-prev document gap))))

(defun %document-word-forward (document position)
  "M-f：从当前位置走到当前/下一个词的词尾；没有词 NIL。"
  (let ((gap (%document-character-gap document position)))
    (when gap
      ;; 先跳过右侧的非词字符和结构点（line-break/block 边界），再走完一个词。
      (loop while (and gap
                       (let ((character (%document-gap-character document gap :right)))
                         (or (null character)
                             (not (%document-word-character-p character)))))
            do (setf gap (doc:document-gap-next document gap)))
      (when (and gap (%document-word-gap-p document gap :right))
        (loop while (and gap (%document-word-gap-p document gap :right))
              do (setf gap (doc:document-gap-next document gap)))
        gap))))

(defun %document-word-backward (document position)
  "M-b：从当前位置走到前一个/当前词的词首；没有词 NIL。"
  (let ((gap (%document-character-gap document position)))
    (when gap
      (loop while (and gap
                       (let ((character (%document-gap-character document gap :left)))
                         (or (null character)
                             (not (%document-word-character-p character)))))
            do (setf gap (doc:document-gap-prev document gap)))
      (when (and gap (%document-word-gap-p document gap :left))
        (loop while (and gap (%document-word-gap-p document gap :left))
              do (setf gap (doc:document-gap-prev document gap)))
        gap))))

(defun %document-left-atom-kind (document gap)
  (multiple-value-bind (left right)
      (doc:document-gap-atoms document gap)
    (declare (ignore right))
    (getf left :kind)))

(defun %document-line-start-forward (document position)
  "下一行的行首：第一个左侧原子是 line-break 的缝隙；没有下一行 NIL。"
  (let ((gap (%document-character-gap document position)))
    (loop while gap
          do (setf gap (doc:document-gap-next document gap))
             (when (and gap (eq :line-break (%document-left-atom-kind document gap)))
               (return gap))
          finally (return nil))))

(defun %document-first-caret-gap (document)
  "第一个真正的 caret 缝隙（根层第一个 block 里的第一个叶子）。"
  (let ((start (%document-start-gap document)))
    (or (and start (doc:document-gap-next document start))
        start)))

(defun %document-line-start-backward (document position)
  "当前行或上一行的行首。已在第一行行首时 NIL；在行中间时回到本行行首。"
  (let ((gap (%document-character-gap document position))
        (first (%document-first-caret-gap document)))
    (when gap
      (cond
        ((and first (doc:position-same-gap-p document gap first)) nil)
        (t
         ;; 行首（左侧是 line-break）时先退过 line-break，找上一行行首；
         ;; 行中间则直接退到本行行首。
         (let ((probe (if (eq :line-break (%document-left-atom-kind document gap))
                          (doc:document-gap-prev document gap)
                          gap)))
           (loop while (and probe
                            (not (doc:position-same-gap-p document probe first))
                            (not (eq :line-break
                                     (%document-left-atom-kind document probe))))
                 do (setf probe (doc:document-gap-prev document probe)))
           (cond
             ((null probe) first)
             ((and first (doc:position-same-gap-p document probe first)) first)
             ((eq :line-break (%document-left-atom-kind document probe)) probe)
             (t first))))))))

(defun %document-root-block-index (position)
  (let* ((path (doc:document-position-path position))
         (index (and path (plusp (length path)) (aref path 0))))
    index))

(defun %document-root-block-p (document index)
  (and (integerp index)
       (< -1 index (doc:document-node-count document))
       (typep (doc:document-node-at document index) 'doc:block)))

(defun %document-root-gap (document index)
  "根层第 INDEX 个节点之前的缝隙（INDEX = node-count 时是尾隙）。"
  (ignore-errors
    (doc:document-position-canonical document
                                     (doc:make-document-position index 0))))

(defun %document-block-first-gap (document index)
  "根层第 INDEX 个 block 里的第一个 caret 缝隙。"
  (let ((before (%document-root-gap document index)))
    (or (and before (doc:document-gap-next document before))
        before)))

(defun %document-paragraph-forward (document position)
  "下一段的段首：下一个根层 block 的第一个 caret 缝隙；没有下一段 NIL。"
  (let* ((gap (%document-character-gap document position))
         (root (and gap (%document-root-block-index gap)))
         (count (doc:document-node-count document)))
    (when (and gap root)
      (let ((start (if (%document-root-block-p document root) (1+ root) root)))
        (loop for index from start below count
              when (%document-root-block-p document index)
                do (return (%document-block-first-gap document index))
              finally (return nil))))))

(defun %document-paragraph-backward (document position)
  "本段或上一段的段首：前一个根层 block 的第一个 caret 缝隙；
当前正在某段中间时先回到本段段首。"
  (let* ((gap (%document-character-gap document position))
         (root (and gap (%document-root-block-index gap)))
         (first (%document-first-caret-gap document)))
    (when gap
      (cond
        ((and first (doc:position-same-gap-p document gap first)) nil)
        ((null root) (%document-start-gap document))
        ;; 当前在 block 里但不在段首：先回本段。
        ((and (%document-root-block-p document root)
              (let ((before (doc:document-gap-prev document gap)))
                (and before (eql root (%document-root-block-index before)))))
         (%document-block-first-gap document root))
        (t
         (let ((start (if (%document-root-block-p document root) root
                          (min root (1- (doc:document-node-count document))))))
           (loop for index from (1- start) downto 0
                 when (%document-root-block-p document index)
                   do (return (%document-block-first-gap document index))
                 finally (return (%document-start-gap document)))))))))

;;; ---------------------------------------------------------------------------
;;; 3. eikonal.focus 方法
;;; ---------------------------------------------------------------------------

(defmethod eikonal.focus:navigable-capabilities ((document doc:document))
  '(:character :word :line :paragraph))

(defmethod eikonal.focus:navigable-revision ((document doc:document))
  (doc:document-revision document))

(defmethod eikonal.focus:navigable-focus-mode ((document doc:document))
  :caret)

(defmethod eikonal.focus:navigable-default-position ((document doc:document))
  "第一个可停的 caret 缝隙；空文档是尾隙。"
  (or (%document-first-caret-gap document)
      (%document-end-gap document)))

(defmethod eikonal.focus:navigable-item-at ((document doc:document) position)
  (and (ignore-errors (doc:document-position-valid-p document position))
       position))

(defmethod eikonal.focus:position= ((document doc:document) first second)
  (declare (ignore document))
  (and first second (doc:position= first second)))

(defmethod eikonal.focus:navigable-clamp-position ((document doc:document)
                                                   position)
  "合法性检查：越界/失效位置退到文档末尾；空文档退到末尾缝隙。"
  (or (%document-character-gap document position)
      (%document-end-gap document)
      (%document-start-gap document)))

(defmethod eikonal.focus:navigable-focus-state ((document doc:document)
                                                position)
  "位置是纯值快照；document revision 变化由 manager 用 clamp 兜底。"
  (declare (ignore document))
  position)

(defmethod eikonal.focus:navigable-restore-focus-state ((document doc:document)
                                                        state)
  (and (ignore-errors (doc:document-position-valid-p document state))
       (values (doc:document-position-canonical document state) state)))

(defmethod eikonal.focus:navigable-next ((document doc:document) position
                                         (unit (eql :character)))
  (%document-character-forward document position))

(defmethod eikonal.focus:navigable-prev ((document doc:document) position
                                         (unit (eql :character)))
  (%document-character-backward document position))

(defmethod eikonal.focus:navigable-next ((document doc:document) position
                                         (unit (eql :word)))
  (%document-word-forward document position))

(defmethod eikonal.focus:navigable-prev ((document doc:document) position
                                         (unit (eql :word)))
  (%document-word-backward document position))

(defmethod eikonal.focus:navigable-next ((document doc:document) position
                                         (unit (eql :line)))
  (%document-line-start-forward document position))

(defmethod eikonal.focus:navigable-prev ((document doc:document) position
                                         (unit (eql :line)))
  (%document-line-start-backward document position))

(defmethod eikonal.focus:navigable-next ((document doc:document) position
                                         (unit (eql :paragraph)))
  (%document-paragraph-forward document position))

(defmethod eikonal.focus:navigable-prev ((document doc:document) position
                                         (unit (eql :paragraph)))
  (%document-paragraph-backward document position))

(defmethod eikonal.focus:navigable-describe-focus ((document doc:document))
  (declare (ignore document))
  (values :document "document"))
