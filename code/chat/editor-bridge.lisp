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
;;; 只有**读**。写缓冲区要走编辑器自己的 undo/装饰/重画，不在这里承诺；模型要改，
;;; 仍然用文件工具改盘，再由编辑器在保存前提示外部改动（见 FILES.LISP）。

(defstruct (editor-bridge
             (:constructor make-editor-bridge
                 (&key list-buffers read-buffer current-buffer replace-text query)))
  "界面层填的函数；见 EDITOR-BUFFERS / EDITOR-BUFFER / EDITOR-REPLACE-TEXT.

REPLACE-TEXT 是唯一会改缓冲区的一个：参数 (DESIGNATOR OLD NEW)，在文本缓冲区里把
第一处 OLD 换成 NEW，返回新正文。它必须在 frame 线程上做（undo、装饰、重画），
界面层自己负责把调用送过去并等完成；聊天层只转交。
"
  (list-buffers nil)
  (read-buffer nil)
  (current-buffer nil)
  (replace-text nil)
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
"
  (let ((bridge (editor-bridge-for-session session)))
    (and bridge (editor-bridge-list-buffers bridge)
         (funcall (editor-bridge-list-buffers bridge)))))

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

(defun editor-query (op args &optional session)
  "向当前窗口发一次平台查询；OP 是关键字，ARGS 是 plist。

桥只持有一个 QUERY 函数（不是每种查询一个槽），新增查询不改桥的形状；界面层负责
把 OP 分派到平台模块（见 GUI 的 PLATFORM-QUERY）。没有界面时报错，不静默给 NIL。
"
  (let ((bridge (editor-bridge-for-session session)))
    (unless (and bridge (editor-bridge-query bridge))
      (error "当前窗口没有提供平台查询。"))
    (funcall (editor-bridge-query bridge) op args)))

(defun editor-replace-text (designator old new &optional session)
  "把 DESIGNATOR 那块文本缓冲区里的第一处 OLD 换成 NEW，返回新正文。

没有界面、没有这个能力、或者缓冲区里有对象（公式/富文本/图片）时报错 —— 只改纯文本；
对象缓冲区的编辑要保住 item 身份，不能按字符串整块替换。
"
  (let ((bridge (editor-bridge-for-session session)))
    (unless (and bridge (editor-bridge-replace-text bridge))
      (error "当前窗口没有提供写缓冲区的能力。"))
    (funcall (editor-bridge-replace-text bridge) designator old new)))

