;;; 文件打开：缓冲区/树文档/原源码/路径分派（GB1：从 FILES.LISP 拆出）。
(cl:in-package #:eikonal.editor.base)

;;; ---------------------------------------------------------------------------
;;; 开
;;; ---------------------------------------------------------------------------

(defun find-buffer-for-object (object &optional (frame eikonal.clim:*application-frame*))
  "FRAME 里已经打开着 OBJECT 的那个标签页；没有就 NIL。"
  (let ((path (namestring (base:object-path object))))
    (find-if (lambda (buffer)
               (let ((filepath (with-noted-errors () (buffer-filepath buffer))))
                 (and filepath (equal (namestring filepath) path))))
             (eikonal.clim.esa.frame:buffers frame))))

(defun make-anchor-buffer (object &optional (frame eikonal.clim:*application-frame*))
  "给**目录**对象造一个「锚点标签页」用的缓冲区：名字取对象名（在 FRAME 里不重复），
filepath 记着那条目录，正文只有一行路径。

它只是个锚点 —— 不读什么、不列目录、不保存（目录没有「一份内容」）。文件标签页走
MAKE-FILE-BUFFER，正文是真读进来的。"
  (let ((buffer (base:make-text-buffer-from-string "")))
    (setf (eikonal.clim.esa.utils:name buffer) (unique-buffer-name frame (base:object-name object)))
    (setf (buffer-filepath buffer) (base:object-path object))
    (call-with-buffer-read-edits
     buffer
     (lambda ()
       (with-input-from-string
           (stream (format nil "~a~%" (namestring (base:object-path object))))
         (base:fill-buffer-from-stream (edit:point buffer) stream))))
    ;; 正文是这里造出来的（不是从盘上读的），所以对这块缓冲区来说「盘上那份」就是它。
    (base:note-buffer-saved buffer)
    buffer))

(defun make-file-buffer (object &optional (frame eikonal.clim:*application-frame*))
  "给**文件**对象造标签页：名字取文件名（在 FRAME 里不重复）、filepath 记那条路径、
正文从盘上读进来（.eikon 走文档，其余按 UTF-8 纯文本，见 READ-PATH-INTO-BUFFER）。

**filepath 要在读之前记上**：读的一侧（还有「改了没改」的判断、C-x C-s 存回哪儿）都是
照 filepath 认这块缓冲区是哪个文件的。

读完按文件类型选 major mode（见 BASE:FIND-MODE-FOR-PATHNAME）：显式 `-*- mode:`、
精确文件名、shebang、后缀，四选一；没有关联就保持没有模式（fundamental 行为）。"
  (let* ((path (base:object-path object))
         (mode (base:find-mode-for-pathname path))
         ;; DS1 P4：文件缓冲区一律 document 存储。:TEXT 是纯文本；
         ;; :DOCUMENT 的页面元素由 insert-document 写成节点（对象节点已支持），
         ;; 保存用 document-of-buffer 的 document 投影。
         (buffer (base:make-text-buffer-from-string "")))
    (setf (eikonal.clim.esa.utils:name buffer) (unique-buffer-name frame (base:object-name object)))
    (setf (buffer-filepath buffer) path)
    (let ((raw-source-p nil))
      (handler-case (read-path-into-buffer buffer path)
        (error (condition)
          ;; 坏页面：格式 reader 读不了（缺页头、解析错、冲突标记……）时别丢成一块
          ;; 空缓冲区 —— 源码还在盘上，按纯文本只读打开，让人先看见它；存回仍走原文件。
          (erase-buffer-document buffer)
          (call-with-buffer-read-edits
           buffer
           (lambda ()
             (with-open-file (in path :direction :input :external-format :utf-8)
               (base:fill-buffer-from-stream (edit:point buffer) in))))
          (setf (base:buffer-file-format buffer) :text
                (buffer-file-saved-p buffer) t
                (buffer-file-write-time buffer) (file-write-date path)
                (base:buffer-read-only-p buffer) t
                raw-source-p t)
          ; swallow-ok: the read-only fallback message is notification only; the raw-source buffer is already open
          (ignore-errors
            (display-message "~a 不是可读的页面（~a）；以纯文本只读打开"
                             (file-namestring path) condition))))
      (when mode
        (set-buffer-mode buffer
                         (if raw-source-p
                             (or (base:find-mode "text-mode") mode)
                             mode)
                         frame)))
    buffer))

(defvar *tree-document-frames* '()
  "路径 → 打开它的 document surface frame。同一个 tree 文档不重复开窗口。")

(defun live-tree-document-frame (path)
  (let ((frame (cdr (assoc (pathname path) *tree-document-frames*
                           :test #'equal))))
    (and frame
         (member (eikonal.clim:frame-state frame) '(:enabled :shrunk))
         frame)))

(defun tree-document-session-read-only-p (path document)
  "打开 tree 文档时的只读门：页面 header 或文件权限。"
  (or (base:document-read-only document)
      (not (file-writable-p path))))

(defun open-tree-document-path (path)
  "把一个已注册的 tree 文档打开成独立 document surface frame。

页面里的对象不进 buffer 行：格式的 reader 读页面、建节点；只读 header 进 session
的只读门。已经开着同一个路径就抬起来，不重复开。
"
  (let* ((path (pathname path))
         (object (base:make-object path :kind :file))
         (live (live-tree-document-frame path)))
    (if live
        (progn
          (eikonal.clim:raise-frame live)
          object)
        (let* ((format (base:document-format-for-path path))
               (document (base:tree-document-load path))
               (session (base:make-document-session
                         document
                         :mode (and format
                                    (base:find-mode
                                     (eikonal.file-io:document-format-mode-for-document
                                      format document)))
                         :backend :tree
                         :read-only (tree-document-session-read-only-p
                                     path document)))
               (frame (eikonal.editor.surface:open-document-session
                       session
                       :title (file-namestring path))))
          (setf *tree-document-frames*
                (acons path frame
                       (remove path *tree-document-frames*
                               :key #'car :test #'equal)))
          (display-message "打开：~a（document surface）" (namestring path))
          object))))

(defparameter *raw-source-max-characters* 2000000
  "OPEN-RAW-SOURCE 默认最多读多少字符；NIL 表示整份。

源码视图也是 document surface，会整篇排版：20MB 页面直接塞进去会 Heap exhausted
（2026-11-26）。默认 2M 字符已经够看清坏页面；超限页面只读预览会绑到 256K。完整
的窗口化源码视图归 EL1 P1。")

(defun read-source-preview (path limit)
  "读 PATH 的最多 LIMIT 个字符；返回 (values 文本 是否截断)。LIMIT 为 NIL 读整份。"
  (with-open-file (in path :direction :input :external-format :utf-8)
    (if limit
        (let ((text (make-string (1+ limit))))
          (let ((count (read-sequence text in)))
            (if (> count limit)
                (values (subseq text 0 limit) t)
                (values (subseq text 0 count) nil))))
        (let ((out (make-string-output-stream))
              (chunk (make-string 65536)))
          (loop for n = (read-sequence chunk in)
                while (plusp n)
                do (write-string chunk out :end n))
          (values (get-output-stream-string out) nil)))))

;;; EL1 P4：大文件只读分页。OPEN-RAW-SOURCE 的预览只是第 0 页；state 记在
;;; buffer 上（EQ 哈希），翻页用同一块只读缓冲区替换正文，永远不建 document。
(defparameter *source-pager-page-size* 65536
  "分页查看时每页最多字符数（预览页仍由 MAX-CHARACTERS 决定）。")

(defvar *source-pager-states* (make-hash-table :test #'eq))

(defun source-pager-state (buffer)
  (gethash buffer *source-pager-states*))

(defun (setf source-pager-state) (value buffer)
  (setf (gethash buffer *source-pager-states*) value))

(defun read-source-window (path offset limit)
  "从 PATH 的字符偏移 OFFSET 起读最多 LIMIT 个字符；返回 (values 文本 字符数)。"
  (with-open-file (in path :direction :input :external-format :utf-8)
    (let ((chunk (make-string 65536))
          (remaining (max 0 offset)))
      ;; 跳过 OFFSET 个字符：大文件页数很少，O(offset) 的扫描换来不猜 UTF-8 字节边界。
      (loop while (plusp remaining)
            for n = (read-sequence chunk in :end (min (length chunk) remaining))
            while (plusp n)
            do (decf remaining n))
      (let ((text (make-string (max 0 limit)))
            (count 0))
        (loop for n = (read-sequence text in :start count)
              while (plusp n)
              do (incf count n)
                 (when (>= count (length text)) (return)))
        (values (subseq text 0 count) count)))))

(defun source-pager-total-characters (state)
  "整个文件的字符数（首次调用扫描；结果缓存在 STATE 指到的 plist 之外由调用方保存）。"
  (or (getf state :total)
      (with-open-file (in (getf state :path) :direction :input
                                                :external-format :utf-8)
        (let ((chunk (make-string 65536))
              (total 0))
          (loop for n = (read-sequence chunk in)
                while (plusp n)
                do (incf total n))
          total))))

(defun source-pager-load-page (buffer start)
  "把 BUFFER 换成从字符偏移 START 开始的一页；返回实际读到的字符数。"
  (let* ((state (source-pager-state buffer))
         (path (getf state :path))
         (size (getf state :size)))
    (unless state
      (error "缓冲区 ~a 不是源码分页缓冲区。" (eikonal.clim.esa.utils:name buffer)))
    (multiple-value-bind (text count)
        (read-source-window path start size)
      (let ((read-only (base:buffer-read-only-p buffer)))
        (unwind-protect
             (progn
               (setf (base:buffer-read-only-p buffer) nil)
               (erase-buffer-document buffer)
               (call-with-buffer-read-edits
                buffer
                (lambda ()
                  (with-input-from-string (in text)
                    (base:fill-buffer-from-stream (edit:point buffer) in))))
               (edit:move-cursor-to-line (edit:point buffer) 0 0))
          (setf (base:buffer-read-only-p buffer) read-only)))
      (setf (source-pager-state buffer)
            (list :path path
                  :offset (+ start count)
                  :size size
                  :total (getf state :total)))
      (base:note-buffer-saved buffer)
      count)))

(defun open-raw-source (path &key (max-characters *raw-source-max-characters*) note)
  "坏页面/超大页面的逃生口：把 PATH 当纯文本只读打开。

`.eikon`/`.md` 解析失败或超过尺寸上限时不该只剩「打不开」一条路：源码还在盘上，
先让人看见它。只在原始缓冲区里显示，保存仍然走原文件（只读，避免把页面写坏）。
MAX-CHARACTERS 限制读入字符数（NIL 整份）；NOTE 是给用户的附加原因。"
  (let* ((object (base:make-object path :kind :file))
         (truncated-p nil)
         (buffer (or (find-buffer-for-object object)
                     (let ((buffer (base:make-text-buffer-from-string "")))
                       (setf (eikonal.clim.esa.utils:name buffer)
                             (unique-buffer-name nil (base:object-name object))
                             (buffer-filepath buffer) (base:object-path object)
                             (base:buffer-file-format buffer) :text)
                       (multiple-value-bind (text truncated)
                           (read-source-preview path max-characters)
                         (setf truncated-p truncated)
                         (call-with-buffer-read-edits
                          buffer
                          (lambda ()
                            (with-input-from-string (in text)
                              (base:fill-buffer-from-stream
                               (eikonal.text.editing:point buffer) in))))
                         (setf (buffer-file-saved-p buffer) t
                               (buffer-file-write-time buffer) (file-write-date path)))
                       (setf (base:buffer-read-only-p buffer) t)
                       buffer))))
    (when buffer
      (setf (source-pager-state buffer)
            (list :path path
                  :offset (length (base:buffer-text buffer))
                  :size *source-pager-page-size*
                  :total (and truncated-p nil)))
      (show-buffer buffer)
      (display-message
       "以纯文本只读打开 ~a~@[（~a）~]~@[；只显示前 ~d 字符~]~@[；M-x eikonal.editor.surface:source-pager-next-page 看下一段~]"
       (file-namestring path) note
       (and truncated-p max-characters) truncated-p))
    object))

(defun open-source-text-file (path format frame)
  "G6e：非规范格式文件按纯文本 source 模式打开（字节无损，无结构写回）。"
  (let* ((object (base:make-object path :kind :file))
         (buffer (or (find-buffer-for-object object)
                     (let ((buffer (base:make-text-buffer-from-string "")))
                       (setf (eikonal.clim.esa.utils:name buffer)
                             (unique-buffer-name frame (base:object-name object))
                             (buffer-filepath buffer) path
                             (base:buffer-file-format buffer) :text)
                       (call-with-buffer-read-edits
                        buffer
                        (lambda ()
                          (with-open-file (in path :direction :input
                                                   :external-format :utf-8)
                            (base:fill-buffer-from-stream
                             (eikonal.text.editing:point buffer) in))))
                       (setf (buffer-file-saved-p buffer) t
                             (buffer-file-write-time buffer) (file-write-date path))
                       buffer))))
    (when buffer
      (let ((mode (and format
                       (base:find-mode
                        (eikonal.file-io:document-format-source-mode format)))))
        (when mode (set-buffer-mode buffer mode frame)))
      (show-buffer buffer)
      (refresh-info-panes frame)
      (display-message "以 source 模式打开 ~a（非规范 Markdown）"
                            (file-namestring path)))
    object))

(defun %open-path (input)
  "按用户敲的路径 INPUT 打开一条路径：目录进 dired（dired 未加载时退回目录锚点
标签页）、文件把正文读进来。

已经开着就切过去。返回那个对象；路径不存在、或者读不出来就给 NIL。

**读不出来不许把错误放出去**：从命令里逃出去的错误进不了调试器，窗口会就此冻住
（同一机制见 CLOSE-BUFFER-TAB 的注释）。所以这里接住，在迷你缓冲里说一声。"
  (let* ((frame eikonal.clim:*application-frame*)
         (given (uiop:parse-native-namestring input))
         (absolute (if (uiop:absolute-pathname-p given)
                       given
                       (merge-pathnames given (uiop:getcwd))))
         (path (cond ((uiop:directory-exists-p absolute)
                      (uiop:ensure-directory-pathname absolute))
                     ((probe-file absolute))
                     (t nil))))
    (unless path
      (display-message "没有这个路径：~a" input)
      (return-from %open-path nil))
    ;; 打开/切到另一个页面之前，先把当前页的光标与滚动记下来；重新打开这个文件时
    ;; 直接回到这里（见 PAGE-POSITION.LISP）。
    (note-current-page-position frame)
    ;; 临时窗口（*Tabs* / *Chats*）盖在编辑窗格上时，打开路径也是新的页面动作：先退
    ;; 出临时窗口，否则新页会顶掉临时内容但恢复层还挂着，新页也不会入标签表。
    (when (and (fboundp '%temporary-window-of-frame)
               (%temporary-window-of-frame frame)
               (fboundp 'close-temporary-window))
      (close-temporary-window (%temporary-window-of-frame frame) frame))
    ;; 从 dired/临时页打开一个**文件**：先关掉临时页，恢复原来的 session 和布局，
    ;; 否则文件会顶掉临时页，但临时页状态还挂着，下一次 Esc 又把文件换回去。
    ;;
    ;; **顺序不能反**：CLOSE-TEMPORARY-DOCUMENT 会把打开前的布局装回来，包括
    ;; `:OLD-EDITOR-VISIBLE`。先 `SET-EDITOR-VISIBLE` 再关页，从「只聊天 → dired 页 →
    ;; C-x C-f 开文件」这条路上，关页会把编辑区重新藏起来，文件装进看不见的窗格。
    (when (and (not (base:directory-pathname-p path))
               (fboundp 'temporary-document-open-p)
               (temporary-document-open-p frame))
      (close-temporary-document frame))
    ;; 开窗默认只显示聊天面板；C-x C-f / C-M-o / dired 打开文件时必须把编辑区
    ;; 放出来，否则文件被装进一个看不见的窗格（2026-11-16 GUI 审查 §1.2）。
    (when (and (typep frame 'eikonal)
               (not (frame-editor-visible-p frame)))
      (set-editor-visible frame t))
    ;; 包登记了这种后缀的打开器（例如 PDF 页查看器）：交给它，不把二进制当文本读。
    ;; 打不开只报在迷你缓冲里，和普通文件同一套收尾。
    (let ((opener (and (not (base:directory-pathname-p path))
                       (base:find-file-opener-for-pathname path))))
      (when opener
        (handler-case
            (let ((result (funcall opener path)))
              (when result
                (refresh-info-panes frame)
                (return-from %open-path result)))
          (error (condition)
            (display-message "打不开 ~a：~a" (namestring path) condition)
            (return-from %open-path nil)))))
    ;; G6e：格式声明“非规范内容按纯文本 source 打开”时，先于 tree 分支。
    (let ((format (and (not (base:directory-pathname-p path))
                       (base:document-format-for-path path))))
      (when (and format
                 (eikonal.file-io:document-format-source-text-p format path))
        (return-from %open-path
          (open-source-text-file path format frame))))
    ;; 已注册的 tree 文档内容真相是 document tree：先走 document surface，
    ;; 不造普通文本标签页。核心不知道具体后缀；`.eikon` 由 eikon 包注册。
    (when (and (not (base:directory-pathname-p path))
               (base:tree-document-format-p path))
      ;; 解析失败时失败点上挂着 :open-source（见 OPEN-TREE-MAIN-SURFACE）；有恢复项就
      ;; 交给命令边界/选择器，没有才在这里报一句 —— handler-case 会先展开栈，restart
      ;; 那时候已经没了。
      (handler-bind ((error (lambda (condition)
                              (unless (find-restart :open-source condition)
                                (display-message "打不开 ~a：~a"
                                                      (namestring path) condition)
                                (return-from %open-path nil)))))
        (let ((result (eikonal.editor.surface:open-tree-main-surface path)))
          (refresh-info-panes frame)
          (return-from %open-path result))))
    ;; 目录进 dired（设计见 documentation/dired.md）：dired 未加载时保留旧的目录
    ;; 锚点标签页路径。
    (when (base:directory-pathname-p path)
      (let ((open (cond
                    ((and (typep frame 'eikonal)
                          (fboundp 'open-dired-page))
                     (symbol-function 'open-dired-page))
                    ((fboundp 'open-dired)
                     (symbol-function 'open-dired)))))
        (when open
          (let ((result (funcall open path)))
            (refresh-info-panes frame)
            (return-from %open-path result)))))
    (let* ((kind (if (base:directory-pathname-p path) :directory :file))
           (object (base:make-object path :kind kind))
           (buffer (or (find-buffer-for-object object)
                       (handler-case
                           (ecase kind
                             (:directory (make-anchor-buffer object))
                             (:file (make-file-buffer object)))
                         (error (condition)
                           (display-message "打不开 ~a：~a"
                                                 (namestring path) condition))))))
      (unless buffer
        (return-from %open-path nil))
      (show-buffer buffer)
      (refresh-info-panes frame)
      (display-message "打开：~a（~a）" (base:object-name object) (namestring path))
      object)))

(defun open-path (input)
  "打开 INPUT；若活动页原本是一张未改动的空 *scratch* 标签，成功后把它丢掉。
真正的路径分派在 %OPEN-PATH；这里只做“打开文件时不留空白 scratch”的收尾。"
  (let* ((frame eikonal.clim:*application-frame*)
         (scratch-tab (and (typep frame 'eikonal)
                           (let ((tab (frame-current-tab frame)))
                             (and tab (pristine-scratch-tab-p tab) tab)))))
    (multiple-value-prog1 (%open-path input)
      (when scratch-tab
        (discard-pristine-scratch-after-open scratch-tab frame)))))

;;; `eikonal FILE`：run.sh 把绝对路径放进 EIKONAL_OPEN_FILE。不存在的文件由
;;; GUI-LAYOUT 一开始就建成主窗格的未保存缓冲区；已存在/异常文件的兜底打开由
;;; GUI-COMMANDS 的 REDISPLAY-FRAME-PANES :after 调这里处理。
(defun open-new-startup-file (file frame)
  "给还不存在的 FILE 开一个未保存缓冲区（保存时才创建文件）。"
  (let* ((path (pathname file))
         (object (base:make-object path :kind :file))
         (buffer (make-new-buffer frame (file-namestring path)))
         (mode (base:find-mode-for-pathname path)))
    (setf (buffer-filepath buffer) path)
    (when mode (set-buffer-mode buffer mode frame))
    (when (and (typep frame 'eikonal)
               (not (frame-editor-visible-p frame)))
      (set-editor-visible frame t))
    (show-buffer buffer)
    (refresh-info-panes frame)
    (display-message "新文件：~a（C-x C-s 保存时创建）" file)
    object))

(defun open-startup-file (frame)
  "打开 EIKONAL_OPEN_FILE；文件由 run.sh 解析成绝对路径。"
  (unless *startup-file-opened-p*
    ;; 第一次重画可能早于 ADOPT-FRAME 装好主窗格。此时包打开器（PDF）会建出
    ;; 缓冲区却找不到可显示它的 frame，而打开标记又挡住了下一次重画。等主窗格
    ;; 就位再开；之后的重画会再来一次。
    (when (and frame (frame-main-surface-pane frame))
      (setf *startup-file-opened-p* t)
      (let ((file (uiop:getenv "EIKONAL_OPEN_FILE"))
            (eikonal.clim:*application-frame* frame))
        (when (and file (plusp (length file)))
          (handler-case
              (let ((result (if (probe-file file)
                                (open-path file)
                                (open-new-startup-file file frame))))
                (unless result
                  (let ((path (pathname file)))
                    (when (probe-file path)
                      (let ((format (base:document-format-for-path path)))
                        (setf result
                              (if (and format
                                       (plusp (with-open-file (in path
                                                                  :element-type
                                                                  '(unsigned-byte 8))
                                                (file-length in))))
                                  (open-source-text-file path format frame)
                                  (open-new-startup-file file frame)))))))
                result)
            (error (condition)
              (display-message "启动时打开 ~a 失败：~a" file condition)))))))
  frame)
;;; FM1-LEGACY: direct caret/point writes remain; see dev/cursor-writes.json.
