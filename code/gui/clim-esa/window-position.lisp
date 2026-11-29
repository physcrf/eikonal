;;; 窗口在屏幕上的位置：记住上次的位置，下次启动把窗口开回原处。
;;;
;;; 用户 2026-10-16 要求：「以后启动的时候，面板放现在这个位置」。面板（整幅窗口）被搬到
;;; 哪儿是个**本机状态**；2026-11-06 用户又要求把它收进 `~/.eikonal.d/config.lisp`，
;;; 不再单占一个 `window-position.lisp`。
;;;
;;; 落盘形状是 config.lisp 里的一行注释：
;;;
;;;   ;;; eikonal-window-position: (:x 236 :y 133)
;;;
;;; 以 `+WINDOW-POSITION-MARKER+` 开头的行就是唯一真相：读的时候扫这一行，写的时候只替换
;;; 这一行，别的内容逐字不动。写成注释而不是可执行形式，是因为 config.lisp 是用户手写的
;;; Lisp（也可能正开在编辑器里）：编辑器回写时不该参与求值，也不该冒写坏用户代码的险；
;;; 注释行即使被改坏，最坏也只是读回 NIL、照旧交给窗口管理器摆。
;;;
;;; **只在退出时写一次**：config.lisp 不是高频状态文件，拖动窗口时每秒重写一份用户配置
;;; 既吵又危险（同步目录里更明显）。进程被强杀时最多丢这一次的位移。
;;;
;;; 老版本把位置放在状态目录的 window-position.lisp（`EIKONAL_STATE_DIR` 或
;;; `~/.eikonal.d/`）。那份还在就继续读，升级后第一次启动仍回到原处；成功写进
;;; config.lisp 之后把它删掉。
;;;
;;; **恢复**分两道，原因是本机实测：只走 CLIM 的 frame 几何（`:LEFT` / `:TOP` →
;;; `ADOPT-FRAME-PANES` 里的 `MOVE-AND-RESIZE-SHEET`）时，窗口在**显示之前**就被摆到目标，
;;; 而窗口管理器会按标题栏再补一道偏移（本机每次都多往下约 74 像素），于是重启一次漂一点、
;;; 直到被工作区底边夹住；只等窗口显示出来再摆，窗口又会先从窗口管理器的默认位置跳过去。
;;; 所以先交给几何槽让窗口**显示时就靠近**目标，再由 `WINDOW-CONFIGURATION-EVENT` 那一层在
;;; 显示后精确摆一次（`MOVE-AND-RESIZE-SHEET`，最多两次，不到位就认了现实位置）。这时拿到
;;; 的是客户端坐标，正是 `SDL_GetWindowPosition` 报的那一套，存进去的是它、拿出来的也是它，
;;; 稳定不动。
;;;
;;; **记录**走 SDL2 后端的 `WINDOW-CONFIGURATION-EVENT`：窗口每被搬动一次，后端就拿
;;; `SDL_GetWindowPosition` 查一遍、把这个事件发给顶层 sheet，事件的 native region 就是
;;; 新的窗口矩形。挂一个 `:AFTER` 方法把左上角记下来即可；如果还有一笔「启动时要摆回的
;;; 位置」，也在这时摆一次（见 RESTORE-WINDOW-POSITION-AT-STARTUP）。
;;;
;;; 写仍然**原子替换**（临时文件 + rename）：状态目录在本机是坚果云同步目录，不能让同步
;;; 客户端看到半截文件。写不进去只 warning，绝不挡开窗或退出；读不回来就当没存过。
;;;
;;; **没验到的**：显示器布局变了之后那个坐标可能落在屏幕外。现在只把存下的位置原样交给
;;; 窗口位置那一层，没有拿当前屏幕尺寸去夹（拿屏幕尺寸要在 frame 建好之前问 port，这一版
;;; 没做）。

(cl:in-package #:eikonal.editor.base)

;;; ---------------------------------------------------------------------------
;;; config.lisp 里那一行
;;; ---------------------------------------------------------------------------

(defparameter +window-position-marker+ ";;; eikonal-window-position:"
  "config.lisp 里窗口位置那一行的前缀；行尾跟着 `(:X X :Y Y)` 的 plist。")

(defvar *window-position-file* nil
  "窗口位置写进哪份用户初始化文件；EIKONAL 读完初始化文件后设成实际读的那一份。

NIL 时回落到 `INIT-FILE-PATHNAME`（`~/.eikonal.d/config.lisp`）。")

(defparameter +legacy-window-position-file-name+ "window-position.lisp"
  "老版本的落盘文件名；只为升级时读一次、迁移完删掉，见文件头。")

(defvar *window-position* nil
  "最近一次从窗口事件听来的位置 `(X Y)`；还没听到任何窗口事件时是 NIL。")

(defvar *window-position-target* nil
  "启动时要摆回的位置 `(X Y)`；摆到了（或被窗口管理器夹住、放弃）就清成 NIL。")

(defvar *window-position-target-tries* 0
  "已经为 *WINDOW-POSITION-TARGET* 搬过几次；防着窗口管理器不认账时来回搬。")

(defun window-position-pathname ()
  "窗口位置写在哪份用户初始化文件里：实际读的那份，没读过就是首选路径。"
  (or *window-position-file* (init-file-pathname)))

(defun legacy-window-position-pathname ()
  "老版本的落盘文件：状态目录下的 window-position.lisp。"
  (merge-pathnames +legacy-window-position-file-name+
                   (eikonal.chat:chat-state-directory)))

(defun window-position-line (position &optional chat-column-width)
  "POSITION（`(X Y)`）在 config.lisp 里的那一行。

可选地把聊天列宽也写进同一个 plist（`:CHAT-WIDTH`）：它是拖动分界线的结果，和窗口位置
一样属于「本机上次的样子」，没必要再占一行。老版本的行没有这个键，照旧能读。"
  (if (and chat-column-width (plusp chat-column-width))
      (format nil "~a (:x ~d :y ~d :chat-width ~d)"
              +window-position-marker+ (first position) (second position)
              chat-column-width)
      (format nil "~a (:x ~d :y ~d)"
              +window-position-marker+ (first position) (second position))))

(defun window-position-line-p (line)
  "LINE 是不是窗口位置那一行（只认行首的标记）。"
  (let ((marker +window-position-marker+))
    (and (<= (length marker) (length line))
         (string= marker line :end2 (length marker)))))

(defun parse-window-position-form (form)
  "从 `(:X X :Y Y)` 里取 `(X Y)`；不是两个整数就给 NIL。"
  (when (listp form)
    (let ((x (getf form :x))
          (y (getf form :y)))
      (when (and (integerp x) (integerp y))
        (list x y)))))

(defun parse-chat-column-width-line (line)
  "从窗口位置行里读聊天列宽（`:CHAT-WIDTH`）；没有、坏了、不合理都给 NIL。

不要求 :X/:Y 也完好 —— 位置坏了不影响宽度这一项单独可用。"
  (when (window-position-line-p line)
    (handler-case
        (let* ((*read-eval* nil)
               (*package* (find-package :keyword))
               (form (read-from-string line nil nil
                                       :start (length +window-position-marker+)))
               (width (and (listp form) (getf form :chat-width))))
          (and (integerp width) (plusp width) (< width 100000)
               width))
      (error () nil))))

(defun parse-window-position-line (line)
  "从 config.lisp 的窗口位置行里读出 `(X Y)`；那行坏了给 NIL。

只 READ 标记后面那一个 form（`*READ-EVAL*` 关掉），不碰文件里其余内容。"
  (when (window-position-line-p line)
    (handler-case
        (parse-window-position-form
         (let ((*read-eval* nil)
               (*package* (find-package :keyword)))
           (read-from-string line nil nil :start (length +window-position-marker+))))
      (error () nil))))

(defun read-config-window-position ()
  "扫当前初始化文件里的窗口位置行；没有、读不动、那行坏了都给 NIL。"
  (let ((path (window-position-pathname)))
    (when (probe-file path)
      (handler-case
          (with-open-file (in path :direction :input :external-format :utf-8)
            (loop for line = (read-line in nil nil)
                  while line
                  for position = (parse-window-position-line line)
                  when position return position))
        (error (condition)
          (warn "读 ~a 里的窗口位置出错，这次照旧摆窗口：~a" path condition)
          nil)))))

(defun read-legacy-window-position ()
  "读老版本的 window-position.lisp（`(:X X :Y Y)`）；没有/坏了给 NIL。"
  (let ((path (legacy-window-position-pathname)))
    (when (probe-file path)
      (handler-case
          (with-open-file (in path :direction :input :external-format :utf-8)
            (parse-window-position-form
             (let ((*read-eval* nil)
                   (*package* (find-package :keyword)))
               (read in nil nil))))
        (error (condition)
          (warn "窗口位置读不回来，这次照旧摆窗口：~a" condition)
          nil)))))

(defun read-chat-column-width ()
  "读回上次拖出来的聊天列宽；没有就给 NIL（用默认 *CHAT-PANEL-WIDTH*）。"
  (let ((path (window-position-pathname)))
    (when (probe-file path)
      (handler-case
          (with-open-file (in path :direction :input :external-format :utf-8)
            (loop for line = (read-line in nil nil)
                  while line
                  for width = (parse-chat-column-width-line line)
                  when width return width))
        (error () nil)))))

(defun read-window-position ()
  "读回上次记住的窗口位置 `(X Y)`。

先看 config.lisp，再看老版本的 window-position.lisp（升级迁移用）。都没有、读不动、
内容不对都给 NIL —— 这一次就照旧交给窗口管理器摆，下次搬完还会再存。"
  (or (read-config-window-position)
      (read-legacy-window-position)))

(defun replace-window-position-line (text line)
  "把 TEXT 里第一条窗口位置行换成 LINE，返回新文本和「有没有变」。

TEXT 的其余字节原样保留（包括末尾有没有换行）；旧版本留下的重复行只留一条；没有就
在末尾补一行。"
  (let* ((lines (uiop:split-string text :separator '(#\Newline)))
         (seen-p nil)
         (out '()))
    (dolist (old lines)
      (if (window-position-line-p old)
          (unless seen-p
            (push line out)
            (setf seen-p t))
          (push old out)))
    (unless seen-p
      ;; TEXT 以换行结尾时 SPLIT-STRING 会多给一个空串：插在它前面，别多出一行空白；
      ;; 空文件则自己补一个换行，新建出来的 config.lisp 也以换行结尾。
      (cond ((null out)
             (push line out)
             (push "" out))
            ((string= (first out) "")
             (setf out (list* "" line (rest out))))
            (t
             (push line out))))
    (let ((new (format nil "~{~a~^~%~}" (nreverse out))))
      (values new (not (string= new text))))))

(defun delete-legacy-window-position-file ()
  "迁移完成：删掉老版本的 window-position.lisp；删不掉只当没这回事。"
  (let ((path (legacy-window-position-pathname)))
    (when (probe-file path)
      (with-noted-errors () (delete-file path)))))

(defun restore-window-position-at-startup (position)
  "记下启动时要摆回的窗口位置（`(X Y)` 或 NIL），等窗口显示出来再摆（见文件头）。

返回 POSITION，方便调用方把它当一条普通配置读。"
  (setf *window-position-target* position
        *window-position-target-tries* 0
        ;; 窗口一直没动时，退出那一次也要有机会把老文件迁进 config.lisp。
        *window-position* position)
  position)

(defun write-window-position (position chat-column-width)
  "把 POSITION（`(X Y)`）和 CHAT-COLUMN-WIDTH 写进窗口位置行，返回文件有没有真的改动。

只替换那一行，别的内容逐字保留；原子替换交给 BASE:CALL-WITH-ATOMIC-OUTPUT-FILE
（同目录临时文件 + rename，保留权限位、跟随符号链接，见 base/file-io-write.lisp）。
写成功后顺手删掉老版本的 window-position.lisp；写不进去只 warning 一声。"
  (let ((path (window-position-pathname))
        (line (window-position-line position chat-column-width)))
    (handler-case
        (let ((old (if (probe-file path)
                       (uiop:read-file-string path :external-format :utf-8)
                       "")))
          (multiple-value-bind (new changed-p)
              (replace-window-position-line old line)
            (when changed-p
              (base:call-with-atomic-output-file
               path
               (lambda (out) (write-string new out))))
            (delete-legacy-window-position-file)
            changed-p))
      (error (condition)
        (warn "窗口位置记不下来（下次开机回到旧位置）：~a" condition)
        nil))))

(defun save-window-position ()
  "把当前窗口位置与聊天列宽写进 config.lisp；值没变就不动。返回写没写。"
  (when *window-position*
    (let* ((frame (and (boundp 'eikonal.clim:*application-frame*)
                       eikonal.clim:*application-frame*))
           (width (and frame (typep frame 'eikonal)
                       (frame-chat-column-width frame))))
      (write-window-position *window-position* width))))

(defun flush-window-position ()
  "退出前把窗口位置写进 config.lisp（见 GUI.LISP 的 EIKONAL）。"
  (save-window-position))

(defun note-window-position (x y)
  "SDL 报告窗口左上角搬到了 (X, Y)：记住，退出时再落盘。

拖动时每个像素一条事件，但 config.lisp 是用户手写的文件，不在拖动过程中反复重写
（见文件头）。位置真的变了才记（缩放窗口也会发这个事件，但左上角没变）。"
  (unless (equal (list x y) *window-position*)
    (setf *window-position* (list x y))))

(defmethod eikonal.clim:handle-event :after
    ((sheet t) (event eikonal.clim:window-configuration-event))
  ;; 只有带窗口的顶层 sheet 会收到这个事件；认一下 frame，别把别的窗口的位置记到 eikonal
  ;; 头上（本进程目前只有一个 eikonal frame，但方法挂宽一点更稳）。
  (let ((frame (with-noted-errors () (eikonal.clim:pane-frame sheet)))
        (moved-p nil))
    (when (typep frame 'eikonal)
      (multiple-value-bind (x y x2 y2)
          (eikonal.clim:bounding-rectangle*
           (eikonal.clim:window-event-native-region event))
        ;; 窗口显示出来之后才摆启动时记下的位置：这时的坐标是客户端坐标，与存盘的那套一致
        ;; （见文件头）。搬过两次还不认账就放弃 —— 屏幕布局变了或者被工作区夹住时，再搬只
        ;; 会来回跳。
        (when *window-position-target*
          (destructuring-bind (target-x target-y) *window-position-target*
            (cond ((and (= x target-x) (= y target-y))
                   (setf *window-position-target* nil))
                  ((>= *window-position-target-tries* 2)
                   (setf *window-position-target* nil))
                  (t
                   (incf *window-position-target-tries*)
                   (setf moved-p t)
                   (eikonal.clim:move-and-resize-sheet sheet target-x target-y
                                                       (- x2 x) (- y2 y))))))
        ;; **搬走之前那个位置不算数**：它是窗口管理器给的起点（见 GUI.LISP 的 :LEFT /
        ;; :TOP 那一道），既不是用户要的、记下来还会在退出前覆盖掉存好的那份。摆完等新的
        ;; 事件报真实位置再记。
        (unless moved-p
          (note-window-position x y))))))
