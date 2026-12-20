;;; document session 的 parse/serialize/undo/redo（GB1：从 SESSION-EDIT 拆出）。
(cl:in-package #:eikonal.base)

(defgeneric session-parse (session source)
  (:documentation "用 SESSION 的 mode 把 SOURCE 解析成 document。"))

(defmethod session-parse ((session document-session) source)
  (mode-parse-document (session-mode session) source))

(defgeneric session-serialize (session)
  (:documentation "把 SESSION 的 document 按 mode 序列化。"))

(defmethod session-serialize ((session document-session))
  (mode-serialize-document (session-mode session) (session-document session)))

(defun %clamp-session-view-state (session)
  "编辑历史变了之后把光标夹回 document 内，并清掉可能失效的选区。"
  (let* ((document (session-document session))
         (count (doc:document-node-count document))
         (state (session-view-state session))
         (caret (view-state-caret state))
         (index (min (max 0 (doc:document-position-index caret)) count))
         (offset (doc:document-position-offset caret)))
    (let ((caret
            (if (< index count)
                (let ((node (doc:document-node-at document index)))
                  (if (typep node 'doc:text-run)
                      (doc:make-document-position
                       index (min offset (length (doc:node-text node))))
                      (doc:make-document-position index 0)))
                (doc:make-document-position count 0))))
      (%session-note-caret session caret)
      (setf (view-state-selection state) nil))
    session))

(defgeneric session-undo (session)
  (:documentation "撤销 SESSION 最近一次 document 事务；没有历史时返回 NIL。"))

(defgeneric session-redo (session)
  (:documentation "重做 SESSION 最近撤销的 document 事务；没有历史时返回 NIL。"))

(defmethod session-undo ((session document-session))
  (let* ((document (session-document session))
         (transaction (%document-top-undo-transaction document)))
    ;; 只有全局栈顶那条事务属于本 session 时才撤销；别的窗格又改过就先不动，
    ;; 免得把别人的编辑一起撤掉。合并过的连续打字保留最早那条事务，OWNER 不变。
    (when (%session-owns-transaction-p session transaction)
      (let ((undone (doc:document-undo document)))
        (when undone
          (let ((caret (doc:document-transaction-caret-before transaction)))
            (if caret
                (let ((state (session-view-state session)))
                  (setf (view-state-selection state) nil)
                  (%session-note-caret session caret))
                (%clamp-session-view-state session))))
        ; swallow-ok: session-undo 后的其他 session caret clamp 是 post-commit UI 修正
        (ignore-errors
          (map-document-sessions document session))
        undone))))

(defmethod session-redo ((session document-session))
  ;; 只读时允许撤销（回退不是新写），但不允许重做 —— 那会把内容重新写进只读页。
  (when (page-read-only-p session)
    (return-from session-redo nil))
  (let* ((document (session-document session))
         (transaction (%document-top-redo-transaction document)))
    (when (%session-owns-transaction-p session transaction)
      (let ((redone (doc:document-redo document)))
        (when redone
          (let ((caret (doc:document-transaction-caret-after transaction)))
            (if caret
                (let ((state (session-view-state session)))
                  (setf (view-state-selection state) nil)
                  (%session-note-caret session caret))
                (%clamp-session-view-state session))))
        ; swallow-ok: session-redo 后的其他 session caret clamp 是 post-commit UI 修正
        (ignore-errors
          (map-document-sessions document session))
        redone))))
