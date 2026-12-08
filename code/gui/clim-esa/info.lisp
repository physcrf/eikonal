;;; A2：最小 Info 阅读器（`C-h i`）。
;;;
;;; 能做的：列出 Info 目录里的手册、读一本手册的节点、在节点间走（RET 跟菜单
;;; / `n` `p` 顺序翻）、索引搜索（`i`）、后退（`l`）、读 `.info.gz`（gzip -dc）。
;;;
;;; 文档是普通只读 document（不依赖 eikonal.hyperlink）：节点正文原样显示，菜单行
;;; `* 名字: 说明` 由 `INFO-FOLLOW` 解析成节点跳转。
(cl:in-package #:eikonal.editor.base)

(defparameter *info-directory-list* nil
  "Info 手册目录列表；NIL 表示按 `INFOPATH` 或系统默认。测试直接绑它。")

(defparameter *info-window* nil
  "最近打开的 Info document 窗口；重复调用时复用。")

(defparameter *info-state* nil
  "Info 窗口现在显示什么：(:MODE :LISTING/:NODE :MANUAL 名 :NODE 节点 :NODES 列表)。")

(defparameter *info-history* nil
  "后退栈：((:MANUAL 名 :NODE 节点) ...)，最近的在最前。")

(defun info-push-history ()
  "把当前显示的 (手册 . 节点) 压进后退栈（目录页不记）。"
  (let ((manual (getf *info-state* :manual))
        (node (getf *info-state* :node)))
    (when (and manual node)
      (push (list :manual manual :node node) *info-history*))
    *info-history*))

(defun info-back ()
  "l：回到后退栈上一个节点。"
  (if (null *info-history*)
      (display-message "没有更早的节点了。")
      (let ((entry (pop *info-history*)))
        (info-show-node (getf entry :manual) (getf entry :node) :record nil))))

(defparameter *info-default-directories*
  '("/usr/share/info/" "/usr/local/share/info/" "/usr/share/doc/info/")
  "系统默认的 Info 目录（不存在的自动跳过）。")

(defun info-directories ()
  "这次要找的 Info 目录：显式绑定 → `INFOPATH` → 系统默认。"
  (or *info-directory-list*
      (let ((path (uiop:getenv "INFOPATH")))
        (when (and path (plusp (length path)))
          (loop for piece in (uiop:split-string path :separator '(#\:))
                when (plusp (length piece))
                  collect (uiop:ensure-directory-pathname piece))))
      *info-default-directories*))

(defun info-manual-files (&optional (directories (info-directories)))
  "DIRECTORIES 里的 Info 手册：((名字 . 路径) ...)，按名字排序。

认 `*.info` 与 `*.info.gz`（系统上的 Info 多半是压缩的）；`dir` 目录文件不算手册。"
  (let ((files '()))
    (dolist (directory directories)
      (let ((truename (with-noted-errors () (probe-file directory))))
        (when (and truename (uiop:directory-pathname-p truename))
          (dolist (pattern '("*.info" "*.info.gz"))
            (dolist (path (with-noted-errors ()
                            (directory (merge-pathnames pattern truename))))
              ;; a.info.gz 的名字是 a：pathname-name 对压缩文件给 "a.info"。
              (let* ((stem (pathname-name path))
                     (name (if (string-equal (pathname-type stem) "info")
                               (pathname-name stem)
                               stem)))
                (unless (or (string= name "dir")
                            (assoc name files :test #'string=))
                  (push (cons name path) files))))))))
    (sort files (lambda (a b) (string< (car a) (car b))))))

(defun info-gzip-executable ()
  "gzip 的调用名（`.info.gz` 的回落）；找不到可执行文件时由 RUN-PROGRAM 报错兜住。"
  "gzip")

(defun info-read-raw (path)
  "读 Info 文件的原始文本；`.gz` 用 `gzip -dc` 解压（没有 gzip/失败就给空串）。"
  (if (string-equal (pathname-type path) "gz")
      (or (handler-case
              (uiop:run-program
               (list (info-gzip-executable) "-dc" (namestring path))
               :output :string :error-output nil :ignore-error-status t
               :external-format :utf-8)
            (error () nil))
          "")
      (uiop:read-file-string path :external-format :utf-8)))

(defun info-split-nodes (raw)
  "RAW 按 ^_ 行切成节点；每个节点取 `File: …, Node: 名字` 里的名字。

返回 ((名字 . 正文) ...)。Info 文件的第一个节点**没有前导 ^_**：内容就是第一个
节点（通常叫 Top）；名字取不到时用 `node-N`。"
  (let ((nodes '())
        (name "Top")
        (lines '()))
    (labels ((flush ()
               (when name
                 (push (cons name (format nil "~{~a~%~}" (nreverse lines)))
                       nodes))))
      (loop for line in (uiop:split-string raw :separator '(#\Newline))
            do (cond
                 ((and (> (length line) 0)
                       (char= (char line 0) (code-char 26)))
                  (flush)
                  (setf lines '()
                        name (or (info-node-name-from-line line)
                                 (format nil "node-~d"
                                         (1+ (length nodes))))))
                 ;; \x1f 行是节点标签（含下一节点名字），跳过。
                 ((and (> (length line) 0)
                       (char= (char line 0) (code-char 31)))
                  nil)
                 (t (push line lines))))
      (flush))
    (nreverse nodes)))

(defun info-node-name-from-line (line)
  "从 `File: foo.info, Node: Top, …` 里取节点名。"
  (let ((marker (search "Node: " line)))
    (when marker
      (let* ((start (+ marker 6))
             (end (or (search ", " line :start2 start) (length line))))
        (string-trim " " (subseq line start end))))))

(defun info-file-nodes (path)
  "PATH 的节点列表（`.gz` 会先解压）。"
  (info-split-nodes (info-read-raw path)))

(defparameter *info-index-max-nodes-per-manual* 6
  "索引段每本手册最多列几个节点（Top 一定在第一个）。")

(defparameter *info-index-max-lines* 300
  "索引段最多列多少行：几千本手册的完整索引会把目录页撑得没法翻。")

(defun info-index-lines (files)
  "索引段的 (手册 . 节点) 列表：每本手册取前几个节点，总数封顶。"
  (let ((lines '()))
    (dolist (entry files)
      (when (< (length lines) *info-index-max-lines*)
        (let ((nodes (with-noted-errors () (info-file-nodes (cdr entry)))))
          (loop for (name . nil) in (subseq nodes 0
                                            (min (length nodes)
                                                 *info-index-max-nodes-per-manual*))
                do (push (cons (car entry) name) lines)))))
    (nreverse lines)))

(defun info-listing-text (files)
  "FILES 的目录文本（给只读 document 用）：手册列表 + 索引段。"
  (let ((index (info-index-lines files)))
    (with-output-to-string (out)
      (format out "Info 手册（~d 本）~%~%" (length files))
      (dolist (entry files)
        (format out "  ~a~%" (car entry)))
      (when index
        (format out "~%* 索引（手册 — 节点）：~%")
        (dolist (line index)
          (format out "  ~a — ~a~%" (car line) (cdr line))))
      (format out "~%RET 打开光标所在行的手册或索引里的节点。~%"))))

(defun info-search (nodes term)
  "NODES（((名字 . 正文) ...)）里含 TERM（大小写不敏感）的节点：((名字 . 命中行) ...)。"
  (let ((hits '()))
    (dolist (entry nodes)
      (let ((line (find-if (lambda (candidate)
                             (and term (plusp (length term))
                                  (search term candidate :test #'char-equal)))
                           (uiop:split-string (cdr entry)
                                              :separator '(#\Newline)))))
        (when line
          (push (cons (car entry) (string-trim '(#\Space #\Tab) line)) hits))))
    (nreverse hits)))

(defun info-search-text (manual term hits)
  "搜索结果页：每个命中一行 `  节点名 — 命中行`。"
  (with-output-to-string (out)
    (format out "Info 搜索：~a 里找 ~s（~d 处）~%~%" manual term (length hits))
    (dolist (hit hits)
      (format out "  ~a — ~a~%" (car hit) (cdr hit)))
    (when (null hits)
      (format out "  （没有匹配）~%"))
    (format out "~%RET 打开该节点。~%")))

(defun info-node-text (manual node nodes)
  "一本手册里 NODE 的正文：标题 + 正文 + 菜单。"
  (let ((entry (cdr (assoc node nodes :test #'string-equal))))
    (when entry
      (with-output-to-string (out)
        (format out "~a — ~a~a~%~%" manual node
                (make-string 3 :initial-element #\Space))
        (write-string entry out)))))

(defun info-line-target (line &key (mode :node))
  "把光标所在行解析成跳转目标：(:MANUAL 名) / (:NODE 名) / NIL。

目录模式（MODE :LISTING）只认缩进的手册名；节点模式认 `* 名字: …` 菜单行。"
  (let ((trimmed (string-trim '(#\Space #\Tab) line)))
    (cond
      ((or (zerop (length trimmed))
           (char= (char trimmed 0) #\*)
           (char= (char trimmed 0) #\=))
       (cond
         ((and (eq mode :node) (char= (char trimmed 0) #\*))
          (let* ((rest (string-trim " " (subseq trimmed 1)))
                 (colon (position #\: rest)))
            (when (and colon (plusp colon))
              (list :node (string-trim " " (subseq rest 0 colon))))))
         ((and (eq mode :listing) (char= (char trimmed 0) #\*))
          nil)
         (t nil)))
      ((eq mode :listing)
       (let ((dash (search " — " trimmed)))
         (if dash
             ;; 索引段：`手册 — 节点`
             (list :index
                   (string-trim " " (subseq trimmed 0 dash))
                   (string-trim " " (subseq trimmed (+ dash 3))))
             (list :manual (first (uiop:split-string trimmed :separator '(#\Space)))))))
      ((eq mode :search)
       (let ((dash (search " — " trimmed)))
         (when dash
           (list :node (string-trim " " (subseq trimmed 0 dash))))))
      (t nil))))

(defun info-show-document (document &key (title "*Info*"))
  "把只读 DOCUMENT 开在 Info 窗口里（复用已开的窗口）。"
  (let ((frame *info-window*))
    (if (and frame
             (member (with-noted-errors () (eikonal.clim:frame-state frame))
                     '(:enabled :shrunk)))
        (progn
          (eikonal.clim:raise-frame frame)
          (info-put-document frame document)
          frame)
        (setf *info-window*
              (eikonal.editor.surface:open-read-only-document-session
               document :title title :command-table 'info-table)))))

(defun info-put-document (frame document)
  "把 FRAME（Info 窗口）的内容换成 DOCUMENT。"
  (let ((session (with-noted-errors () (eikonal.editor.surface:document-surface-session
                                 (eikonal.editor.surface:document-surface-pane-of-frame frame)))))
    (when session
      (eikonal.editor.surface:document-surface-set-session
       (eikonal.editor.surface:document-surface-pane-of-frame frame)
       (eikonal.editor.surface:make-read-only-session document) :caret nil :scroll 0))))

(defun info-show-listing (&optional (frame eikonal.clim:*application-frame*))
  "显示 Info 目录（手册列表）。"
  (declare (ignore frame))
  (let ((files (info-manual-files)))
    (if (null files)
        (display-message "没有找到 Info 手册：看看 INFOPATH 或 /usr/share/info")
        (progn
          (setf *info-state* (list :mode :listing :files files))
          (info-show-document (doc:make-text-document
                               (info-listing-text files)))
          (display-message "Info：~d 本手册" (length files))))))

(defun info-open-manual (name)
  "按名字打开一本 Info 手册的第一个节点（Top）。"
  (let ((entry (find name (info-manual-files) :key #'car :test #'string-equal)))
    (unless entry
      (error "没有这本 Info 手册：~a" name))
    (let* ((nodes (info-file-nodes (cdr entry)))
           (top (or (assoc "Top" nodes :test #'string-equal)
                    (first nodes))))
      (unless top
        (error "这本手册没有节点：~a" name))
      (info-push-history)
      (setf *info-state* (list :mode :node :manual (car entry) :nodes nodes
                               :node (car top)))
      (info-show-node (car entry) (car top) :record nil))))

(defun info-show-node (manual node &key (record t))
  "显示 MANUAL 的 NODE；RECORD 为真时压后退栈。"
  (let ((nodes (getf *info-state* :nodes)))
    (unless (and manual nodes)
      (display-message "没有这本手册的节点。")
      (return-from info-show-node nil))
    (let ((entry (or (assoc node nodes :test #'string-equal)
                     (find node nodes :key #'car :test #'string-equal))))
      (if (null entry)
          (progn (display-message "没有这个节点：~a" node) nil)
          (progn
            (when record
              (info-push-history))
            (setf (getf *info-state* :manual) manual
                  (getf *info-state* :node) (car entry))
            (info-show-document (doc:make-text-document
                                 (info-node-text manual (car entry) nodes))
                                :title (format nil "*Info: ~a*" manual))
            t)))))

(defun info-goto-node (name)
  "在现在这本手册里跳到名字为 NAME 的节点。"
  (let ((manual (getf *info-state* :manual))
        (nodes (getf *info-state* :nodes)))
    (unless (and manual nodes)
      (display-message "现在不在节点里：先打开一本手册。")
      (return-from info-goto-node nil))
    (info-show-node manual name)))

(defun info-step-node (nodes current direction)
  "NODES 里 CURRENT 的前/后一个节点（DIRECTION 是 :next/:previous，回绕）。

纯函数：审计直接验，不必开窗口。"
  (let ((index (and nodes current
                    (position current nodes :key #'car :test #'string-equal))))
    (when (and nodes index)
      (nth (mod (+ index (if (eq direction :next) 1 -1)) (length nodes))
           nodes))))

(defun info-next-node (direction)
  "DIRECTION 是 :next/:previous 时按节点顺序走一步。"
  (let ((target (info-step-node (getf *info-state* :nodes)
                                (getf *info-state* :node)
                                direction)))
    (if target
        (info-goto-node (car target))
        (display-message "现在不在节点里。"))))

(defun info-follow ()
  "RET：目录行打开手册，菜单行打开节点。"
  (let* ((mode (getf *info-state* :mode))
         (pane (with-noted-errors ()
                 (eikonal.editor.surface:document-surface-pane-of-frame *info-window*)))
         (session (and pane (eikonal.editor.surface:document-surface-session pane)))
         (document (and session (base:session-document session))))
    (unless document
      (display-message "Info 窗口没有内容。")
      (return-from info-follow nil))
    (when (eq mode :search)
      (return-from info-follow (info-follow-search-result)))
    (let* ((caret (eikonal.editor.surface:document-surface-caret pane))
           (flat (eikonal.editor.surface:document-surface-flat-position document caret))
           (text (doc:document-plain-text document))
           (line-start (eikonal.editor.surface:document-surface-line-start-offset text flat))
           (line-end (or (position #\Newline text :start line-start)
                         (length text)))
           (line (subseq text line-start line-end))
           (target (info-line-target line :mode mode)))
      (case (first target)
        (:manual (info-open-manual (second target)))
        (:node (info-goto-node (second target)))
        (:index (info-show-node (second target) (third target)))
        (t (display-message "这一行没有可跟的东西。"))))))

(eikonal.clim:define-command-table info-table
  :inherit-from (document-surface-table global-table))

(eikonal.editor.base:define-command (com-info-back :name "Back to the previous Info node"
                                                   :command-table info-table) ()
  "Info 窗口里 l：回到上一个看过的节点。"
  (info-back))

(eikonal.editor.base:define-command (com-info-goto :name "Go to an Info node"
                                                   :command-table info-table) ()
  "Info 窗口里 g：问节点名并跳过去。"
  (let ((name (eikonal.editor.chat:read-minibuffer-line
               (eikonal.clim:frame-standard-input eikonal.clim:*application-frame*)
               "Info node: ")))
    (when (and name (plusp (length name)))
      (info-goto-node name))))

(defun info-follow-search-result ()
  "搜索结果页 RET：打开命中的节点。"
  (let* ((pane (with-noted-errors () (eikonal.editor.surface:document-surface-pane-of-frame *info-window*)))
         (session (and pane (eikonal.editor.surface:document-surface-session pane)))
         (document (and session (base:session-document session))))
    (when document
      (let* ((caret (eikonal.editor.surface:document-surface-caret pane))
             (flat (eikonal.editor.surface:document-surface-flat-position document caret))
             (text (doc:document-plain-text document))
             (line-start (eikonal.editor.surface:document-surface-line-start-offset text flat))
             (line-end (or (position #\Newline text :start line-start) (length text)))
             (target (info-line-target (subseq text line-start line-end)
                                       :mode :search)))
        (if (eq (first target) :node)
            (info-goto-node (second target))
            (display-message "这一行没有可跟的节点。"))))))

(eikonal.editor.base:define-command (com-info-search :name "Search the Info manual"
                                                     :command-table info-table) ()
  "Info 窗口里 i：问一个词，在现在这本手册的所有节点里找，列出命中。"
  (let* ((manual (getf *info-state* :manual))
         (nodes (getf *info-state* :nodes)))
    (cond
      ((null manual)
       (display-message "先打开一本手册（C-h i 里 RET）。"))
      (t
       (let ((term (eikonal.editor.chat:read-minibuffer-line
                    (eikonal.clim:frame-standard-input
                     eikonal.clim:*application-frame*)
                    "Info search: ")))
         (when (and term (plusp (length term)))
           (let ((hits (info-search nodes term)))
             (if (null hits)
                 (display-message "没有找到：~a" term)
                 (progn
                   (setf *info-state* (list :mode :search :manual manual
                                            :nodes nodes :hits hits :term term))
                   (info-show-document
                    (doc:make-text-document
                     (info-search-text manual term hits)))
                   (display-message "~d 处命中" (length hits)))))))))))

(eikonal.editor.base:define-command (com-info-quit :name "Quit Info"
                                                    :command-table info-table) ()
  "q：关掉 Info 窗口。"
  (let ((frame *info-window*))
    (if (and frame
             (member (with-noted-errors () (eikonal.clim:frame-state frame))
                     '(:enabled :shrunk)))
        (progn
          (with-noted-errors () (eikonal.clim:frame-exit frame))
          (setf *info-window* nil))
        (progn
          (setf *info-window* nil)
          (display-message "没有打开的 Info 窗口。")))))

(set-key 'info-follow 'info-table '((#\Return)))
(set-key 'com-info-quit 'info-table '((#\q)))
(set-key 'info-search 'info-table '((#\i)))
(set-key 'info-back 'info-table '((#\l)))
(set-key 'info-goto 'info-table '((#\g)))
(set-key 'info-next 'info-table '((#\n)))
(set-key 'info-previous 'info-table '((#\p)))

(eikonal.editor.base:define-command (com-info :name "Info manual list"
                                              :command-table global-table) ()
  "C-h i：列出 Info 手册。"
  (info-show-listing))

(eikonal.editor.base:define-command (com-info-follow :name "Follow this Info line"
                                                     :command-table info-table) ()
  "Info 窗口里 RET：打开光标所在行指向的手册或节点。"
  (info-follow))

(eikonal.editor.base:define-command (com-info-next :name "Next Info node"
                                                   :command-table info-table) ()
  "Info 窗口里 n：下一个节点。"
  (info-next-node :next))

(eikonal.editor.base:define-command (com-info-previous :name "Previous Info node"
                                                       :command-table info-table) ()
  "Info 窗口里 p：上一个节点。"
  (info-next-node :previous))

(eikonal.editor.base:define-user-command (info-open
                                          :name "Open an Info manual"
                                          :command-table global-table) ()
  "M-x info-open：问一本 Info 手册名并打开它的第一个节点。"
  (let ((name (eikonal.editor.chat:read-minibuffer-line
               (eikonal.clim:frame-standard-input eikonal.clim:*application-frame*)
               "Info manual: ")))
    (when (and name (plusp (length name)))
      (info-open-manual name))))

(set-key 'com-info 'global-table '((#\h :control) (#\i)))
