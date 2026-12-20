;;;; SK1.2：`.eikon` 里的 sketch 行内对象。
;;;;
;;;; 页面里只存**来源 + 类名 + 参数 + 盒 + fps + alt**，不存 Lisp 代码：
;;;;   (sketch "demos/wave.lisp" :class "WAVE" :width 480 :height 320 :fps 20 :params (:amplitude 80))
;;;; 打开文档不 load/eval；M-x sketch-run-at-point 显式确认后才 load 并播放。
;;;;
;;;; 动画走 document surface 已有的逐帧时钟：对象的 FRAME-TOKEN 是帧号，
;;;; TICK 钩子推进一步；绘制只重画对象那块矩形。
(cl:in-package #:eikonal.eikon)

;;; ---------------------------------------------------------------------------
;;; 对象
;;; ---------------------------------------------------------------------------

(defclass sketch-object ()
  ((path :initarg :path :initform nil :reader sketch-object-path
         :documentation "演示源码路径（写回 .eikon 的原样形式，通常相对文档目录）。")
   (%resolved-path :initform nil :reader %sketch-object-resolved-path
                   :documentation "创建时按 *DEFAULT-PATHNAME-DEFAULTS* 解出的绝对路径。")
   (class-name :initarg :class :initform nil :reader sketch-object-class-name
               :documentation "defsketch 的类名（字符串）；NIL 时由文件名推。")
   (width :initarg :width :initform 480 :accessor sketch-object-width)
   (height :initarg :height :initform 320 :accessor sketch-object-height)
   (fps :initarg :fps :initform 20 :accessor sketch-object-fps)
   (params :initarg :params :initform nil :accessor sketch-object-params)
   (alt :initarg :alt :initform nil :accessor sketch-object-alt)
   (snapshot-frame :initarg :snapshot-frame :initform 0
                   :accessor sketch-object-snapshot-frame)
   ;; 运行状态只属于 view；不写进文档。
   (%instance :initform nil :accessor sketch-object-instance)
   (%failure :initform nil :accessor sketch-object-failure)
   (%paused :initform nil :accessor sketch-object-paused-p)
   (%focused :initform nil :accessor sketch-object-focused-p))
  (:documentation
   "文档里的演示动画对象。惰性：没有 INSTANCE 时画占位，不执行任何代码。"))

(defmethod eikonal.document:document-object-kind ((object sketch-object))
  (declare (ignore object))
  :sketch)

(api:register-document-object-kind :sketch
                                   :package "eikonal.eikon"
                                   :capability :inline.object
                                   :documentation "sketch 演示动画对象：按帧重画盒内内容。")

(defun sketch (path &key class width height fps params alt snapshot-frame)
  "`.eikon` 页面构造器：造一个 sketch 对象（不加载代码）。

PATH 是演示文件路径（相对文档目录）；CLASS 是 defsketch 的类名（字符串），
缺省由文件名推。PARAMS 是 plist，运行后按 initarg 设进实例。"
  (make-instance 'sketch-object
                 :path path
                 :class class
                 :width (or width 480)
                 :height (or height 320)
                 :fps (or fps 20)
                 :params params
                 :alt alt
                 :snapshot-frame (or snapshot-frame 0)))

(defmethod initialize-instance :after ((object sketch-object) &key &allow-other-keys)
  ;; PATH 保持原样（写回 .eikon 用相对路径）；另外记一份按创建时
  ;; *DEFAULT-PATHNAME-DEFAULTS* 解出的绝对路径，运行时不依赖进程 cwd。
  (let ((path (slot-value object 'path)))
    (when (and path (stringp path))
      (setf (slot-value object '%resolved-path)
            (namestring
             (merge-pathnames (pathname path)
                              (uiop:ensure-directory-pathname
                               (or *default-pathname-defaults* #p"./")))))))
  object)

(defmethod print-object ((object sketch-object) stream)
  (print-unreadable-object (object stream :type t)
    (format stream "~s ~@[~s~] ~dx~d~@[ ~s~]"
            (sketch-object-path object) (sketch-object-class-name object)
            (sketch-object-width object) (sketch-object-height object)
            (sketch-object-alt object))))

;;; ---------------------------------------------------------------------------
;;; 载入 / 播放
;;; ---------------------------------------------------------------------------

(defun sketch-object-running-p (object)
  (let ((instance (sketch-object-instance object)))
    (and instance (eikonal.sketch:sketch-running-p instance))))

(defun %sketch-class-name-from-path (path)
  "文件名去扩展名、大写成类名：demos/wave.lisp → \"WAVE\"。"
  (when path
    (string-upcase (pathname-name (pathname path)))))

(defun %find-sketch-class (name &optional package-name)
  "按字符串名找 defsketch 生成的类；可限定包名。"
  (when (and name (plusp (length name)))
    (let* ((name (string-upcase name))
           (packages (if package-name
                         (list (find-package (string-upcase package-name)))
                         (list-all-packages)))
           (found '()))
      (dolist (package packages)
        (when package
          (multiple-value-bind (symbol status) (find-symbol name package)
            (when (and symbol (member status '(:internal :external)))
              (let ((class (find-class symbol nil)))
                (when (and class
                           ; swallow-ok: sketch 当前 buffer/path 探测与 focus 消息回落；草图数据不受影响
                           (ignore-errors
                            (subtypep (class-name class) 'eikonal.sketch:sketch)))
                  (pushnew class found)))))))
      (car found))))

(defun %sketch-source-directory (object)
  "对象路径相对哪个目录：当前文档所在目录，没有则 *DEFAULT-PATHNAME-DEFAULTS*。"
  ; swallow-ok: sketch 当前 buffer/path 探测与 focus 消息回落；草图数据不受影响
  (let* ((document (ignore-errors (api:current-buffer)))
         ; swallow-ok: sketch 当前 buffer/path 探测与 focus 消息回落；草图数据不受影响
         (pathname (and document (ignore-errors (eikonal.document:document-pathname document)))))
    (or (and pathname (uiop:pathname-directory-pathname pathname))
        (uiop:ensure-directory-pathname *default-pathname-defaults*))))

(defun sketch-object-resolved-path (object)
  "运行时要加载的绝对路径：优先创建时解析的那份，其次按当前文档目录再解一次。"
  (or (%sketch-object-resolved-path object)
      (let ((path (sketch-object-path object)))
        (and path (merge-pathnames (pathname path) (%sketch-source-directory object))))))

(defun %sketch-reset-instance (instance)
  (eikonal.sketch:sketch-reset instance)
  instance)

(defun sketch-object-run (object &key (load t) (confirm t))
  "加载并开始播放 OBJECT；已经运行时只恢复到第 0 帧。返回 OBJECT。

LOAD 真且路径存在时 `load` 一份源码（先确认）；已注册的类已存在时也可以不 load。"
  (setf (sketch-object-failure object) nil
        (sketch-object-paused-p object) nil)
  (handler-case
      (let* ((path (sketch-object-resolved-path object))
             (class-name (or (sketch-object-class-name object)
                             (%sketch-class-name-from-path path)))
             (do-load (and load path (probe-file path))))
        (when (and do-load confirm)
          (let ((answer (eikonal.clim:accept
                         'string
                         :prompt (format nil "加载并运行 ~a 里的 Lisp？(yes/no)"
                                         (namestring path))
                         :default "no")))
            (unless (member answer '("yes" "y" "是") :test #'string-equal)
              (setf (sketch-object-failure object) "没有确认运行。")
              (return-from sketch-object-run object))))
        (when do-load
          (load path :verbose nil :print nil))
        (let ((class (%find-sketch-class class-name)))
          (unless class
            (error "找不到 defsketch 类 ~s；先加载 ~a 或检查 :class。"
                   class-name (and path (namestring path))))
          (let ((instance (make-instance class
                                         :width (sketch-object-width object)
                                         :height (sketch-object-height object)
                                         :fps (sketch-object-fps object))))
            (eikonal.sketch:sketch-set-params instance (sketch-object-params object))
            (setf (sketch-object-instance object) instance
                  (sketch-object-failure object) nil
                  (sketch-object-paused-p object) nil)
            (%sketch-reset-instance instance)
            ;; `:snapshot-frame N'：从第 0 帧跑 setup，再推进 N 帧停在那一帧
            ;; （导出/演示想从中间开始时用；不影响文档格式）。
            (when (plusp (sketch-object-snapshot-frame object))
              (eikonal.sketch:sketch-image-frame
               instance :frame (sketch-object-snapshot-frame object))))))
    (error (condition)
      (setf (sketch-object-failure object) (format nil "~a" condition))
      (setf (sketch-object-instance object) nil)
      (setf (sketch-object-paused-p object) nil)))
  object)

(defun sketch-object-pause (object)
  "暂停 OBJECT 的自动推进；鼠标/键盘仍然有效。返回是否真的暂停了。"
  (let ((instance (sketch-object-instance object)))
    (when (and instance (eikonal.sketch:sketch-running-p instance))
      (eikonal.sketch:sketch-pause instance)
      (setf (sketch-object-paused-p object) t)
      t)))

(defun sketch-object-resume (object)
  "继续播放；返回是否真的恢复了。"
  (let ((instance (sketch-object-instance object)))
    (when (and instance (eikonal.sketch:sketch-running-p instance))
      (eikonal.sketch:sketch-resume instance)
      (setf (sketch-object-paused-p object) nil)
      t)))

(defun sketch-object-reset (object)
  "回到第 0 帧重跑 setup；没有实例时重新运行。"
  (let ((instance (sketch-object-instance object)))
    (if instance
        (progn
          (setf (sketch-object-paused-p object) nil)
          (%sketch-reset-instance instance))
        (sketch-object-run object :confirm nil))
    object))

(defun sketch-object-stop (object)
  "停止播放并丢掉实例；回到惰性占位。文档内容不变。"
  (setf (sketch-object-instance object) nil
        (sketch-object-failure object) nil
        (sketch-object-paused-p object) nil
        (sketch-object-focused-p object) nil)
  object)

;;; ---------------------------------------------------------------------------
;;; 行内对象协议
;;; ---------------------------------------------------------------------------

(defmethod api:inline-object-p ((object sketch-object))
  (declare (ignore object))
  t)

(defmethod api:inline-object-metrics ((object sketch-object) stream)
  (declare (ignore stream))
  (values (sketch-object-width object) (sketch-object-height object) 0))

(defun %sketch-placeholder-text (object)
  (cond
    ((sketch-object-failure object) (sketch-object-failure object))
    ((sketch-object-path object)
     (format nil "sketch 未运行：M-x sketch-run-at-point（~a）"
             (file-namestring (sketch-object-path object))))
    (t "sketch 未运行：M-x sketch-run-at-point")))

(defun %draw-sketch-placeholder (object stream x y ascent)
  (let* ((width (sketch-object-width object))
         (height (sketch-object-height object))
         (top (- y ascent))
         (ink (if (sketch-object-failure object)
                  (eikonal.clim:make-rgb-color 0.75 0.25 0.25)
                  (eikonal.clim:make-rgb-color 0.55 0.55 0.58))))
    (eikonal.clim:draw-rectangle* stream x top (+ x width) (+ top height)
                                  :filled nil :ink ink)
    (eikonal.clim:draw-line* stream x top (+ x width) (+ top height)
                             :ink ink)
    (eikonal.clim:draw-line* stream x (+ top height) (+ x width) top
                             :ink ink)
    (let ((text (%sketch-placeholder-text object)))
      (eikonal.clim:draw-text* stream text (+ x 8) (+ top 20)
                               :ink ink))
    (when (sketch-object-alt object)
      (eikonal.clim:draw-text* stream (sketch-object-alt object)
                               (+ x 8) (+ top 38) :ink ink))))

(defmethod api:draw-inline-object ((object sketch-object) stream x y ascent)
  "画当前帧：有实例就交给 eikonal.sketch，否则画惰性占位。"
  (let ((instance (sketch-object-instance object))
        (width (sketch-object-width object))
        (height (sketch-object-height object))
        (top (- y ascent)))
    (if (and instance (null (sketch-object-failure object)))
        (eikonal.sketch:render-sketch-frame instance stream x top width height)
        (%draw-sketch-placeholder object stream x y ascent))
    ;; 焦点框：2px 的强调色内框，画在对象自己的内容之上。
    (when (and (sketch-object-focused-p object)
               (null (sketch-object-failure object)))
      (eikonal.clim:draw-rectangle* stream x top (+ x width) (+ top height)
                                    :filled nil
                                    :line-style (eikonal.clim:make-line-style
                                                 :thickness 2)
                                    :ink (eikonal.clim:make-rgb-color 0.20 0.55 0.95)))))

;; 聚焦的 demo 自己画光标/内容，编辑器不要在上面再压一个方块光标。
(defmethod api:inline-object-caret-p ((object sketch-object) pane)
  (declare (ignore pane))
  (sketch-object-focused-p object))

(eikonal.clim:define-presentation-type sketch-object-type () :inherit-from t)

(defmethod api:inline-object-presentation-type ((object sketch-object))
  (declare (ignore object))
  'sketch-object-type)

(defmethod api:insert-document-object (buffer cursor (object sketch-object))
  (api:insert-nodes-at-cursor buffer cursor
                              (list (api:make-inline-object object)))
  :object)

;;; 动画时钟：帧号是 token，TICK 推进一帧。

(defmethod api:animated-inline-object-p ((object sketch-object))
  (sketch-object-running-p object))

(defmethod api:animated-inline-object-frame-token ((object sketch-object))
  (let ((instance (sketch-object-instance object)))
    (if instance
        (eikonal.sketch:sketch-frame instance)
        0)))

(defmethod api:animated-inline-object-next-delay ((object sketch-object))
  (let ((instance (sketch-object-instance object)))
    (when (and instance
               (eikonal.sketch:sketch-running-p instance)
               (not (eikonal.sketch:sketch-paused-p instance)))
      (/ 1.0 (max 1 (sketch-object-fps object))))))

(defmethod api:animated-inline-object-tick ((object sketch-object))
  (let ((instance (sketch-object-instance object)))
    (when (and instance (null (sketch-object-failure object)))
      (eikonal.sketch:sketch-tick instance)
      (when (eikonal.sketch:sketch-failure instance)
        (setf (sketch-object-failure object)
              (eikonal.sketch:sketch-failure instance))))
    object))

;;; ---------------------------------------------------------------------------
;;; 键盘焦点（SK1.4）
;;; ---------------------------------------------------------------------------
;;;
;;; 焦点状态挂在 view-state 的包私有槽里（和 eikonal.math 的公式编辑同一机制），
;;; 会话命令表用一个注册的 provider 接管：焦点活着且光标还在这个 sketch 上时返回
;;; `SKETCH-KEYS-TABLE'，否则 NIL。光标一离开对象（或 demo 停掉）表自然不再生效，
;;; 不需要命令白名单。

(defparameter +sketch-focus-state-key+ :eikonal.sketch.focus
  "view-state 包里放 sketch 焦点状态的键。")

(defstruct (sketch-focus-state (:constructor make-sketch-focus-state (object)))
  object)

(defun sketch-focus-state-of (view-state)
  (and view-state
       (api:view-state-package-state view-state +sketch-focus-state-key+)))

(defun sketch-object-caret-on-p (object session)
  "SESSION 的光标是否解析到 OBJECT 这个行内对象节点。"
  (let* ((document (and session (api:session-document session)))
         (view-state (and session (api:session-view-state session)))
         (caret (and view-state (api:view-state-caret view-state)))
         (path (and caret (eikonal.document:document-position-path caret)))
         (node (and document path
                    (eikonal.document:document-node-at-path document path))))
    (and node
         (eq (eikonal.document:node-kind node) :inline-object)
         (eq (eikonal.document:node-object node) object))))

(defun sketch-focus-active-p (session)
  "这个会话现在是否由某个 sketch 接管键：状态在、demo 在跑、光标还在对象上。"
  (let* ((focus (and session (sketch-focus-state-of
                              (api:session-view-state session))))
         (object (and focus (sketch-focus-state-object focus))))
    (and object
         (sketch-object-running-p object)
         (sketch-object-caret-on-p object session))))

(defun sketch-focused-object (&optional (session (api:current-document-session)))
  (let* ((focus (and session (sketch-focus-state-of
                              (api:session-view-state session))))
         (object (and focus (sketch-focus-state-object focus))))
    (and object
         (sketch-focus-active-p session)
         object)))

(defun sketch-object-focus (object &optional pane &key session)
  "把键盘焦点交给 OBJECT（键盘输入进 SKETCH-KEYS-TABLE）。

PANE 给出时按它找 session；测试/无窗口路径可以直接给 SESSION。"
  (let* ((session (or session
                      (and pane
                           (eikonal.editor.surface:document-surface-session pane))
                      (api:current-document-session)))
         (view-state (and session (api:session-view-state session))))
    (when view-state
      (setf (api:view-state-package-state view-state +sketch-focus-state-key+)
            (make-sketch-focus-state object))
      (setf (sketch-object-focused-p object) t))
    object))

(defun sketch-object-blur (object &key session)
  "撤销 OBJECT 的键盘焦点；文档内容不变。"
  (let* ((session (or session (api:current-document-session)))
         (view-state (and session (api:session-view-state session)))
         (focus (and view-state (sketch-focus-state-of view-state))))
    (when (and focus (eq (sketch-focus-state-object focus) object))
      (setf (api:view-state-package-state view-state +sketch-focus-state-key+) nil))
    (setf (sketch-object-focused-p object) nil))
  object)

(defun %sketch-focus-provider (session)
  "会话命令表 provider：焦点活着就接管，否则 NIL。

顺手清掉死状态（对象被删/停播/光标离开）：问「该用哪张表」不创建编辑上下文，
但把失效的视图状态收回是安全的。"
  (let* ((view-state (and session (api:session-view-state session)))
         (focus (and view-state (sketch-focus-state-of view-state))))
    (cond
      ((null focus) nil)
      ((sketch-focus-active-p session) 'sketch-keys-table)
      (t
       (let ((object (sketch-focus-state-object focus)))
         (setf (api:view-state-package-state view-state +sketch-focus-state-key+) nil)
         (when object (setf (sketch-object-focused-p object) nil)))
       nil))))

(eval-when (:load-toplevel :execute)
  (api:register-session-command-table-provider #'%sketch-focus-provider))

;;; ---------------------------------------------------------------------------
;;; 焦点表
;;; ---------------------------------------------------------------------------

(eikonal.clim:define-command-table sketch-keys-table
  ;; 用编辑器的表当底：没绑的键（C-x / M-x 前缀等）照旧落回编辑器，不会把编辑器
  ;; 锁死。C-c / C-g 按作者口径也归 sketch，下面显式绑。
  :inherit-from (eikonal.editor.base:text-editing-table))

(defun %sketch-focus-message (text &rest arguments)
  ; swallow-ok: sketch 当前 buffer/path 探测与 focus 消息回落；草图数据不受影响
  (ignore-errors
    (eikonal.clim.esa.minibuffer:display-message text arguments)))

(defun %sketch-send-key (key &optional modifiers)
  (let ((object (sketch-focused-object)))
    (when object
      (let ((instance (sketch-object-instance object)))
        (when instance
          (eikonal.sketch:sketch-handle-key instance key
                                            :state :press
                                            :modifiers modifiers))))
    object))

(defun %sketch-send-text (character)
  (let* ((object (sketch-focused-object))
         (instance (and object (sketch-object-instance object))))
    (when instance
      (eikonal.sketch:sketch-handle-text instance character)
      (eikonal.sketch:sketch-handle-key
       instance
       (intern (string-upcase (string character)) :keyword)
       :state :press
       :modifiers nil))
    object))

(api:define-internal-command (com-sketch-text
                              :name "Send a character to the sketch"
                              :command-table sketch-keys-table)
    ((character t))
  (let ((object (%sketch-send-text character)))
    (when object
      (api:refresh-current-pane eikonal.clim:*application-frame*))))

(api:define-internal-command (com-sketch-key
                              :name "Send a key to the sketch"
                              :command-table sketch-keys-table)
    ((key t) (modifiers t))
  (let ((object (%sketch-send-key key modifiers)))
    (when object
      (api:refresh-current-pane eikonal.clim:*application-frame*))))

(api:define-internal-command (com-sketch-exit
                              :name "Leave the sketch keyboard focus"
                              :command-table sketch-keys-table)
    ()
  (let ((object (sketch-focused-object)))
    (when object
      (sketch-object-blur object)
      (api:refresh-current-pane eikonal.clim:*application-frame*)
      (%sketch-focus-message "已退出 sketch 键位。"))))

(defun %bind-sketch-key (gesture command &rest arguments)
  "把一个 GESTURE（字符、关键字或 (字符 修饰…)）绑到 sketch 表。
KEY 参数是一个**按键序列**，所以这里把 GESTURE 包成单元素表再交给 BIND-KEY；
直接 APPLY 会把它摊成多个参数。"
  (apply #'eikonal.editor.base:bind-key 'sketch-keys-table
         (list gesture) command arguments))

;; 可打印字符：on-text + 合成的 on-key。
(loop for code from 32 to 126
      for character = (code-char code)
      do (eikonal.editor.base:bind-key 'sketch-keys-table (list character)
                                       'com-sketch-text character))

;; 方向/翻页/编辑键。
(loop for (gesture key) in '((:left :left) (:right :right)
                             (:up :up) (:down :down)
                             (:home :home) (:end :end)
                             (:pageup :pageup) (:pagedown :pagedown)
                             (:backspace :backspace) (:delete :delete)
                             (:return :return) (:tab :tab) (:insert :insert))
      do (%bind-sketch-key (list gesture) 'com-sketch-key key nil))

(loop for index from 1 to 12
      for key = (intern (format nil "F~d" index) :keyword)
      do (%bind-sketch-key (list key) 'com-sketch-key key nil))

;; C-a … C-z（C-x 留给编辑器的 C-x 前缀）、C-0…C-9、C-空格。
(loop for code from 97 to 122
      for character = (code-char code)
      unless (char= character #\x)
        do (%bind-sketch-key (list character :control)
                             'com-sketch-key
                             (intern (string-upcase (string character)) :keyword)
                             '(:control)))
(loop for code from 48 to 57
      for character = (code-char code)
      do (%bind-sketch-key (list character :control)
                           'com-sketch-key
                           (intern (string-upcase (string character)) :keyword)
                           '(:control)))
(%bind-sketch-key (list #\Space :control) 'com-sketch-key :space '(:control))

;; M-<char>（M-x 留给编辑器前缀）。
(loop for code from 32 to 126
      for character = (code-char code)
      unless (char= character #\x)
        do (%bind-sketch-key (list character :meta)
                             'com-sketch-key
                             (intern (string-upcase (string character)) :keyword)
                             '(:meta)))

;; Esc 退出焦点。
(%bind-sketch-key (list #\Escape) 'com-sketch-exit)

;;; ---------------------------------------------------------------------------
;;; 焦点命令
;;; ---------------------------------------------------------------------------

(api:define-user-command (sketch-focus-at-point
                          :name "Give the sketch at point the keyboard focus"
                          :command-table api:global-table) ()
  "把键盘交给光标处的 sketch；Esc 退出。"
  (let ((object (sketch-object-at-point)))
    (cond
      ((null object) (%sketch-focus-message "光标处没有 sketch。"))
      ((not (sketch-object-running-p object))
       (%sketch-focus-message "sketch 没有在运行：先 M-x sketch-run-at-point。"))
      (t
       (sketch-object-focus object)
       (api:refresh-current-pane eikonal.clim:*application-frame*)
       (%sketch-focus-message "sketch 键位：Esc 退出（C-x / M-x 仍归编辑器）。")))))

(api:define-user-command (sketch-blur
                          :name "Take the keyboard focus away from the sketch"
                          :command-table api:global-table) ()
  (let ((object (sketch-focused-object)))
    (if object
        (progn
          (sketch-object-blur object)
          (api:refresh-current-pane eikonal.clim:*application-frame*)
          (%sketch-focus-message "sketch 失去键盘焦点。"))
        (%sketch-focus-message "当前没有聚焦的 sketch。"))))

;;; ---------------------------------------------------------------------------
;;; 鼠标（SK1.3）
;;; ---------------------------------------------------------------------------
;;;
;;; 只有正在运行、且 demo 真的声明了鼠标方法的对象才收指针；其余点击仍走普通
;;; 光标/选区。坐标由核心换算成对象局部像素（y 向下），这里只转发。

(defmethod api:inline-object-mouse-p ((object sketch-object))
  (let ((instance (sketch-object-instance object)))
    (and instance
         (null (sketch-object-failure object))
         (eikonal.sketch:sketch-wants-mouse-p instance))))

(defmethod api:inline-object-hover-p ((object sketch-object))
  (let ((instance (sketch-object-instance object)))
    (and instance
         (null (sketch-object-failure object))
         (eikonal.sketch:sketch-wants-hover-p instance))))

(defmethod api:inline-object-mouse-down ((object sketch-object) pane x y button)
  (let ((instance (sketch-object-instance object)))
    (when instance
      (sketch-object-focus object pane)
      (eikonal.sketch:sketch-handle-down instance x y :button button)
      t)))

(defmethod api:inline-object-mouse-move ((object sketch-object) pane x y)
  (let ((instance (sketch-object-instance object)))
    (when instance
      (eikonal.sketch:sketch-handle-move instance x y
                                         :button :left :pressed t)
      t)))

(defmethod api:inline-object-mouse-up ((object sketch-object) pane x y button)
  (let ((instance (sketch-object-instance object)))
    (when instance
      (eikonal.sketch:sketch-handle-up instance x y :button button)
      t)))

(defmethod api:inline-object-hover ((object sketch-object) pane x y)
  (declare (ignore pane))
  (let ((instance (sketch-object-instance object)))
    (when instance
      (eikonal.sketch:sketch-handle-hover instance x y :inside t)
      t)))

(defmethod api:inline-object-pointer-leave ((object sketch-object) pane)
  (declare (ignore pane))
  (let ((instance (sketch-object-instance object)))
    (when instance
      (eikonal.sketch:sketch-handle-hover instance 0 0 :inside nil)))
  nil)

;;; ---------------------------------------------------------------------------
;;; .eikon 写回
;;; ---------------------------------------------------------------------------

(defmethod make-load-form ((object sketch-object) &optional environment)
  (declare (ignore environment))
  `(sketch ,(api:document-value-form (sketch-object-path object))
           :class ,(api:document-value-form (sketch-object-class-name object))
           :width ,(sketch-object-width object)
           :height ,(sketch-object-height object)
           :fps ,(sketch-object-fps object)
           ,@(when (sketch-object-params object)
               (list :params `(quote ,(sketch-object-params object))))
           ,@(when (sketch-object-alt object)
               (list :alt (api:document-value-form (sketch-object-alt object))))
           ,@(when (and (sketch-object-snapshot-frame object)
                        (plusp (sketch-object-snapshot-frame object)))
               (list :snapshot-frame (sketch-object-snapshot-frame object)))))

;;; ---------------------------------------------------------------------------
;;; 命令
;;; ---------------------------------------------------------------------------

(defun sketch-object-at-point (&optional (buffer (api:current-buffer)))
  "光标处的 sketch 对象，或 NIL。"
  (let ((item (and buffer (api:item-at-point buffer))))
    (and (typep item 'sketch-object) item)))

(api:define-user-command (sketch-insert
                          :name "Insert a sketch animation"
                          :command-table api:global-table) ()
  "插入一个 sketch 演示对象；文件相对当前文档目录。"
  (handler-case
      (let* ((path (eikon-read-line "Sketch file" ""))
             (class (eikon-read-line "Class name (blank = from file)" "")))
        (when (zerop (length path))
          (error "路径是空的。"))
        (eikon-insert-node
         (api:make-inline-object
          (sketch path :class (if (zerop (length class)) nil class))))
        (api:refresh-current-pane eikonal.clim:*application-frame*)
        (mini:display-message "已插入 sketch：~a（M-x sketch-run-at-point 播放）" path))
    (error (condition)
      (mini:display-message "没有插入 sketch：~a" condition))))

(api:define-user-command (sketch-run-at-point
                          :name "Run the sketch at point"
                          :command-table api:global-table) ()
  "加载并播放光标处的 sketch（会先确认文件路径）。"
  (let ((object (sketch-object-at-point)))
    (if (null object)
        (mini:display-message "光标处没有 sketch。")
        (progn
          (sketch-object-run object)
          (api:refresh-current-pane eikonal.clim:*application-frame*)
          (if (sketch-object-failure object)
              (mini:display-message "sketch 没有运行：~a"
                                    (sketch-object-failure object))
              (mini:display-message "sketch 开始播放。"))))))

(api:define-user-command (sketch-pause-at-point
                          :name "Pause the sketch at point"
                          :command-table api:global-table) ()
  (let ((object (sketch-object-at-point)))
    (cond ((null object) (mini:display-message "光标处没有 sketch。"))
          ((sketch-object-pause object)
           (api:refresh-current-pane eikonal.clim:*application-frame*)
           (mini:display-message "sketch 已暂停。"))
          (t (mini:display-message "sketch 没有在运行。")))))

(api:define-user-command (sketch-resume-at-point
                          :name "Resume the sketch at point"
                          :command-table api:global-table) ()
  (let ((object (sketch-object-at-point)))
    (cond ((null object) (mini:display-message "光标处没有 sketch。"))
          ((sketch-object-resume object)
           (api:refresh-current-pane eikonal.clim:*application-frame*)
           (mini:display-message "sketch 继续播放。"))
          (t (mini:display-message "sketch 没有在运行。")))))

(api:define-user-command (sketch-reset-at-point
                          :name "Reset and restart the sketch at point"
                          :command-table api:global-table) ()
  (let ((object (sketch-object-at-point)))
    (if (null object)
        (mini:display-message "光标处没有 sketch。")
        (progn
          (sketch-object-reset object)
          (api:refresh-current-pane eikonal.clim:*application-frame*)
          (if (sketch-object-failure object)
              (mini:display-message "sketch 没有运行：~a"
                                    (sketch-object-failure object))
              (mini:display-message "sketch 从第 0 帧重新开始。"))))))

(api:define-user-command (sketch-stop-at-point
                          :name "Stop the sketch at point"
                          :command-table api:global-table) ()
  (let ((object (sketch-object-at-point)))
    (if (null object)
        (mini:display-message "光标处没有 sketch。")
        (progn
          (sketch-object-stop object)
          (api:refresh-current-pane eikonal.clim:*application-frame*)
          (mini:display-message "sketch 已停止；再运行用 M-x sketch-run-at-point。")))))

;;; 页面构造器（EF1 §3.6）。
(eval-when (:load-toplevel :execute)
  (eikonal.page:define-page-operator 'sketch
                                     :provider :eikonal.eikon
                                     :documentation "造一个 sketch 演示动画对象。"))
