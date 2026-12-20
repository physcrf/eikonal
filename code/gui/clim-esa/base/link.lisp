;;; 链接的打开入口：一个 open-link，按值分派；document 窗口只是兼容包装。
;;;
;;; 不加载 eikonal.hyperlink：HYPERLINK-OBJECT 的目标由核心泛函
;;; DOCUMENT-OBJECT-LINK-TARGET 提供（link 包特化），所以核心/聊天没有 link 包也能
;;; 编译、打开普通字符串链接。
(cl:in-package #:eikonal.editor.base)

(defvar *link-opened-hook* nil
  "字符串链接**打开成功**后调用（外部打开器成功，或默认分支复制到 kill ring），
参数是 URL；包用它记每窗历史。失败（打开器返回 NIL）不调。")

(defvar *open-link-function* nil
  "If non-NIL, called with a link URL when a link is opened.
Otherwise the link is copied to the kill ring.  默认不启动外部进程。")

(defvar *link-scheme-handlers* (make-hash-table :test #'equal)
  "URL scheme (lower-case string) -> handler called with the full URL.

Handlers own their scheme.  A handler returns true when it handled the URL;
`OPEN-LINK` treats NIL as failure and does not fall through to the external
opener.  Packages register here instead of replacing `*OPEN-LINK-FUNCTION*`,
so one package cannot silently take over every link in the editor.
")

(defun register-link-scheme (scheme function)
  "Register FUNCTION as the opener for URL SCHEME (a string, case-insensitive).

FUNCTION receives the full URL string.  Re-registering replaces the previous
handler; see `UNREGISTER-LINK-SCHEME`."
  (let ((key (string-downcase (string scheme))))
    (when (zerop (length key))
      (error "空的链接 scheme。"))
    (setf (gethash key *link-scheme-handlers*) function)
    function))

(defun unregister-link-scheme (scheme)
  "Remove the opener for SCHEME; return true when one was registered."
  (remhash (string-downcase (string scheme)) *link-scheme-handlers*))

(defun link-scheme-handler (scheme)
  "The handler registered for SCHEME, or NIL."
  (and scheme (gethash (string-downcase (string scheme))
                       *link-scheme-handlers*)))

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
           (display-message "外部打开失败：~a" condition)
           nil)))
      (file-p
       (handler-case
           (progn
             (uiop:run-program (%open-program-command (namestring file-p))
                               :output nil :error-output nil
                               :ignore-error-status t)
             t)
         (error (condition)
           (display-message "外部打开失败：~a" condition)
           nil)))
      (scheme
       (display-message "不支持的链接 scheme：~a" scheme)
       nil)
      (t
       (display-message "不是可打开的链接：~a" url)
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

(defun %presented-block-encode (text)
  "把路径编码进 eikonal-block: URL：只转义会破坏 URL/Markdown 的字符。"
  (with-output-to-string (out)
    (loop for character across text
          do (case character
               (#\% (write-string "%25" out))
               (#\Space (write-string "%20" out))
               (#\# (write-string "%23" out))
               (#\) (write-string "%29" out))
               (#\( (write-string "%28" out))
               (t (write-char character out))))))

(defun %presented-block-decode (text)
  (let ((result (make-string-output-stream)))
    (loop with index = 0
          while (< index (length text))
          do (let ((character (char text index)))
               (cond
                 ((and (char= character #\%) (< (+ index 3) (length text)))
                  (let* ((hex (subseq text (1+ index) (+ index 3)))
                         ; swallow-ok: presented-block 链接编码探测回落；只影响链接解析的可选路径
                         (code (ignore-errors (parse-integer hex :radix 16))))
                    (if code
                        (progn (write-char (code-char code) result)
                               (incf index 3))
                        (progn (write-char character result)
                               (incf index 1)))))
                 (t (write-char character result)
                    (incf index 1)))))
    (get-output-stream-string result)))

(defun presented-block-url (pathname index)
  "造一个可跨进程的块呈现 URL：eikonal-block:<encoded-path>#<index>。"
  (format nil "eikonal-block:~a#~d"
          (%presented-block-encode (namestring pathname)) index))

(defun %presented-block-url-parts (url)
  "拆 eikonal-block: URL：(values :LOCAL ID) 或 (values :PATH PATH INDEX)。"
  (let* ((body (subseq url (1+ (position #\: url))))
         (hash (position #\# body :from-end t)))
    (cond
      ((and (> (length body) 6)
            (string= body "local:" :end2 6))
       (values :local (parse-integer body :start 6 :junk-allowed t)))
      (hash
       (values :path
               (%presented-block-decode (subseq body 0 hash))
               (parse-integer body :start (1+ hash) :junk-allowed t)))
      (t nil))))

(defun open-presented-block-path (path index)
  "跨进程呈现：打开 PATH，选中第 INDEX 个顶层块。"
  (let ((opened (open-path path)))
    (if (null opened)
        nil
        (let* ((frame eikonal.clim:*application-frame*)
               (session (and frame (frame-main-surface-session frame)))
               (document (and session (session-document session)))
               (count (and document (doc:document-node-count document))))
          (if (and document count (plusp count))
              (let* ((index (max 0 (min index (1- count))))
                     (start (doc:make-document-position index 0))
                     (range (doc:make-document-range
                             start (doc:make-document-position (1+ index) 0))))
                ;; UC1.4：先把 caret 放到选区端点，再写 selection（setter 以
                ;; caret 为活动端，anchor 落在另一端）；反过来写会把 anchor
                ;; 也放到 start，选区变成空的。
                (eikonal.base:session-set-caret session start)
                (setf (view-state-selection (session-view-state session)) range)
                (%surface-call "REFRESH-AFTER-STRUCTURE-EDIT" (frame-main-surface-pane frame))
                t)
              (progn (display-message "打开了 ~a，但没有可选中的块。" path)
                     nil))))))

(defun open-presented-block (id)
  "打开呈现 ID：执行登记的 OPENER；未知/已失效给 NIL 并提示。"
  (let ((opener (gethash id *presented-block-handles*)))
    (cond
      ((functionp opener)
       (funcall opener)
       t)
      (t
       (display-message "这个块呈现已失效（会话重启过？）：~a" id)
       nil))))

(defun %note-link-opened (link)
  "打开/复制成功后记历史；钩子自己出错不影响这次打开。"
  (when (functionp *link-opened-hook*)
    (with-noted-errors () (funcall *link-opened-hook* link))))

(defvar *anchor-link-opener* nil
  "可选钩子：字符串链接里的文档内锚点（`#sec` / `file.eikon#sec`）由它打开。

返回真表示已处理；NIL 表示不是锚点或没打开，OPEN-LINK 继续走外部打开器/复制。
由 eikonal.eikon 安装；核心不依赖 eikon 包。")

(defmethod open-link ((link string))
  "字符串链接：配置了打开器就用它，否则复制到 kill ring。

两条路的**成功出口**都记 `*LINK-OPENED-HOOK*`（以前只有复制分支记，配置了
`*OPEN-LINK-FUNCTION*` 反而没有历史——`link-back` 名不副实）。打开器返回 NIL
视为失败，不记历史。"
  (cond
    ;; BK1 P4：`.eikon#anchor` / `#anchor` 先交给文档锚点钩子；不是锚点则返回 NIL。
    ((and *anchor-link-opener*
          (funcall *anchor-link-opener* link))
     t)
    ;; G5：聊天里的块呈现链接不走外部打开器，直接执行进程内 handle。
    ((string= (or (%link-url-scheme link) "") "eikonal-block")
     (multiple-value-bind (kind first second) (%presented-block-url-parts link)
       (cond
         ((and (eq kind :local) first) (open-presented-block first))
         ((eq kind :path) (open-presented-block-path first second))
         (t (display-message "坏掉的块呈现链接：~a" link) nil))))
    ;; A package-owned scheme (currently `wiki:`) gets first refusal before the
    ;; generic external opener.  The handler owns the URL and its diagnostics.
    ((link-scheme-handler (%link-url-scheme link))
     (let ((opened (funcall (link-scheme-handler (%link-url-scheme link)) link)))
       (when opened (%note-link-opened link))
       opened))
    ((functionp *open-link-function*)
     (let ((opened (funcall *open-link-function* link)))
       (when opened (%note-link-opened link))
       opened))
    (t
     (base:kill-ring-push link)
     (%note-link-opened link)
     (display-message "链接已复制：~a" link)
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
       (display-message "链接没有目标。")
       nil)
      (t
       (display-message "不知道怎么打开这个对象：~a" (type-of link))
       nil))))

(defun link-value-at-position (document position)
  "DOCUMENT 的 POSITION 处的链接：text-run 取 :LINK，行内对象给对象本身。

POSITION 在块里时（生成的目录条目是块里的 text-run）必须按**路径**找节点：只看顶层
下标的话，块内每个位置拿到的都是那个块节点，kind 是 :BLOCK，于是「光标处有链接」永远
不成立 —— C-c C-o 和 Enter 跟随链接在目录里都没反应（用户 2026-11-30 报）。
"
  (let* ((path (doc:document-position-path position))
         (node (if (and path (> (length path) 1))
                   (doc:document-node-at-path document path)
                   (let ((index (doc:document-position-index position)))
                     (and (< -1 index (doc:document-node-count document))
                          (doc:document-node-at document index))))))
    (when node
      (case (doc:node-kind node)
        (:inline-object
         (doc:node-object node))
        (:text
         (getf (doc:node-attributes node) :link))
        (t nil)))))

(defun open-link-at-position (document position)
  "打开 DOCUMENT 在 POSITION 的链接；没有就 NIL。"
  (let ((link (link-value-at-position document position)))
    (and link (open-link link))))
