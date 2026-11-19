;;; 聊天锚点：这一页该挂哪个工作区。
;;;
;;; 以前这个判断按具体 document 类型分三支（tree document / buffer / 都没有），
;;; 于是「树文档不是缓冲区」这类差异一漏就是静默失效：`C-x n` 在 `.md` 页面上
;;; 什么都不做（用户 2026-11-19）。现在页面身份只有一个出处 ——
;;; `BASE:DOCUMENT-PATHNAME`（见 code/base/document-session.lisp 末节）—— 这里
;;; 只做「路径 → 锚点」和回落顺序，不再问 document 是哪个类。
;;;
;;; 分层：base 只答「这一页背后的路径」，`eikonal.chat` 答「路径归哪个工作区」
;;; （锚点继承规则在那里），本文件把它们接到 frame 上。所以 base 不依赖 chat。
(cl:in-package #:eikonal.editor.base)

(defun anchor-for-document (document)
  "DOCUMENT 这一页的锚点目录：显式覆盖优先，其次按它自己的路径算；没有路径答 NIL。

显式覆盖是缓冲区本地的 `:CHAT-ANCHOR`（`*Chats*` 清单用它声明「我盯着哪个工作
区」），目录/文件之分由路径本身回答，和打开标签页时用的是同一条规则。"
  (or (base:document-chat-anchor-override document)
      (let ((path (base:document-pathname document)))
        (and path
             (eikonal.chat:chat-anchor-for-path
              path
              (if (base:directory-pathname-p path) :directory :file))))))

(defun buffer-anchor (buffer)
  "BUFFER 这个标签页的 AI 锚点（旧入口，保留给清单与审计）。

没有路径的临时缓冲区（`*scratch*`、聊天输入框）挂在进程当前目录下 —— 这是
「没有身份」时唯一说得通的回落，不再从缓冲区的对象猜。
"
  (or (anchor-for-document buffer)
      (uiop:ensure-directory-pathname (uiop:getcwd))))

(defun session-chat-anchor (session)
  "SESSION 这一页的锚点；缓冲区没有路径时保持旧行为（挂进程当前目录）。

tree 文档没有路径（临时页面）时答 NIL，让 `FRAME-CHAT-ANCHOR` 落到面板当前会话
——「面板已经开着哪条会话，就还在那个工作区里开新的」。
"
  (or (anchor-for-document (base:session-document session))
      (and (typep (base:session-document session) 'base:buffer)
           (uiop:ensure-directory-pathname (uiop:getcwd)))))

(defun frame-chat-anchor (frame)
  "FRAME 的聊天面板该盯着哪个工作区（锚点目录）。

编辑区那块页面可能是**缓冲区**（文件/目录标签页），也可能是 `.md` / `.eikon` 的
**tree document**：两者都从 `DOCUMENT-SURFACE-PANE-OF-FRAME` 拿到同一个
session，再问它的路径，不再各自 TYPECASE。只问缓冲区的话，tree 文档上
`EDITOR-PAGE-BUFFER` 是 NIL，`C-x n`（new-chat）/ 切对话/清单就会以为「没有可用的
标签页」而**静默什么都不做**（用户 2026-11-19）。

回落顺序：页面的锚点 → 面板当前会话的锚点 → 进程当前目录。第二档是给没有路径的
页面（临时 tree 文档、对话转录）留的：面板已经开着哪条会话，就还在那个工作区里
开新的。
"
  (if (not (typep frame 'eikonal))
      (uiop:ensure-directory-pathname (uiop:getcwd))
      (let* ((pane (document-surface-pane-of-frame frame))
             (session (and pane (document-surface-session pane)))
             (panel (frame-chat-session frame)))
        (or (and session (session-chat-anchor session))
            (and panel (eikonal.chat:chat-session-anchor panel))
            (uiop:ensure-directory-pathname (uiop:getcwd))))))
