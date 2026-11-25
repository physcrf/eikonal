;;; 链接的打开入口：一个 open-link，按值分派；document 窗口只是兼容包装。
;;;
;;; 不加载 eikonal.link：link-object 的目标由核心泛函
;;; DOCUMENT-OBJECT-LINK-TARGET 提供（link 包特化），所以核心/聊天没有 link 包也能
;;; 编译、打开普通字符串链接。
(cl:in-package #:eikonal.editor.base)

(defvar *link-opened-hook* nil
  "字符串链接**打开成功**后调用（外部打开器成功，或默认分支复制到 kill ring），
参数是 URL；包用它记每窗历史。失败（打开器返回 NIL）不调。")

(defvar *open-link-function* nil
  "If non-NIL, called with a link URL when a link is opened.
Otherwise the link is copied to the kill ring.  默认不启动外部进程。")
(defun %link-url-scheme (url)
  (let ((colon (position #\: url)))
    (and colon
         (plusp colon)
         (every (lambda (character)
                  (or (alphanumericp character)
                      (member character '(#\+ #\- #\.) :test #'char=)))
                (subseq url 0 colon))
         (string-downcase (subseq url 0 colon)))))

(defun %open-program-command (url)
  (cond ((uiop:os-windows-p)
         (list "cmd" "/c" "start" "" url))
        ((search "darwin" (or (uiop:getenv "OSTYPE") "") :test #'char-equal)
         (list "open" url))
        (t (list "xdg-open" url))))

(defun open-link-externally (url)
  "用系统打开器打开 URL；只接受 http/https/mailto 或存在的本地文件。

默认不启用：用户在 init 文件里 `(setf *open-link-function* #'open-link-externally)`。
启动失败返回 NIL 并提示，不抛到命令循环。"
  (let* ((url (princ-to-string url))
         (scheme (%link-url-scheme url))
         (file-p (and (null scheme) (probe-file url))))
    (cond
      ((and scheme (member scheme '("http" "https" "mailto") :test #'string=))
       (handler-case
           (progn
             (uiop:run-program (%open-program-command url)
                               :output nil :error-output nil
                               :ignore-error-status t)
             t)
         (error (condition)
           (mini:display-message "外部打开失败：~a" condition)
           nil)))
      (file-p
       (handler-case
           (progn
             (uiop:run-program (%open-program-command (namestring file-p))
                               :output nil :error-output nil
                               :ignore-error-status t)
             t)
         (error (condition)
           (mini:display-message "外部打开失败：~a" condition)
           nil)))
      (scheme
       (mini:display-message "不支持的链接 scheme：~a" scheme)
       nil)
      (t
       (mini:display-message "不是可打开的链接：~a" url)
       nil))))

(defgeneric open-link (link)
  (:documentation
   "打开 LINK：字符串按策略、kill-ring-origin 跳回来源、文档对象按种类分派。

默认复制到 kill ring；只有 `*OPEN-LINK-FUNCTION*` 非空时才调用它（它只收字符串）。
帮助链接的 presentation 由 HELP-FOLLOW 处理，不经过这里；包可以给新对象类型加
方法（eikon 的嵌入文档/公式就是这样接进来的）。"))

;;; ---------------------------------------------------------------------------
;;; 已呈现的块（G5 第一片）：聊天里的链接指向一个进程内 handle，点开选中块
;;; ---------------------------------------------------------------------------

(defvar *presented-block-handles* (make-hash-table :test #'eql))
(defvar *presented-block-counter* 0)

(defun register-presented-block (opener)
  "登记一个“点开就执行 OPENER”的块呈现；返回整数 id（链接 eikonal-block:<id>）。"
  (let ((id (incf *presented-block-counter*)))
    (setf (gethash id *presented-block-handles*) opener)
    id))

(defun open-presented-block (id)
  "打开呈现 ID：执行登记的 OPENER；未知/已失效给 NIL 并提示。"
  (let ((opener (gethash id *presented-block-handles*)))
    (cond
      ((functionp opener)
       (funcall opener)
       t)
      (t
       (mini:display-message "这个块呈现已失效（会话重启过？）：~a" id)
       nil))))

(defun %note-link-opened (link)
  "打开/复制成功后记历史；钩子自己出错不影响这次打开。"
  (when (functionp *link-opened-hook*)
    (with-noted-errors () (funcall *link-opened-hook* link))))

(defmethod open-link ((link string))
  "字符串链接：配置了打开器就用它，否则复制到 kill ring。

两条路的**成功出口**都记 `*LINK-OPENED-HOOK*`（以前只有复制分支记，配置了
`*OPEN-LINK-FUNCTION*` 反而没有历史——`link-back` 名不副实）。打开器返回 NIL
视为失败，不记历史。"
  (cond
    ;; G5：聊天里的块呈现链接不走外部打开器，直接执行进程内 handle。
    ((string= (or (%link-url-scheme link) "") "eikonal-block")
     (let ((id (parse-integer link :start (1+ (position #\: link))
                              :junk-allowed t)))
       (if id
           (open-presented-block id)
           (progn (mini:display-message "坏掉的块呈现链接：~a" link) nil))))
    ((functionp *open-link-function*)
     (let ((opened (funcall *open-link-function* link)))
       (when opened (%note-link-opened link))
       opened))
    (t
     (base:kill-ring-push link)
     (%note-link-opened link)
     (mini:display-message "链接已复制：~a" link)
     t)))

(defmethod open-link ((link base:kill-ring-origin))
  (base:open-kill-ring-origin link)
  t)

(defmethod open-link ((link t))
  "文档对象：`:link` 取 target 再递归；其他对象由包给方法或报一条消息。"
  (let ((target (doc:document-object-link-target link)))
    (cond
      (target (open-link target))
      ((eq (doc:document-object-kind link) :link)
       (mini:display-message "链接没有目标。")
       nil)
      (t
       (mini:display-message "不知道怎么打开这个对象：~a" (type-of link))
       nil))))

(defun link-value-at-position (document position)
  "DOCUMENT 的 POSITION 处的链接：text-run 取 :LINK，行内对象给对象本身。"
  (let ((index (doc:document-position-index position)))
    (when (< -1 index (doc:document-node-count document))
      (let ((node (doc:document-node-at document index)))
        (case (doc:node-kind node)
          (:inline-object
           (doc:node-object node))
          (:text
           (getf (doc:node-attributes node) :link))
          (t nil))))))

(defun open-link-at-position (document position)
  "打开 DOCUMENT 在 POSITION 的链接；没有就 NIL。"
  (let ((link (link-value-at-position document position)))
    (and link (open-link link))))
