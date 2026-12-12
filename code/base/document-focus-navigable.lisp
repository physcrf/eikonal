;;; document-focus-navigable.lisp --- FM2 S4a + DC1：document 的 navigable 协议。
;;;
;;; SESSION-FOCUS-CURSOR 的 text-cursor 把 location 指向 document 本身，document
;;; 通过这里实现 eikonal.focus 的 navigable 方法。DC1 起这些方法**不再自己扫
;;; 描**：character/word/line/paragraph 全部委托给 eikonal.buffer 的纯层引擎
;;; （code/buffer/storage/document-motion.lisp），edit cursor 与 focus cursor 只有
;;; 一份运动语义。
;;;
;;; 四个单位的语义：
;;;
;;;   :character   document-gap-next/prev（CM3 的缝隙代数，边界总函数）
;;;   :word        Emacs 风格：forward 到词尾，backward 到词首
;;;   :line        以 line-break 为行界；prev 在行中先回本行行首，已在行首才退一行
;;;   :paragraph   :blank-line（空行分段）或 :block（根层 block），见
;;;                DOCUMENT-PARAGRAPH-MODE
;;;
;;; 边界由 `navigable-next/prev` 返回 NIL 表达，focus-move 再翻译成 :exit/:end；
;;; 这里不 signal 编辑层的 boundary error，两层职责分开。

(cl:in-package #:eikonal.base)

;;; ---------------------------------------------------------------------------
;;; 值 / 能力 / 快照
;;; ---------------------------------------------------------------------------

(defmethod eikonal.focus:navigable-capabilities ((document doc:document))
  '(:character :word :line :paragraph))

(defmethod eikonal.focus:navigable-revision ((document doc:document))
  (doc:document-revision document))

(defmethod eikonal.focus:navigable-focus-mode ((document doc:document))
  :caret)

(defmethod eikonal.focus:navigable-default-position ((document doc:document))
  "第一个可停的 caret 缝隙；空文档是尾隙。"
  (or (document-position-caret-start document)
      (document-position-end document)))

(defmethod eikonal.focus:navigable-item-at ((document doc:document) position)
  (and (ignore-errors (doc:document-position-valid-p document position))
       position))

(defmethod eikonal.focus:position= ((document doc:document) first second)
  (declare (ignore document))
  (and first second (doc:position= first second)))

(defmethod eikonal.focus:navigable-clamp-position ((document doc:document)
                                                   position)
  "合法性检查：越界/失效位置退到文档末尾；空文档退到末尾缝隙。"
  (or (document-position-clamp document position)
      (document-position-end document)
      (document-position-start document)))

(defmethod eikonal.focus:navigable-focus-state ((document doc:document)
                                                position)
  "位置是纯值快照；document revision 变化由 manager 用 clamp 兜底。"
  (declare (ignore document))
  position)

(defmethod eikonal.focus:navigable-restore-focus-state ((document doc:document)
                                                        state)
  (and (ignore-errors (doc:document-position-valid-p document state))
       (values (doc:document-position-canonical document state) state)))

;;; ---------------------------------------------------------------------------
;;; 移动：全部委托 document-motion
;;; ---------------------------------------------------------------------------

(defmethod eikonal.focus:navigable-next ((document doc:document) position
                                         (unit (eql :character)))
  (document-position-character-next document position))

(defmethod eikonal.focus:navigable-prev ((document doc:document) position
                                         (unit (eql :character)))
  (document-position-character-prev document position))

(defmethod eikonal.focus:navigable-next ((document doc:document) position
                                         (unit (eql :word)))
  (document-position-word-next document position))

(defmethod eikonal.focus:navigable-prev ((document doc:document) position
                                         (unit (eql :word)))
  (document-position-word-prev document position))

(defmethod eikonal.focus:navigable-next ((document doc:document) position
                                         (unit (eql :line)))
  (document-position-line-next document position))

(defmethod eikonal.focus:navigable-prev ((document doc:document) position
                                         (unit (eql :line)))
  "行中回本行行首；已在行首才退到上一行行首（与旧 FM2 行为一致）。"
  (let ((gap (document-position-gap document position)))
    (when gap
      (if (document-position-line-start-p document gap)
          (document-position-line-prev document gap)
          (document-position-line-start document gap)))))

(defmethod eikonal.focus:navigable-next ((document doc:document) position
                                         (unit (eql :paragraph)))
  (document-position-paragraph-next document position))

(defmethod eikonal.focus:navigable-prev ((document doc:document) position
                                         (unit (eql :paragraph)))
  (document-position-paragraph-prev document position))

(defmethod eikonal.focus:navigable-describe-focus ((document doc:document))
  (declare (ignore document))
  (values :document "document"))

(defmethod eikonal.focus:navigable-enter ((document doc:document) position)
  "进入 POSITION 所在的子环境；普通位置返回 NIL（没有 child）。

子环境是位置派生的（document-focus-scope）：表格/公式 provider 认领时返回
child navigable 和它的默认落点。"
  (let ((child (document-navigable-at document position
                                      :view-state nil)))
    (unless (eq child document)
      (values child (eikonal.focus:navigable-default-position child)))))
