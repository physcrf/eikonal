;;;; footnote.lisp --- DE1.3 行内脚注对象。
;;;;
;;;; 脚注是文档级增量元素：正文里是一个行内对象，注文是它自己的文档子树。
;;;; 注文按普通文档节点保存/读入/导出，但脚注本身不保存编号：编号由文档顺序
;;;; 在排版/导出前派生到运行时槽里（DE2.6 的 :footnote-marker 槽会接这组默认值）。
;;;;
;;;; 目前页面里它是核心操作符 `(footnote (document ...))`；页面依赖收集会把
;;;; 注文里的公式/图片等 provider 一并写进 preamble。注文内不允许再嵌脚注。
(in-package #:eikonal.eikon)

;;; ---------------------------------------------------------------------------
;;; 对象与运行时显示
;;; ---------------------------------------------------------------------------

(defparameter *footnote-marker-scale* 0.65
  "脚注上标相对正文字号的缩放。")

(defparameter *footnote-marker-rise* 0.35
  "脚注上标相对正文基线的抬升（按正文字号的比例）。")

(defclass footnote-object ()
  ((%body :initarg :body :reader footnote-body
          :documentation "脚注正文：一个普通文档（可含段落、列表、行内对象）。")
   (%number :initform nil :accessor footnote-number
            :documentation "运行时派生编号；不保存，排版/导出前由文档顺序重算。")
   (%reference-marker :initform nil :accessor footnote-reference-marker
                      :documentation "运行时 :footnote-marker（reference 模式）。")
   (%text-marker :initform nil :accessor footnote-text-marker
                 :documentation "运行时 :footnote-marker（text 模式）。")
   (%display-runs :initform nil :accessor footnote-cached-display-runs
                  :documentation "最近一次排版解析出的 reference marker runs。"))
  (:documentation
   "A footnote reference with its own content document.  The number is derived
from document order and is never serialized."))

(defun footnote-object-p (object)
  "True when OBJECT is a footnote object."
  (typep object 'footnote-object))

(defun %footnote-body-document (body)
  (etypecase body
    (eikonal.document:document
     ;; 脚注正文要作为 object-edit 的独立 tree document 编辑，故统一成 EIKON-DOCUMENT。
     (if (typep body 'eikon-document)
         body
         (make-eikon-document
          :nodes (coerce (eikonal.document:document-nodes body) 'list)
          :annotations (eikonal.document:document-annotations body))))
    (list (make-eikon-document :nodes body))))

(defun %footnote-body-contains-footnote-p (body)
  (some (lambda (object)
          (typep object 'footnote-object))
        (eikonal.document:document-objects body)))

(defun make-footnote (&key body)
  "Build a footnote object around BODY (a document or node list).

The body must not contain another footnote: footnotes are intentionally flat."
  (let ((body (%footnote-body-document body)))
    (when (%footnote-body-contains-footnote-p body)
      (error "脚注正文里不能再嵌脚注。"))
    (make-instance 'footnote-object :body body)))

(defun footnote (body-page)
  "Page operator: build a footnote from BODY-PAGE, an eikonal.page:document.

The page form is `(footnote (document ...))`; the inner document is a normal
page body, whose nodes become the footnote body document.  Nested footnotes
are rejected just as in MAKE-FOOTNOTE."
  (unless (typep body-page 'eikonal.page:document)
    (error "footnote 的正文必须是页面文档，得到 ~s。" (type-of body-page)))
  (let* ((nodes (eikon-figure-objects-as-blocks
                 (eikonal.base:document-nodes-from-page-elements
                  (eikonal.page:document-elements body-page))))
         (body (eikonal.document:make-simple-document :nodes nodes)))
    (make-footnote :body body)))

;;; ---------------------------------------------------------------------------
;;; 编号与显示文本
;;; ---------------------------------------------------------------------------

(defun %footnote-inline-string (value)
  "Flatten an inline display value for string-typed marker consumers."
  (cond
    ((stringp value) value)
    ((typep value 'eikonal.document:node)
     (eikonal.document:node-plain-text value))
    ((listp value)
     (with-output-to-string (stream)
       (dolist (item value)
         (write-string (%footnote-inline-string item) stream))))
    ((null value) "")
    (t (format nil "~a" value))))

(defun %footnote-marker-render-text (object)
  (let ((marker (footnote-reference-marker object)))
    (cond
      (marker (%footnote-inline-string marker))
      ((integerp (footnote-number object))
       (format nil "~d" (footnote-number object)))
      (t "?"))))

(defun footnote-marker-text (object)
  "The accessible marker text; defaults to `[n]` for the text face."
  (let ((marker (footnote-text-marker object)))
    (if marker
        (%footnote-inline-string marker)
        (format nil "[~a]" (%footnote-marker-render-text object)))))

(defun %footnote-inline-pieces (value)
  (labels ((piece (item)
             (cond
               ((stringp item) (list (list item nil)))
               ((typep item 'eikonal.document:node)
                (case (eikonal.document:node-kind item)
                  (:text (list (list (eikonal.document:node-text item)
                                     (eikonal.document:node-attributes item))))
                  (:line-break (list (list " " nil)))
                  (t (list (list (eikonal.document:node-rendered-text item)
                                 nil)))))
               ((listp item)
                (loop for sub in item append (piece sub)))
               (t nil))))
    (piece value)))

(defun %footnote-script-ratio (attributes)
  (if (member (getf attributes :script) '(:super :sub))
      eikonal.typesetting.clim:+script-size-ratio+
      1.0))

(defun %footnote-style-size (style &optional (fallback 10))
  ; swallow-ok: 脚注显示字号探测回落默认
  (let ((size (and style (ignore-errors (eikonal.clim:text-style-size style)))))
    (if (numberp size) size fallback)))

(defun %footnote-run-style (base attributes &optional (size nil))
  (let* ((base-family (eikonal.clim:text-style-family base))
         (family (if (getf attributes :code) :fix base-family))
         (bold (getf attributes :bold))
         (italic (getf attributes :italic))
         (face (cond
                 ((and bold italic) :bold-italic)
                 (bold :bold)
                 (italic :italic)
                 (t (eikonal.clim:text-style-face base))))
         (size (or size (%footnote-style-size base 10))))
    ; swallow-ok: 脚注 text-style 构造回落基础样式
    (or (ignore-errors
         (eikonal.clim:make-text-style family face size))
        base)))

(defun %footnote-display-runs (value metrics &optional base-style)
  (let ((runs
          (loop for (text attributes) in (%footnote-inline-pieces value)
                when (and text (plusp (length text)))
                  collect (let ((style (and base-style
                                            ; swallow-ok: 脚注显示 runs 的样式/度量回落
                                            (ignore-errors
                                              (%footnote-run-style
                                               base-style attributes)))))
                            (list text attributes
                                  (or (and metrics
                                           (nth-value
                                            0
                                            (eikonal.typesetting:measure-run
                                             metrics style text)))
                                      (length text)))))))
    runs))

(defun eikon-update-footnotes (document)
  "Assign runtime footnote numbers in document order; return the objects.

This only refreshes runtime display data (the NUMBER slot and the body
document's inherited style), not the document tree; saving and undo never see
these values."
  (let ((number 0)
        (objects '())
        (style (eikon-document-style document))
        (style-name (eikon-document-style-name document))
        (style-missing-p (eikon-document-style-missing-p document)))
    (dolist (object (eikonal.document:document-objects
                     document :type 'footnote-object))
      (setf (footnote-number object) (incf number))
      (when (fboundp 'eikon-footnote-marker-value)
        (setf (footnote-reference-marker object)
              (eikon-footnote-marker-value document object :reference)
              (footnote-text-marker object)
              (eikon-footnote-marker-value document object :text)
              (footnote-cached-display-runs object) nil))
      (let ((body (footnote-body object)))
        (when (typep body 'eikon-document)
          ;; 注文正文不单独存 style；它跟随主文档，编辑/排注文区时同一套版式。
          (setf (eikon-document-style body) style
                (eikon-document-style-name body) style-name
                (eikon-document-style-missing-p body) style-missing-p
                (eikon-document-display-host body) document)))
      (push object objects))
    (nreverse objects)))

(defmethod eikonal.document:document-prepare-display ((document eikon-document))
  "Refresh derived footnote numbers before layout/export."
  (eikon-update-footnotes document)
  nil)

(defun %footnote-inline-nodes (value)
  (cond
    ((stringp value) (list (eikonal.document:make-text-run value)))
    ((typep value 'eikonal.document:node) (list value))
    ((listp value)
     (loop for item in value
           append (%footnote-inline-nodes item)))
    (t nil)))

(defun eikon-endnote-area-document (document footnotes)
  "Build the read-only endnote-area projection for FOOTNOTES.

The result is a fresh document that shares the author body nodes; it is only
painted by the continuous view and never saved or inserted into DOCUMENT."
  (let ((nodes (list (eikonal.document:make-block :rule nil))))
    (dolist (footnote footnotes)
      (push (eikonal.document:make-block
             :footnote-entry
             (append
              (let ((marker (or (footnote-text-marker footnote)
                                (format nil "[~a]"
                                        (%footnote-marker-render-text
                                         footnote)))))
                (%footnote-inline-nodes marker))
              (list (eikonal.document:make-text-run " "))
              (coerce (eikonal.document:document-nodes
                       (footnote-body footnote))
                      'list)))
            nodes))
    (let ((derived (make-eikon-document
                    :nodes (nreverse nodes)
                    :style (eikon-document-style document)
                    :style-name (eikon-document-style-name document)
                    :style-missing-p (eikon-document-style-missing-p document))))
      (setf (eikon-document-display-host derived) document)
      derived)))

(defmethod eikonal.document:document-display-endnotes ((document eikon-document))
  "The generic continuous view's derived endnote area, or NIL without footnotes."
  (let ((footnotes (eikon-update-footnotes document)))
    (when footnotes
      (eikon-endnote-area-document document footnotes))))


;;; ---------------------------------------------------------------------------
;;; 主文档 + 脚注正文的对象/索引遍历辅助
;;; ---------------------------------------------------------------------------

(defun eikon-footnote-body-objects (document &key type test)
  "Objects inside all footnote bodies of DOCUMENT, in footnote order.

Footnote nesting is forbidden, so this is one level.  TYPE/TEST are passed to
DOCUMENT-OBJECTS."
  (loop for footnote in (eikonal.document:document-objects
                         document :type 'footnote-object)
        append (eikonal.document:document-objects
                (footnote-body footnote) :type type :test test)))

(defun eikon-all-document-objects (document &key type test)
  "DOCUMENT's objects plus the objects inside its footnote bodies."
  (append (eikonal.document:document-objects document :type type :test test)
          (eikon-footnote-body-objects document :type type :test test)))

;;; ---------------------------------------------------------------------------
;;; object-edit：在独立 tree session 里编辑注文正文
;;; ---------------------------------------------------------------------------
;;;
;;; 注文正文是脚注对象持有的 EIKON-DOCUMENT。object-edit 把它装进一个临时的
;;; :tree session，装到主 surface 上（主 session 留在状态里），退出时把整段正文
;;; 编辑记成主文档的一条 object-edit。正文内部的逐条 undo/redo 仍由这个临时
;;; session 自己的 document 事务负责；退出后用主文档 undo 撤销整段 object-edit
;;; 时，闭包逐条调用正文 document 的 undo/redo，所以公式等对象的原地编辑也能
;;; 一并回退。主文档的下一次保存由此已经包含正文改动。

(defstruct footnote-edit-state
  main-session main-document body-session body-document footnote
  entry-undo-depth frame old-pretty-name)

(defvar *footnote-edit-states* (make-hash-table :test #'eq)
  "body-session -> footnote-edit-state.")
(defvar *footnote-edit-states-by-main* (make-hash-table :test #'eq)
  "main-session -> footnote-edit-state.")

(defun eikon-in-footnote-body-edit-p ()
  "当前 surface 是否正在编辑某条脚注的正文。"
  ; swallow-ok: 脚注编辑会话/caret/页面切换探测回落；正文事务仍走主文档
  (not (null (gethash (ignore-errors (api:current-document-session))
                      *footnote-edit-states*))))

(defun %eikon-frame-pretty-name (frame)
  ; swallow-ok: frame 标题探测是可选 UI 元数据
  (ignore-errors (eikonal.clim:frame-pretty-name frame)))

(defun %eikon-set-frame-pretty-name (frame name)
  (when name
    ; swallow-ok: frame 标题设置是可选 UI 元数据
    (ignore-errors (setf (eikonal.clim:frame-pretty-name frame) name))))

(defun %eikon-record-footnote-body-edit
    (main-session main-document body-document active)
  "Record ACTIVE body undo steps as one main-document object edit.

The main-document undo closure calls the body document's own undo/redo, so
in-place object edits (formula/link edits inside the note) stay linked to the
body's history."
  ; swallow-ok: 脚注编辑会话/caret/页面切换探测回落；正文事务仍走主文档
  (let ((caret (ignore-errors
                 (base:view-state-caret
                  (api:session-view-state main-session)))))
    (eikonal.document:with-document-transaction (main-document)
      (let ((transaction
              (eikonal.document:current-document-transaction main-document)))
        (when transaction
          (setf (eikonal.document:document-transaction-owner transaction)
                main-session)
          (when caret
            (setf (eikonal.document:document-transaction-caret-before transaction)
                  caret
                  (eikonal.document:document-transaction-caret-after transaction)
                  caret)))
        (eikonal.document:note-document-object-edit
         main-document
         (lambda ()
           (loop repeat active
                 do (unless (eikonal.document:document-undo body-document)
                      (error "脚注正文撤销栈不匹配：需要 ~d 条，实际提前耗尽。" active))))
         (lambda ()
           (loop repeat active
                 do (unless (eikonal.document:document-redo body-document)
                      (error "脚注正文重做栈不匹配：需要 ~d 条，实际提前耗尽。" active))))
         :key nil :node-index nil)))))

(defun eikon-enter-footnote-body-edit (footnote)
  "Enter object-edit for FOOTNOTE's body document; return true on entry.

The current document stays alive in the main session; only the main surface's
session changes.  Exiting restores that session and records the body edit as a
main-document object edit."
  ; swallow-ok: 脚注编辑会话/caret/页面切换探测回落；正文事务仍走主文档
  (let* ((main-session (ignore-errors (api:current-document-session)))
         (frame eikonal.clim:*application-frame*))
    (cond
      ((null main-session)
       (mini:display-message "当前窗口不是 document surface，无法编辑脚注正文。")
       nil)
      ((gethash main-session *footnote-edit-states-by-main*)
       (mini:display-message "已有一个脚注正文编辑会话；先用 C-c C-] 退出。")
       nil)
      ((null frame)
       (mini:display-message "当前没有可用的编辑窗口。")
       nil)
      (t
       (let* ((main-document (api:session-document main-session))
              (body (footnote-body footnote)))
         (unless (typep main-document 'eikon-document)
           (mini:display-message "当前文档不是 eikonal 文档，无法进入脚注正文编辑。")
           (return-from eikon-enter-footnote-body-edit nil))
         (unless (typep body 'eikon-document)
           (mini:display-message "脚注正文不是可编辑的 eikon 文档。")
           (return-from eikon-enter-footnote-body-edit nil))
         (eikon-update-footnotes main-document)
         (let* ((read-only (or (api:session-read-only-p main-session)
                               (base:tree-document-read-only-p main-document)))
                (mode (or (api:session-mode main-session)
                          (api:find-mode "eikon-mode")))
                (body-session (api:make-document-session
                               body
                               :mode mode
                               :backend :tree
                               :read-only read-only))
                (old-name (%eikon-frame-pretty-name frame)))
           (base:session-set-caret
            body-session (eikonal.document:make-document-position 0 0))
           (api:show-session-in-main-surface frame body-session)
           ; swallow-ok: 脚注编辑会话/caret/页面切换探测回落；正文事务仍走主文档
           (unless (eq (ignore-errors (api:current-document-session))
                       body-session)
             (mini:display-message "切换到脚注正文编辑失败。")
             ; swallow-ok: 脚注编辑会话/caret/页面切换探测回落；正文事务仍走主文档
             (ignore-errors (api:show-session-in-main-surface frame main-session))
             (return-from eikon-enter-footnote-body-edit nil))
           (let ((state (make-footnote-edit-state
                         :main-session main-session
                         :main-document main-document
                         :body-session body-session
                         :body-document body
                         :footnote footnote
                         :entry-undo-depth
                         (eikonal.document:document-undo-depth body)
                         :frame frame
                         :old-pretty-name old-name)))
             (setf (gethash body-session *footnote-edit-states*) state
                   (gethash main-session *footnote-edit-states-by-main*) state))
           (%eikon-set-frame-pretty-name frame "脚注正文编辑")
           (api:refresh-current-pane frame)
           (mini:display-message
            "脚注正文编辑：正文随主文档保存；C-c C-] 退出。")
           t))))))

(defun eikon-exit-footnote-body-edit ()
  "Leave a footnote-body object-edit session and restore the main session."
  ; swallow-ok: 脚注编辑会话/caret/页面切换探测回落；正文事务仍走主文档
  (let* ((session (ignore-errors (api:current-document-session)))
         (state (and session (gethash session *footnote-edit-states*))))
    (unless state
      (mini:display-message "当前不在脚注正文编辑中。")
      (return-from eikon-exit-footnote-body-edit nil))
    (let* ((main-session (footnote-edit-state-main-session state))
           (main-document (footnote-edit-state-main-document state))
           (body-document (footnote-edit-state-body-document state))
           (active (max 0 (- (eikonal.document:document-undo-depth body-document)
                             (footnote-edit-state-entry-undo-depth state)))))
      (when (and (plusp active)
                 (not (api:session-read-only-p main-session)))
        (%eikon-record-footnote-body-edit
         main-session main-document body-document active))
      (remhash session *footnote-edit-states*)
      (remhash main-session *footnote-edit-states-by-main*)
      (let ((frame (footnote-edit-state-frame state))
            (old-name (footnote-edit-state-old-pretty-name state)))
        (api:show-session-in-main-surface frame main-session)
        (%eikon-set-frame-pretty-name frame old-name)
        (api:refresh-current-pane frame))
      (mini:display-message "已退出脚注正文编辑。")
      t)))

(defmethod eikonal.document:edit-document-object ((object footnote-object))
  "脚注：进入正文子树的 object-edit（主文档撤销里记成整段正文编辑）。"
  (eikon-enter-footnote-body-edit object)
  t)

;;; ---------------------------------------------------------------------------
;;; 文档对象协议
;;; ---------------------------------------------------------------------------

(defmethod api:document-object-kind ((object footnote-object))
  (declare (ignore object))
  :footnote)

(defmethod api:document-object-plain-text ((object footnote-object))
  "脚注正文的文字（内容侧）；显示侧用上标编号。"
  (eikonal.document:document-plain-text (footnote-body object)))

(defmethod api:document-object-display-text ((object footnote-object))
  "标号只在引用点显示；正文由注文区/导出呈现。"
  (footnote-marker-text object))

(defmethod api:inline-object-p ((object footnote-object))
  (declare (ignore object))
  t)

(defmethod api:inline-object-metrics ((object footnote-object) stream)
  (let* ((render (%footnote-marker-render-text object))
         (style (eikonal.clim:medium-text-style stream))
         (size (%footnote-style-size style 10))
         (scale *footnote-marker-scale*))
    ; swallow-ok: 脚注内联对象度量回落默认值
    (values (or (ignore-errors
                 (* scale (eikonal.clim:stream-string-width stream render)))
                (* scale size (length render) 0.5))
            (* size 0.75)
            (* size 0.25))))

(defmethod api:inline-object-typeset-box ((object footnote-object)
                                          &key stream width document numbering
                                            metrics)
  (declare (ignore width document numbering))
  (let* ((base-style (and stream
                          ; swallow-ok: 脚注内联对象排版样式探测回落
                          (ignore-errors
                            (eikonal.clim:medium-text-style stream))))
         (render (%footnote-marker-render-text object))
         (marker (footnote-reference-marker object))
         (scale *footnote-marker-scale*)
         (runs (or (and marker
                        (%footnote-display-runs marker metrics base-style))
                   (%footnote-display-runs render metrics base-style)))
         (measured (and metrics
                        (nth-value 0 (eikonal.typesetting:measure-run
                                      metrics nil render)))))
    (setf (footnote-cached-display-runs object) runs)
    (eikonal.typesetting:make-hbox
     :width (max 0.0 (* scale (if runs
                                  (reduce #'+
                                          runs
                                          :key (lambda (run)
                                                 (* (third run)
                                                    (%footnote-script-ratio
                                                     (second run))))
                                          :initial-value 0.0)
                                  (or measured (length render)))))
     :height (if metrics
                 (nth-value 1 (eikonal.typesetting:measure-run metrics nil render))
                 10.0)
     :depth (if metrics
                (nth-value 2 (eikonal.typesetting:measure-run metrics nil render))
                2.0))))

(defmethod eikonal.typesetting.clim:inline-object-caret-cover-p ((object footnote-object))
  "脚注标记本身是文字：光标格盖住整个上标数字。"
  (declare (ignore object))
  t)

(defmethod eikonal.typesetting.clim:inline-object-caret-extent ((object footnote-object)
                                                                ascent descent &key style)
  "光标块贴住上标数字，而不是整行高。"
  (let* ((base-size (let ((fallback (max 6 (round ascent))))
                      (if style
                          (%footnote-style-size style fallback)
                          fallback)))
         (small-size (max 6 (round (* base-size *footnote-marker-scale*))))
         (k (/ small-size base-size))
         (rise (* *footnote-marker-rise* base-size)))
    (values rise (* ascent k) (* descent k))))

(defmethod api:draw-inline-object ((object footnote-object) stream x y ascent)
  "Draw the footnote marker as a superscript at the reference point."
  (declare (ignore ascent))
  (let* ((render (%footnote-marker-render-text object))
         (style (eikonal.clim:medium-text-style stream))
         (size (%footnote-style-size style 10))
         ; swallow-ok: 脚注内联对象绘制样式回落
         (small (or (ignore-errors
                     (eikonal.clim:make-text-style
                      (eikonal.clim:text-style-family style)
                      (eikonal.clim:text-style-face style)
                      (max 6 (round (* size *footnote-marker-scale*)))))
                    style))
         (runs (footnote-cached-display-runs object))
         (ink (or eikonal.typesetting.clim:*inline-object-ink*
                  eikonal.clim:+black+))
         (draw-y (- y (* *footnote-marker-rise* size)))
         (style-size (%footnote-style-size small 10)))
    (if runs
        (eikonal.clim:with-drawing-options (stream :ink ink)
          (let ((cursor x))
            (dolist (run runs)
              (destructuring-bind (text attributes width) run
                (when (plusp (length text))
                  (let* ((script (getf attributes :script))
                         (run-size (if (member script '(:super :sub))
                                       (max 6 (round
                                               (* style-size
                                                  eikonal.typesetting.clim:+script-size-ratio+)))
                                       style-size))
                         (run-y (cond
                                  ((eq script :super)
                                   (- draw-y (* eikonal.typesetting.clim:+script-super-rise+
                                               style-size)))
                                  ((eq script :sub)
                                   (+ draw-y (* eikonal.typesetting.clim:+script-sub-rise+
                                               style-size)))
                                  (t draw-y)))
                         (advance (* width *footnote-marker-scale*
                                     (%footnote-script-ratio attributes))))
                    (eikonal.clim:with-drawing-options
                        (stream :text-style
                                (%footnote-run-style small attributes run-size))
                      (eikonal.clim:draw-text* stream text cursor run-y)
                      (when (getf attributes :strikethrough)
                        (let ((strike-y (- run-y (* style-size 0.3))))
                          (eikonal.clim:draw-line*
                           stream cursor strike-y
                           (+ cursor advance) strike-y))))
                    (incf cursor advance))))))
        (eikonal.clim:with-drawing-options
            (stream :text-style small :ink ink)
          (eikonal.clim:draw-text* stream render x draw-y))))))

;;; ---------------------------------------------------------------------------
;;; 页面序列化
;;; ---------------------------------------------------------------------------

(defmethod make-load-form ((object footnote-object) &optional environment)
  (declare (ignore environment))
  `(,(find-symbol "FOOTNOTE" "EIKONAL.EIKON")
    ,(eikonal.page:document-form
      (eikonal.base:document-page-elements (footnote-body object)))))

;;; ---------------------------------------------------------------------------
;;; 注册
;;; ---------------------------------------------------------------------------

(eval-when (:load-toplevel :execute)
  ;; 脚注是核心文档元素：页面操作符归 :core，不把 eikonal.eikon 写进
  ;; :requires；注文里的公式/图片等 provider 仍由 page-form-providers 收集。
  (eikonal.page:define-page-operator 'footnote :provider :core
                                      :documentation "造一个行内脚注对象。")
  (api:register-document-object-kind :footnote
                                     :package "eikonal.eikon"
                                     :capability :inline.object
                                     :documentation "带正文子树的脚注引用。"))
