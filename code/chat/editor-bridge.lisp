;;; 编辑器桥：界面层填的缓冲区查询/写入口。
;;; 后端与回合见 BACKEND.LISP / TURN.LISP。
(cl:in-package #:eikonal.chat)

;;; ---------------------------------------------------------------------------
;;; 编辑器桥（谁在编辑什么）
;;; ---------------------------------------------------------------------------
;;;
;;; 聊天层不认识缓冲区，也不该认识 CLIM。但模型需要看见**还没落盘**的缓冲区：
;;; dsh 的文件工具读的是磁盘，改了没保存的正文它一个字都看不到。这里放一个极小的
;;; 桥：界面层在启动时填三个函数，后端（eikonal.chat.harness）把它注册成只读工具。
;;;
;;; 只有**读**与一个受控的**写**。写缓冲区要走编辑器自己的 undo/装饰/重画，不在这里
;;; 承诺；模型要改，走 EDITOR-EDIT（一次调用一个 document 事务、带 revision 校验），
;;; 盘上的文件仍用文件工具，编辑器在保存前会提示外部改动（见 FILES.LISP）。

(defstruct (editor-bridge
             (:constructor make-editor-bridge
                 (&key list-buffers read-buffer current-buffer current-page
                       replace-text edit query)))
  "界面层填的函数；见 EDITOR-BUFFERS / EDITOR-BUFFER / EDITOR-EDIT.

EDIT 是写入口：参数 (DESIGNATOR EXPECT-REVISION OPS)，返回结果 plist；它必须在
frame 线程上做（undo、装饰、重画），界面层自己负责把调用送过去并等完成，聊天层
只转交。REPLACE-TEXT 是旧入口的兼容包装，内部也走 EDIT。

CURRENT-PAGE 回答当前**编辑页**（缓冲区或 `.md`/`.eikon` 的 tree document）：
(:NAME :PATH :KIND :FORMAT :MODIFIED)。它的存在是因为 EDITOR-BUFFERS 只列缓冲区，
tree 页面在列表里看不见；模型需要知道「现在编辑的是哪个页面」，不能只靠缓冲区列表
（2026-11-21）。
"
  (list-buffers nil)
  (read-buffer nil)
  (current-buffer nil)
  (current-page nil)
  (replace-text nil)
  (edit nil)
  (query nil))

(defvar *editor-bridge* nil
  "当前的编辑器桥（最后一个窗口填的）；没有窗口就是 NIL。")

(defvar *editor-bridge-selector* nil
  "一个 (SESSION) → BRIDGE 的函数；界面层用它把回合映射回它所在的 frame。

多窗口时 `*EDITOR-BRIDGE*' 只能是「最后那个」，而工具属于某条会话；选择器让
EDITOR-BUFFERS / EDITOR-READ 等按会话找到正确的窗口。NIL 或返回 NIL 时退回
`*EDITOR-BRIDGE*'。")

(defun editor-bridge-active-p ()
  "有没有界面提供编辑器桥。"
  (not (null *editor-bridge*)))

(defun editor-bridge-for-session (session)
  "SESSION 该用哪个编辑器桥：选择器优先，没有就退回当前桥。"
  (or (and *editor-bridge-selector* session
           (funcall *editor-bridge-selector* session))
      *editor-bridge*))

(defun editor-buffers (&optional session)
  "所有打开的缓冲区，每项是 `(:NAME … :PATH … :MODIFIED … :FORMAT … :CURRENT …)`。

没有界面时给 NIL；给了 SESSION 就按它选窗口（多 frame）。

列表为空但 CURRENT-BUFFER 有值时补上当前页：启动时的 *scratch* 曾经不在
frame-buffer-order 里，列表因此是 NIL，聊天 surface 误报“没有编辑器桥”。
"
  (let* ((bridge (editor-bridge-for-session session))
         (buffers (and bridge (editor-bridge-list-buffers bridge)
                       (funcall (editor-bridge-list-buffers bridge)))))
    (or buffers
        (let ((current (and bridge (editor-bridge-current-buffer bridge)
                            (funcall (editor-bridge-current-buffer bridge)))))
          (and current (list current))))))

(defun editor-buffer (designator &optional session)
  "按名字或路径取一个打开的缓冲区，返回 `(:NAME … :PATH … :TEXT … :MODIFIED …)`。

DESIGNATOR 先按缓冲区名精确匹配，再按文件路径（namestring 相等）匹配；找不到给 NIL。
TEXT 是给模型看的正文：纯文本是原文，带对象的缓冲区是 DOCUMENT-FORM（见 GUI 的
BUFFER-AI-TEXT）。
"
  (let ((bridge (editor-bridge-for-session session)))
    (and bridge (editor-bridge-read-buffer bridge)
         (funcall (editor-bridge-read-buffer bridge) designator))))

(defun editor-current-buffer (&optional session)
  "当前编辑区那块缓冲区；没有给 NIL。"
  (let ((bridge (editor-bridge-for-session session)))
    (and bridge (editor-bridge-current-buffer bridge)
         (funcall (editor-bridge-current-buffer bridge)))))

(defun editor-current-page (&optional session)
  "当前编辑页的描述（缓冲区或 tree document）；没有界面时给 NIL。

返回 `(:NAME :PATH :KIND :FORMAT :MODIFIED)`。KIND 是 `:BUFFER` 或 `:DOCUMENT`；
`EDITOR-BUFFERS` 只列缓冲区，tree 页面只能从这里看到（见 HARNESS-SURFACE 的提示词）。
"
  (let ((bridge (editor-bridge-for-session session)))
    (and bridge (editor-bridge-current-page bridge)
         (funcall (editor-bridge-current-page bridge)))))

(defun editor-query (op args &optional session)
  "向当前窗口发一次平台查询；OP 是关键字，ARGS 是 plist。

桥只持有一个 QUERY 函数（不是每种查询一个槽），新增查询不改桥的形状；界面层负责
把 OP 分派到平台模块（见 GUI 的 PLATFORM-QUERY）。没有界面时报错，不静默给 NIL。
"
  (let ((bridge (editor-bridge-for-session session)))
    (unless (and bridge (editor-bridge-query bridge))
      (error "当前窗口没有提供平台查询。"))
    (funcall (editor-bridge-query bridge) op args)))

(defun editor-edit (designator expect-revision ops &optional session)
  "在 DESIGNATOR 指向的文档上应用 OPS；返回结构化结果 plist。

DESIGNATOR 是缓冲区名/路径（省略 = 当前编辑区缓冲区），也可以是 tree 文档路径。
EXPECT-REVISION 必填：目标文档的 DOCUMENT-REVISION，frame 线程在动手前再比一次。
OPS 是 plist 表：`(:op :replace :start (i . o) :end (i . o) :text \"…\")`、
`(:op :insert :at (i . o) :text \"…\")`、`(:op :delete :start … :end …)`、
`(:op :replace_text :old \"…\" :new \"…\" :occurrence n)`。

一次调用一个事务、一个撤销条目；任何一条 op 被拒（DOCUMENT_CHANGED /
INVALID_RANGE / OBJECT_IN_RANGE / READ_ONLY_BUFFER / …）整批回滚。
"
  (let ((bridge (editor-bridge-for-session session)))
    (unless (and bridge (editor-bridge-edit bridge))
      (error "当前窗口没有提供编辑文档的能力。"))
    (funcall (editor-bridge-edit bridge) designator expect-revision ops)))

;; The tool surface is public; the package export lives here so this file is the
;; one place the chat-side API is added without touching PACKAGES.LISP.
(eval-when (:compile-toplevel :load-toplevel :execute)
  (export '(editor-edit) (find-package '#:eikonal.chat)))

(defun editor-replace-text (designator old new &optional session)
  "兼容入口：把 DESIGNATOR 里的第一处 OLD 换成 NEW，返回新正文。

内部走 EDITOR-EDIT 的 `replace_text` op（revision 校验 + 一个事务）。带对象的缓冲区仍
只允许 OLD 落在同一行的纯字符段内，对象 item 不会被改写或删除。
"
  (let ((bridge (editor-bridge-for-session session)))
    (unless (and bridge (editor-bridge-replace-text bridge))
      (error "当前窗口没有提供写缓冲区的能力。"))
    (funcall (editor-bridge-replace-text bridge) designator old new)))

