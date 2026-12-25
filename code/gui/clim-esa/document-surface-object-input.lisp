;;; 行内对象的编辑键入口：插入字符、退格/删除、Enter。
;;;
;;; 三个动作都先问光标处的对象；对象吃掉就按它的来，没吃才走文本编辑。
;;; 文档面与缓冲区两条前端共用同一句规则（见 DOCUMENTATION/EXTENSION-PROTOCOL.MD）。
(cl:in-package #:eikonal.editor.surface)

;; RD8：对象吃掉一次内容编辑后，收尾与普通文本编辑共用同一套
;; ENSURE-CARET-VISIBLE / 局域行带重画 / pending 合并逻辑。定义在
;; DOCUMENT-EDITOR-COMMANDS.LISP（本文件之后加载）。
(declaim (ftype (function (t) t) document-surface-edit-finished))

(defun document-surface-try-inline-object-insert (pane character)
  "光标处的行内对象先吃掉 CHARACTER；吃掉就重画并返回 T。

对象改了内容也就改了尺寸（公式变宽），所以先丢布局缓存再重画。插入、退格、删除、
换行四个动作走同一组 `DOCUMENT-SURFACE-TRY-INLINE-OBJECT-*`：漏一个就是「第二个字符
变成正文」那一类 bug（用户 2026-11-22）。"
  (multiple-value-bind (object node) (document-surface-inline-object-at-caret pane)
    (when (and object node
               (document-surface-object-editable-p pane node)
               (inline-object-insert-character object character))
      (document-surface-invalidate-layout pane :keep-metrics t)
      ;; RD1.0：公式连打和正文一样合并到队列空后的最后一帧。
      (document-surface-edit-finished pane)
      t)))

(defun document-surface-try-inline-object-delete (pane direction)
  "光标处的行内对象先吃掉退格/删除（DIRECTION 为 :BACKWARD / :FORWARD）。

Backspace 还要看光标**前面**紧挨着的对象：公式右侧的光标通常落在下一个节点
的 0 列，`INLINE-OBJECT-AT-CARET` 找不到它；不补这一眼，普通退格就会删掉整个
公式（用户 2026-11-24）。"
  (let ((object nil)
        (node nil)
        (before-p nil))
    (multiple-value-setq (object node)
      (document-surface-inline-object-at-caret pane))
    (when (and (null object) (eq direction :backward))
      (multiple-value-setq (object node)
        (document-surface-inline-object-before-caret pane))
      (setf before-p t))
    (when (and object node
               (document-surface-object-editable-p pane node)
               (inline-object-delete object
                                     (if before-p :backward-enter direction)))
      (document-surface-invalidate-layout pane :keep-metrics t)
      (document-surface-edit-finished pane)
      t)))

(defun document-surface-try-inline-object-newline (pane)
  "光标处的行内对象先处理 Enter；吃掉时由对象收尾并把文档光标交到自己后面。
默认可编辑对象什么都不做，换行仍在光标处插入（用户 2026-11-22）。"
  (multiple-value-bind (object node) (document-surface-inline-object-at-caret pane)
    (when (and object node
               (document-surface-object-editable-p pane node)
               (inline-object-newline object))
      t)))


(defun document-surface-try-inline-object-delete-object (pane)
  "C-Backspace / M-Backspace：把光标处（或紧挨在光标前面）的行内对象整个删掉。

对象自己处理（公式走 `INLINE-OBJECT-DELETE ... :OBJECT`，一次会话撤销、整节点
删除；用户 2026-12-25）。对象没吃就给 NIL，落回文档的删词。"
  (multiple-value-bind (object node) (document-surface-inline-object-at-caret pane)
    (unless object
      (multiple-value-bind (previous-object previous-node)
          (document-surface-inline-object-before-caret pane)
        (setf object previous-object node previous-node)))
    (when (and object node
               (document-surface-object-editable-p pane node)
               (inline-object-delete object :object))
      (document-surface-invalidate-layout pane :keep-metrics t)
      (document-surface-edit-finished pane)
      t)))


(defun document-surface-try-inline-object-kill (pane)
  "光标处的行内对象先吃掉 C-k；吃掉就重画并返回 T（CM2.2）。

公式把 C-k 解释成“清空当前格内容、保留槽与结构焦点”，与 C-c C-k 的“删掉这一格”
分开。对象没吃才落回文档的视觉行 kill。
"
  (multiple-value-bind (object node) (document-surface-inline-object-at-caret pane)
    ;; 公式编辑时文档光标停在公式**右侧**（2:0），结构焦点在公式内部；只查
    ;; AT-CARET 找不到它。Backspace 协议同样补看“光标前紧挨着的对象”，但 C-k
    ;; 只在对象确实画着自己的 caret（正在结构编辑）时才吃，避免把光标左边的
    ;; 普通公式清掉。
    (let ((from-before nil))
      (when (null object)
        (multiple-value-setq (object node)
          (document-surface-inline-object-before-caret pane))
        (setf from-before t))
      (when (and object node
                 (document-surface-object-editable-p pane node)
                 ;; 光标在对象右侧时，只有对象正在结构编辑才吃 C-k。
                 (or (not from-before)
                     (inline-object-caret-p object pane))
                 (inline-object-kill object))
        (document-surface-invalidate-layout pane :keep-metrics t)
        (document-surface-edit-finished pane)
        t))))

(defun document-surface-try-inline-object-paragraph (pane direction)
  "光标处的行内对象先回答段落移动（CM2.2）；吃掉返回 T。

公式在这里**退出结构编辑并返回 NIL**：段落是文档单位，公式不自己按格跳；先退出
才不会出现“文档光标走了、公式焦点还藏着”。"
  (multiple-value-bind (object node) (document-surface-inline-object-at-caret pane)
    (when (null object)
      (multiple-value-setq (object node)
        (document-surface-inline-object-before-caret pane)))
    (when (and object node
               (document-surface-object-editable-p pane node))
      ;; 公式退出时会先清掉自己的结构光标；对象画过自己的 caret 就要重画这一块，
      ;; 否则最后一个结构光标会留到下一次整块刷新。
      (let ((owned (inline-object-caret-p object pane)))
        (prog1 (inline-object-paragraph object direction)
          (when owned
            (document-surface-request-refresh pane)))))))
