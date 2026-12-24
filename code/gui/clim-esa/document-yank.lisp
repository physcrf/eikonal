;;; DOCUMENT-YANK --- insert a kill-ring fragment into a document session.
;;;
;;; Split out of DOCUMENT-EDITOR.LISP to keep it under the file-size ratchet.
(cl:in-package #:eikonal.editor.surface)

;;; ---------------------------------------------------------------------------
;;; 上一次 surface yank 的事务
;;; ---------------------------------------------------------------------------
;;;
;;; buffer 的 M-y 记 (行 . 列) 区间；surface 的节点/块位置会随编辑移动，所以这里改记
;;; 「这次 yank 的 document 事务」。yank-pop 把该事务撤销掉，光标自然回到 yank 前，
;;; 再在同一个位置插入 kill ring 的下一条。只在上一条命令确实是 surface yank 时
;;; 才动，且必须仍是当前撤销栈顶，免得把别的编辑撤掉。

(defvar *surface-yank-session* nil
  "上一次 surface yank 所在的 session。")

(defvar *surface-yank-transaction* nil
  "上一次 surface yank 的事务；yank-pop 撤销它。")

(defun clear-surface-yank ()
  "忘掉上一次 surface yank（命令失败、换手段等）。"
  (setf *surface-yank-session* nil
        *surface-yank-transaction* nil)
  (values))

(defun note-surface-yank (session)
  "记下 SESSION 刚完成一次 surface yank。

命令循环会先开事务再跑命令；正常编辑时当前事务就是这次 yank 的事务。直接调用命令
（探针/脚本）时 yank 已经提交，撤销栈顶就是它。两种都记下来，yank-pop 用栈顶比较。"
  (let* ((document (and session (base:session-document session)))
         (transaction (and document
                           (or (doc:current-document-transaction document)
                               (doc:document-top-undo-transaction document)))))
    (setf *surface-yank-session* session
          *surface-yank-transaction* transaction)
    session))

(defun surface-yank-current-p (session)
  "SESSION 的撤销栈顶是不是上一次 surface yank 的事务。"
  (let ((document (and session (base:session-document session))))
    (and document
         *surface-yank-transaction*
         (eq session *surface-yank-session*)
         (eq *surface-yank-transaction*
             (doc:document-top-undo-transaction document)))))

(defun %yank-annotate-buffer (buffer fragment line column)
  "把 FRAGMENT 的注解按插入点（LINE / COLUMN）投影成 BUFFER 的 decoration。

失败只记一行：注解丢了，正文还在；不能为了它把整次粘贴判成失败。
"
  (with-noted-errors ()
    (dolist (annotation (doc:document-fragment-annotations fragment))
      (multiple-value-bind (start-line start-column)
          (base::fragment-position-buffer-location
           fragment (doc:annotation-start annotation)
           line column)
        (multiple-value-bind (end-line end-column)
            (base::fragment-position-buffer-location
             fragment (doc:annotation-end annotation)
             line column)
          (when (or (< start-line end-line)
                    (and (= start-line end-line)
                         (< start-column end-column)))
            (base:add-decoration
             buffer start-line start-column end-line end-column
             (base::fragment-annotation-attributes
              fragment annotation))))))))

(defun %fragment-flat-offset (fragment position)
  "POSITION 在 FRAGMENT 纯文本投影里的字符偏移；越界给 NIL。"
  (let* ((nodes (doc:document-fragment-nodes fragment))
         (index (doc:document-position-index position))
         (offset (doc:document-position-offset position)))
    (when (<= 0 index (length nodes))
      (loop for node in nodes
            for node-index from 0
            sum (length (doc:node-plain-text node)) into total
            when (= node-index index)
              return (+ total offset)
            finally (return (+ total offset))))))

(defun %fragment-text-only-p (fragment)
  (every (lambda (node)
           (member (doc:node-kind node) '(:text :line-break)
                   :test #'eq))
         (doc:document-fragment-nodes fragment)))

(defun %yank-annotate-tree (document fragment result original-position)
  "把 FRAGMENT 的注解平移到 RESULT 指示的插入位置之后。

RESULT 是 SESSION-EDIT 返回的插入后位置；ORIGINAL-POSITION 是插入前的光标。两者
都要，是因为插入可能落在 text-run 内部（拆 run）或 run 末尾（折到下一个节点）：
只看原始顶层下标会把注解贴到整行开头，而只看 RESULT 又不知道插入了几个节点。
"
  (with-noted-errors ()
    (let* ((annotations (doc:document-fragment-annotations fragment))
           (text-length (length (doc:document-fragment-plain-text fragment)))
           (result-path (doc:document-position-path result))
           (result-offset (doc:document-position-offset result)))
      (cond
        ;; 块内编辑：块内写路径把插入的文字并进同一个 run，位置是
        ;; (run 的路径, 插入起点 + 文字长度)，按字符偏移映射。
        ((and (> (length result-path) 1)
              (%fragment-text-only-p fragment)
              (>= result-offset text-length)
              (let ((node (doc:document-node-at-path
                           document result-path)))
                (and node (eq (doc:node-kind node) :text))))
         (let ((base-offset (- result-offset text-length)))
           (dolist (annotation annotations)
             (let ((start (%fragment-flat-offset
                           fragment (doc:annotation-start annotation)))
                   (end (%fragment-flat-offset
                         fragment (doc:annotation-end annotation))))
               (when (and start end (< start end))
                 (doc:document-add-annotation
                  document
                  (doc:make-annotation
                   (doc:make-document-position-path
                    result-path (+ base-offset start))
                   (doc:make-document-position-path
                    result-path (+ base-offset end))
                   (doc:annotation-attributes annotation))))))))
        ;; 顶层：插入的节点从规范插入点的下一格开始；run 内部插在拆出的
        ;; prefix 之后（index + 1），run 末尾已经折成下一个节点（index）。
        ((= (length result-path) 1)
         (let* ((canonical (base::%canonical-document-position
                            document original-position))
                (index (doc:document-position-index canonical))
                (offset (doc:document-position-offset canonical))
                (start-index (if (plusp offset) (1+ index) index)))
           (dolist (annotation annotations)
             (let ((start (doc:annotation-start annotation))
                   (end (doc:annotation-end annotation)))
               (when (and start end)
                 (let ((start (base::%canonical-document-position
                               document
                               (doc:make-document-position
                                (+ start-index
                                   (doc:document-position-index start))
                                (doc:document-position-offset start))))
                       (end (base::%canonical-document-position
                             document
                             (doc:make-document-position
                              (+ start-index
                                 (doc:document-position-index end))
                              (doc:document-position-offset end)))))
                   (when (doc:position< start end)
                     (doc:document-add-annotation
                      document
                      (doc:make-annotation
                       start end
                       (doc:annotation-attributes annotation))))))))))))))

(defun yank-fragment-into-session (session fragment &key position)
  "Insert FRAGMENT at POSITION (default: session caret), preserving node objects
and text attributes.  Falls back to the plain-text projection when the document
rejects the fragment's node shapes (e.g. a block fragment into a text run).
Returns T when the full node sequence went in.

插入与注解属于**同一次事务**：C-_ 一次把正文和样式一起撤掉。两次尝试各自开事务，
`:INSERT-NODES` 被树文档拒绝时先回滚，再退到纯文本；注解投影失败只记一行，不回滚
也不重插（2026-11-16 审查）。"
  (let* ((position (or position
                       (base:view-state-caret
                        (base:session-view-state session))))
         (range (doc:make-document-range position position))
         (nodes (doc:document-fragment-nodes fragment))
         (text (doc:document-fragment-plain-text fragment))
         (document (base:session-document session)))
    ;; 插入与注解在**同一个事务**里：注解是粘贴内容的一部分，C-_ 必须一次把正文和
    ;; 样式一起撤掉。以前注解在 SESSION-EDIT 提交之后才加，事务栈顶成了注解那条，
    ;; 而它没有 session owner，SESSION-UNDO 直接拒绝 —— 粘贴后 C-_ 看起来没反应。
    ;;
    ;; 两次尝试各自开一条事务：:INSERT-NODES 失败（树文档装不下块/对象）时先回滚，
    ;; 再退到纯文本，不能把失败尝试的半截编辑留在外层事务里。
    (labels ((attempt (operation nodes)
               (doc:with-document-transaction (document)
                 (let ((result (base:session-edit session operation
                                                          :range range :nodes nodes)))
                   ;; Buffer backend：注解按 fragment 的行列投影成 decoration；
                   ;; tree backend：注解按 RESULT 的路径/偏移平移（run 内、块内都成立）。
                   (if (eq (base:session-backend session) :buffer)
                       (let ((buffer document))
                         ;; 行列只在投影注解时要用；取不到就只保留正文，不把整次粘贴
                         ;; 判成失败。
                         (multiple-value-bind (line column)
                             (with-noted-errors ()
                               (base:document-position-line-column buffer position))
                           (when line
                             (%yank-annotate-buffer buffer fragment line column))))
                       (%yank-annotate-tree document fragment result position))
                   result))))
      (handler-case
          (progn (attempt :insert-nodes nodes) t)
        (error ()
          (attempt :insert-text text)
          nil)))))

(defun paste-text-at-caret (text)
  "把 TEXT 插到当前编辑面的光标处；surface 优先，其次纯文本 buffer。

只读 surface（对话区/帮助/line view）或没有可编辑目标时返回 NIL，调用方给提示。
C-M-y 用它：以前只走 INSERT-CHARACTERS + CURRENT-BUFFER，Markdown 文档里
CURRENT-BUFFER 是 NIL，命令静默什么都不做（用户 2026-11-17 报「粘不进编辑器」）。
"
  (let ((pane (current-surface-window)))
    (cond
      ((and pane (eikonal.editor.surface:document-surface-session pane))
       (when (eikonal.editor.surface:document-surface-edit-at-caret-p pane)
         (let ((session (eikonal.editor.surface:document-surface-session pane)))
           (yank-fragment-into-session
            session (base::kill-ring-fragment-of text)
            :position (eikonal.editor.surface:document-surface-caret pane))
           (eikonal.editor.surface:document-surface-ensure-caret-visible pane)
           (eikonal.editor.surface:document-surface-refresh pane)
           t)))
      ((current-buffer)
       (insert-characters (current-buffer) (edit:point (current-buffer)) text)
       t)
      (t nil))))
