;;; CHAT-PAGE --- 当前页面正文（随回合带给 AI）。
;;;
;;; 从 CHAT-INPUT 拆出（文件大小 ratchet）：页面可以是 BUFFER，也可以是 `.md` /
;;; `.eikon` 的 TREE-DOCUMENT；判断只有一个入口 EDITOR-PAGE-SESSION。
(cl:in-package #:eikonal.editor.base)

;;; ---------------------------------------------------------------------------
;;; 当前页面的正文：随回合带给 AI 的那一块
;;; ---------------------------------------------------------------------------
;;;
;;; 两条门槛，缺一不附：
;;;
;;;   1. **只有当前页面**（EDITOR-WINDOW / SESSION-DOCUMENT，buffer 与 tree 页面
;;;      同一个入口）那一块。别的标签页的正文一律不传给 AI ——
;;;      会话有可能被好几块标签页共用（挂在同一个锚点目录下），但那不代表它们的正文该
;;;      一起送出去。
;;;   2. 只有**跟盘上那份不一样**的（BUFFER-MODIFIED-P / TREE-DOCUMENT-MODIFIED-P）：
;;;      还没落盘的临时缓冲区，或者打开的文件改了还没保存。刚落盘的文件不附 ——
;;;      AI 的工作目录就是它的锚点目录，
;;;      要看那份就自己去读（`cat`）；附一份一样的只是白占地方。改了就必须附，否则 AI
;;;      按盘上那份旧的回答，等于骗人。
;;;
;;; 空白正文也不附。附上去之后由 CHAT 的 CHAT-ATTACH-CONTEXT 去重（同一段不重复堆进
;;; 会话历史）。

(defun current-page-label (page)
  "这一段正文在给模型的那句话里叫什么：页面名字；有改动而盘上还是旧的，就点明
「还没保存」—— 不然模型会以为自己看到的就是盘上那份。

PAGE 可以是缓冲区，也可以是 `.md` / `.eikon` 的 tree document。
"
  (let ((name (or (base:document-pathname page)
                  (with-noted-errors ()
                    (utils:name page))
                  "未命名文档")))
    (format nil "~a，改动还没保存" name)))

(defun editor-page-buffer (frame)
  "编辑器那一块当前页面的缓冲区：**聊天输入框不算**（见 GUI.LISP 的 EDITOR-WINDOW）。

没有缓冲区时（`.md` / `.eikon` 的 tree 页面）给 NIL；需要页面本身时用
`EDITOR-PAGE-SESSION` / `EDITOR-PAGE-DOCUMENT`，不要再从这个名字推断「没有页面」。
"
  (let ((window (editor-window frame)))
    (and window (buffer-of-pane window))))

(defun editor-page-session (frame)
  "编辑器那一块当前页面的 session（tree document 或 buffer）；没有给 NIL。"
  (let ((window (editor-window frame)))
    (and window (document-surface-session window))))

(defun editor-page-document (frame)
  "编辑器那一块当前页面的 document（tree document 或 buffer）；没有给 NIL。"
  (let ((session (editor-page-session frame)))
    (and session (base:session-document session))))

(defun editor-session-description (session)
  "SESSION 的页面描述：`(:NAME :PATH :KIND :FORMAT :MODIFIED)`。

缓冲区与 tree 页面共用一套字段；KIND 由 backend 决定（`:BUFFER` / `:DOCUMENT`）。
路径来自 SESSION-PATHNAME（tree 文档自己的 PATH），没有路径的页面答 NIL。
"
  (let* ((document (base:session-document session))
         (path (with-noted-errors () (base:session-pathname session))))
    (list :name (or (and path (file-namestring path)) "未命名页面")
          :path (and path (namestring path))
          :kind (if (eq (base:session-backend session) :buffer) :buffer :document)
          :format (with-noted-errors () (base:document-format-label document))
          :modified (with-noted-errors () (base:document-modified-p document)))))

(defun frame-page-sessions (frame)
  "FRAME 里所有页面的 session（编辑器那一块 + 额外 surface 窗格），去重。"
  (when frame
    (let ((sessions (list (with-noted-errors () (editor-page-session frame)))))
      (dolist (pane (append (list (with-noted-errors () (frame-main-surface-pane frame)))
                            (with-noted-errors () (frame-main-surface-extra-panes frame))))
        (let ((session (and pane
                            (with-noted-errors () (document-surface-session pane)))))
          (when session (push session sessions))))
      (remove-duplicates (remove nil sessions) :test #'eq))))

(defun editor-page-session-by-designator (designator frame)
  "按 DESIGNATOR（NIL/空 = 当前页；路径/文件名）找 FRAME 的页面 session。"
  (let ((sessions (frame-page-sessions frame)))
    (cond
      ((or (null designator)
           (and (stringp designator) (zerop (length designator))))
       (with-noted-errors () (editor-page-session frame)))
      ((stringp designator)
       (find-if (lambda (session)
                  (let ((path (with-noted-errors () (base:session-pathname session))))
                    (and path
                         (or (string= designator (namestring path))
                             (string= designator (file-namestring path))))))
                sessions))
      (t nil))))

(defun editor-page-description (frame)
  "当前编辑页的描述：`(:NAME :PATH :KIND :FORMAT :MODIFIED)`。

给聊天 surface 用：`EDITOR-BUFFERS` 只列缓冲区，tree 页面不在里面；模型仍然需要知道
「现在编辑的是哪个页面」。NAME 取路径的文件名，PATH 是完整路径，KIND 是 `:BUFFER` /
`:DOCUMENT`。
"
  (let ((session (editor-page-session frame)))
    (and session (editor-session-description session))))

(defun current-page-persona (frame)
  "按当前编辑页推一个默认身份（见 EIKONAL.CHAT 的 CHAT-PERSONA-FOR-PATH）。

只看页面路径/格式，不看用户输入：`*.lisp` → Lisp master，`*.md` / `.eikon` → 写作，
`*.tex` / `*.pdf` → 数学排版；没有页面或推不出给 NIL（交给部署默认，当前是 Lisp master）。
"
  (let ((description (editor-page-description frame)))
    (eikonal.chat:chat-persona-for-path (getf description :path)
                                        :format (getf description :format))))

(defun buffer-object-bearing-p (buffer)
  "BUFFER 里有没有公式/富文本/图片这类非纯文本元素。
只决定随回合发给模型用原文还是 DOCUMENT-FORM。"

  (if (typep buffer 'doc:document)
      (base:text-document-has-objects-p buffer)
      (some (lambda (element)
              (not (or (stringp element) (eq element :line))))
            (base:document-of-buffer buffer))))

(defun buffer-ai-text (buffer)
  "把 BUFFER 的正文写成模型能理解的一段文本。

纯文本给原文；含对象时给 `.eikon` 的可运行形式（带包名的真构造函数 + 真参数），
与存盘用的是同一个 DOCUMENT-FORM —— 模型因此看得到 `(make-rich-text "bold" :ink …)`
或 `(make-math-formula (= (var "x") 1))`，而不是 `#<FORMULA …>`。
"
  (if (buffer-object-bearing-p buffer)
      (with-output-to-string (out)
        (let ((*package* (find-package '#:cl-user))
              (*print-readably* t)
              (*print-pretty* t)
              (*print-case* :downcase))
          (prin1 (base:document-form (base:document-of-buffer buffer)) out)))
      (base:buffer-text buffer)))

(defun %page-context-session (frame)
  "随回合附正文用哪个 session：line view 时是**原来的编辑 session**。

line view 用一个只读 wrapper session 显示同一份 document（`MAKE-READ-ONLY-SESSION`），
它的 mode 是 `read-only-document-mode`，`SESSION-SERIALIZE` 因此退化成纯文本。附件要
的是编辑页的 codec，不是显示用的只读 mode（2026-11-21）。
"
  (or (and (fboundp 'frame-main-surface-line-view-p)
           (funcall 'frame-main-surface-line-view-p frame)
           (funcall 'frame-main-surface-original-session frame))
      (editor-page-session frame)))

(defun current-page-context (frame)
  "当前页面那一块要随回合带给 AI 的正文；不该附就给 NIL。

返回两个值：正文与它的名字（写在给模型的那句话里）。判定见本节开头那两条门槛。"
  ;; **问编辑器那一块，不问 PRESENT-WINDOW**：发送那一刻字正打在输入框里，当前窗格是
  ;; 输入框，而它不是我正在编辑的那个页面 —— 那正是我发出去的这句话本身。所以页面
  ;; 指的是编辑区那一块（见 GUI.LISP 的 EDITOR-WINDOW）。
  ;;
  ;; `.md` / `.eikon` 是 tree document，不是缓冲区；这里以前只问
  ;; EDITOR-PAGE-BUFFER，于是打开树文档时 AI 永远拿不到当前页面（按盘上旧内容答）。
  (let* ((session (%page-context-session frame))
         (document (and session (base:session-document session))))
    (cond
      ((typep document 'base:buffer)
       (when (base:document-modified-p document)
         (let ((text (buffer-ai-text document)))
           (when (plusp (length (string-trim '(#\Space #\Tab #\Newline #\Return)
                                             text)))
             (values text (current-page-label document))))))
      (document
       (when (with-noted-errors ()
               (base:document-modified-p document))
         (let ((text (with-noted-errors ()
                       (base:session-serialize session))))
           (when (and text
                      (plusp (length (string-trim '(#\Space #\Tab #\Newline #\Return)
                                                  text))))
             (values text (current-page-label document))))))
      (t nil))))

(defun editor-page-description (frame)
  "当前编辑页的描述：`(:NAME :PATH :KIND :FORMAT :MODIFIED)`。

给聊天 surface 用：`EDITOR-BUFFERS` 只列缓冲区，tree 页面不在里面；模型仍然需要知道
「现在编辑的是哪个页面」。NAME 取路径的文件名，PATH 是完整路径，KIND 是 `:BUFFER` /
`:DOCUMENT`。
"
  (let ((session (editor-page-session frame)))
    (when session
      (let* ((document (base:session-document session))
             (path (base:session-pathname session)))
        (list :name (or (and path (file-namestring path)) "未命名页面")
              :path (and path (namestring path))
              :kind (if (eq (base:session-backend session) :buffer) :buffer :document)
              :format (with-noted-errors ()
                        (base:document-format-label document))
              :modified (with-noted-errors ()
                          (base:document-modified-p document)))))))

(defun current-page-persona (frame)
  "按当前编辑页推一个默认身份（见 EIKONAL.CHAT 的 CHAT-PERSONA-FOR-PATH）。

只看页面路径/格式，不看用户输入：`*.lisp` → Lisp master，`*.md` / `.eikon` → 写作，
`*.tex` / `*.pdf` → 数学排版；没有页面或推不出给 NIL（交给部署默认，当前是 Lisp master）。
"
  (let ((description (editor-page-description frame)))
    (eikonal.chat:chat-persona-for-path (getf description :path)
                                        :format (getf description :format))))

(defun buffer-object-bearing-p (buffer)
  "BUFFER 里有没有公式/富文本/图片这类非纯文本元素。
只决定随回合发给模型用原文还是 DOCUMENT-FORM。"

  (if (typep buffer 'doc:document)
      (base:text-document-has-objects-p buffer)
      (some (lambda (element)
              (not (or (stringp element) (eq element :line))))
            (base:document-of-buffer buffer))))

(defun buffer-ai-text (buffer)
  "把 BUFFER 的正文写成模型能理解的一段文本。

纯文本给原文；含对象时给 `.eikon` 的可运行形式（带包名的真构造函数 + 真参数），
与存盘用的是同一个 DOCUMENT-FORM —— 模型因此看得到 `(make-rich-text "bold" :ink …)`
或 `(make-math-formula (= (var "x") 1))`，而不是 `#<FORMULA …>`。
"
  (if (buffer-object-bearing-p buffer)
      (with-output-to-string (out)
        (let ((*package* (find-package '#:cl-user))
              (*print-readably* t)
              (*print-pretty* t)
              (*print-case* :downcase))
          (prin1 (base:document-form (base:document-of-buffer buffer)) out)))
      (base:buffer-text buffer)))

(defun %page-context-session (frame)
  "随回合附正文用哪个 session：line view 时是**原来的编辑 session**。

line view 用一个只读 wrapper session 显示同一份 document（`MAKE-READ-ONLY-SESSION`），
它的 mode 是 `read-only-document-mode`，`SESSION-SERIALIZE` 因此退化成纯文本。附件要
的是编辑页的 codec，不是显示用的只读 mode（2026-11-21）。
"
  (or (and (fboundp 'frame-main-surface-line-view-p)
           (funcall 'frame-main-surface-line-view-p frame)
           (funcall 'frame-main-surface-original-session frame))
      (editor-page-session frame)))

(defun current-page-context (frame)
  "当前页面那一块要随回合带给 AI 的正文；不该附就给 NIL。

返回两个值：正文与它的名字（写在给模型的那句话里）。判定见本节开头那两条门槛。"
  ;; **问编辑器那一块，不问 PRESENT-WINDOW**：发送那一刻字正打在输入框里，当前窗格是
  ;; 输入框，而它不是我正在编辑的那个页面 —— 那正是我发出去的这句话本身。所以页面
  ;; 指的是编辑区那一块（见 GUI.LISP 的 EDITOR-WINDOW）。
  ;;
  ;; `.md` / `.eikon` 是 tree document，不是缓冲区；这里以前只问
  ;; EDITOR-PAGE-BUFFER，于是打开树文档时 AI 永远拿不到当前页面（按盘上旧内容答）。
  (let* ((session (%page-context-session frame))
         (document (and session (base:session-document session))))
    (cond
      ((typep document 'base:buffer)
       (when (base:document-modified-p document)
         (let ((text (buffer-ai-text document)))
           (when (plusp (length (string-trim '(#\Space #\Tab #\Newline #\Return)
                                             text)))
             (values text (current-page-label document))))))
      (document
       (when (with-noted-errors ()
               (base:document-modified-p document))
         (let ((text (with-noted-errors ()
                       (base:session-serialize session))))
           (when (and text
                      (plusp (length (string-trim '(#\Space #\Tab #\Newline #\Return)
                                                  text))))
             (values text (current-page-label document))))))
      (t nil))))

