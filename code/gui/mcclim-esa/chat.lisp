;;; 聊天面板：编辑器窗口右侧常驻的一块，与文本编辑并排（Trae 的构型）。
;;;
;;; 三件事定下了这个文件的样子：
;;;
;;;   1. **面板是 climacs frame 自己的两个窗格**，不是独立的 frame。原来那一套
;;;      （CHAT-FRAME：自己的窗口、自己的顶层循环、自己的线程）没了 —— 聊天与文本编辑
;;;      同处一个窗口，右边聊天、左边编辑。
;;;   2. **一块面板，它跟着当前标签页走**：每个标签页按自己的锚点目录牵一条会话
;;;      （见 BUFFER-CHAT-SESSION 与 CHAT 的 CHAT-ANCHOR-FOR-PATH），切标签就换它显示
;;;      的那条。挂在同一个目录下的标签页共享同一条对话 —— 那就是「打开某目录的 AI
;;;      之后，再打开它下面（或子目录下面）的文件，聊天框继承最上级那个 AI」。另外，
;;;      随回合带给模型的还有**当前页面**那块还没落盘缓冲区的正文，别的标签页不传
;;;      （见 CURRENT-PAGE-CONTEXT）。
;;;   3. **回合在别的线程上跑**。dsh 这个移植里回合是同步的（没有事件循环，见 dsh 的
;;;      log.md §4.4），在编辑器线程上跑就等于把**整个编辑器**冻住 —— 比原来冻一个
;;;      独立窗口更糟。所以：先记下用户那条并立刻重画，把真正阻塞的那一半丢到另一个
;;;      线程，回来再重画一次（见 SEND-CHAT-MESSAGE）。
;;;
;;; 输入走编辑器的命令循环，而**按键去哪张表查是每轮重新求值的**
;;; （`FRAME:FIND-APPLICABLE-COMMAND-TABLE`，见 gui.lisp 与 esclados 的顶层循环：
;;; `(COMMAND-TABLE FRAME:APPLICABLE-COMMAND-TABLE)` 就在循环体里）。所以「点面板那一行
;;; 就能直接打字」是这样做的：面板的输入行被点中时把一个开关打开，命令循环从下一轮起
;;; 就去查 CHAT-INPUT-TABLE —— 那张表把可打印字符绑到「往聊天输入行里追加一个字」。
;;;
;;; 这棵树里 `READ-GESTURE` 读的那串事件是整个 frame 共享的（不是每个窗格一份），所以
;;; 不能给输入行另起一个读取线程 —— 实测那样做时聊天会把打字全吃掉、编辑器一个字都
;;; 收不到。唯一的读取者是命令循环，这里只是换一下它查哪张表。
(cl:in-package #:eikonal.clim.base)

;;; ---------------------------------------------------------------------------
;;; 面板上的两个窗格
;;; ---------------------------------------------------------------------------

;;; 对话面板。它混 PANE-MIXIN（与文本窗格一样）：frame 的 EXECUTE-FRAME-COMMAND :AFTER
;;; 会把刚执行的命令记到当前窗格上，而那个写入口只有 PANE-MIXIN 有 —— 不混的话每条命令
;;; 都会报 NO-APPLICABLE-METHOD。
;;;
;;; :INCREMENTAL-REDISPLAY NIL 是**故意**的：重画时 McCLIM 会先把窗格清掉再调显示函数
;;; （见 mcclim 的 REDISPLAY.LISP 与 PANE-NEEDS-REDISPLAY），于是显示函数只要把整段
;;; 对话按顺序写一遍就行，不用自己做增量。
(defclass chat-transcript-pane (pane:pane-mixin eikonal.clim:application-pane) ()
  (:default-initargs
   :background eikonal.clim:+white+
   :text-style *info-pane-text-style*
   :end-of-line-action :wrap
   :display-function 'display-chat-transcript
   :display-time :command-loop
   :incremental-redisplay nil))

;;; 输入行。与编辑器的迷你缓冲同一类（同样的字号、同样一行高）：平时显示一句提示，
;;; 按 C-M-R 之后由 READ-MINIBUFFER-LINE 在同一行上画提示与已打的字。
(defclass chat-input-pane (mini:minibuffer-pane) ()
  (:default-initargs
   :text-style *minibuffer-pane-text-style*
   :height *status-pane-height*
   :max-height *status-pane-height*
   :min-height *status-pane-height*
   :display-function 'display-chat-input
   :display-time :command-loop
   :incremental-redisplay nil))

;;; ---------------------------------------------------------------------------
;;; 画一段对话
;;; ---------------------------------------------------------------------------

(defun chat-session-label (session)
  "这条对话管着哪儿：它的锚点目录（后端就拿它当工作目录）。"
  (let ((anchor (chat:chat-session-anchor session)))
    (if anchor
        (namestring anchor)
        "（没有锚点）")))

(defun chat-message-label (message)
  "一条消息前面的那个词，按它的种类来。"
  (case (chat:chat-message-kind message)
    (:reasoning "思考：")
    (:tool-call "工具：")
    (:tool-result (if (chat:chat-message-error-p message) "工具报错：" "工具结果："))
    (:error "出错：")
    (t (if (eq (chat:chat-message-role message) :user) "你：" "dsh："))))

(defun chat-message-ink (message)
  "一条消息用什么颜色画：错误是红的，过程（思考、工具）是灰的，正文是黑的。"
  (case (chat:chat-message-kind message)
    (:error eikonal.clim:+red+)
    ((:reasoning :tool-call :tool-result) eikonal.clim:+gray+)
    (t eikonal.clim:+black+)))

(defun chat-message-text-style (message)
  "用户那条用粗体，与回答分开；别的都随窗格默认样式。"
  (if (eq (chat:chat-message-role message) :user)
      (eikonal.clim:make-text-style :fix :bold *font-size*)
      *info-pane-text-style*))

(defun chat-draw-message (pane message)
  "把一条消息写进 PANE：一行前缀 + 正文，正文里的换行照原样保留。"
  (eikonal.clim:with-text-style (pane (chat-message-text-style message))
    (eikonal.clim:with-drawing-options (pane :ink (chat-message-ink message))
      (format pane "~a~a~%" (chat-message-label message)
              (string-right-trim '(#\Newline #\Return)
                                 (chat:chat-message-text message))))))

(defun display-chat-transcript (frame pane)
  "把这一块面板的整段对话画出来（重画前 McCLIM 已经清过窗格）。"
  (declare (ignore frame))
  (let* ((frame (eikonal.clim:pane-frame pane))
         (session (and (typep frame 'climacs) (frame-chat-session frame))))
    (if (null session)
        (format pane "还没有对话。C-M-O 打开一个目录或文件，它的 AI 就接到这里。~%~%")
        (let ((messages (chat:chat-session-messages session)))
          (format pane "后端：~a    AI 管着：~a~%"
                  (chat:chat-backend-name (chat:chat-session-backend session))
                  (chat-session-label session))
          (when (eq (chat:chat-session-state session) :running)
            (format pane "（回合进行中……）~%"))
          (format pane "~%")
          (dolist (message messages)
            (chat-draw-message pane message))))))

(defun refresh-chat-transcript (frame)
  "让对话面板重画一次。"
  (let ((pane (frame-chat-transcript frame)))
    (when (and pane (eikonal.clim:sheet-grafted-p pane))
      (eikonal.clim:redisplay-frame-pane frame pane :force-p t))))

;;; ---------------------------------------------------------------------------
;;; 会话：按当前标签页的对象（锚点目录）取
;;; ---------------------------------------------------------------------------
;;;
;;; 一个目录一条会话，会话由 CHAT 的登记表按锚点去重。标签页到会话这一跳分两步：
;;; 「这个标签页是哪个对象」由 BUFFER-OBJECT 从 filepath 读出来（见 gui.lisp），
;;; 「这个对象该挂哪条会话」交给 CHAT-ANCHOR-FOR-PATH（目录挂自己，文件继承最靠根的
;;; 祖先会话）。所以本层不用自己攒任何会话表。

(defun buffer-anchor (buffer)
  "BUFFER 这个标签页的 AI 锚点目录。

有 filepath 就按它是目录还是文件算（目录对象挂它自己，文件对象按继承规则找最靠根的
祖先会话）；没有 filepath 的临时缓冲区挂在进程当前目录下。"
  (let ((object (buffer-object buffer)))
    (if object
        (chat:chat-anchor-for-path (base:object-path object) (base:object-kind object))
        (uiop:ensure-directory-pathname (uiop:getcwd)))))

(defun buffer-chat-session (buffer)
  "BUFFER 这个标签页的那条会话：按它的锚点目录取（同一个锚点共享同一条对话）。"
  (chat:chat-session-for-anchor (buffer-anchor buffer)))

;;; ---------------------------------------------------------------------------
;;; 当前页面的正文：随回合带给 AI 的那一块
;;; ---------------------------------------------------------------------------
;;;
;;; 两条门槛，缺一不附：
;;;
;;;   1. **只有当前页面**（PRESENT-BUFFER）那一块。别的标签页的正文一律不传给 AI ——
;;;      会话有可能被好几块标签页共用（挂在同一个锚点目录下），但那不代表它们的正文该
;;;      一起送出去。
;;;   2. 只有**还没落盘**的缓冲区（没有 filepath 的那种）。落了盘的标签页在这棵树里只是
;;;      一个锚点，正文只有一行路径，没什么可送的；AI 要看盘上那份就自己读（它的工作目录
;;;      就是锚点目录）。
;;;
;;; 空白正文也不附。附上去之后由 CHAT 的 CHAT-ATTACH-CONTEXT 去重（同一段不重复堆进
;;; 会话历史）。

(defun buffer-text (buffer)
  "BUFFER 的全部正文，一个字符串。行与行之间补上换行 —— cluffer 的一行不含换行符。"
  (let ((text (eikonal.cluffer:buffer (edit:point buffer))))
    (with-output-to-string (s)
      (loop for index from 0 below (eikonal.cluffer:line-count text)
            for line = (eikonal.cluffer:find-line text index)
            do (when (plusp index) (write-char #\Newline s))
               (loop for item across (eikonal.cluffer:items line)
                     do (format s "~a" item))))))

(defun current-page-context (frame)
  "当前页面那一块要随回合带给 AI 的正文；不该附就给 NIL。

返回两个值：正文与它的名字（写在给模型的那句话里）。判定见本节开头那两条门槛。"
  (let ((buffer (frame:present-buffer frame)))
    (when buffer
      (when (null (ignore-errors (buf:filepath buffer)))
        (let ((text (buffer-text buffer)))
          (when (plusp (length (string-trim '(#\Space #\Tab #\Newline #\Return) text)))
            (values text (utils:name buffer))))))))

;;; ---------------------------------------------------------------------------
;;; 读一行、发出去
;;; ---------------------------------------------------------------------------

(defun read-minibuffer-line (pane prompt)
  "在 PANE 上读一整行（先显示 PROMPT）：可打印字符累积、退格删一个、Return 结束。

每读一个手势就把整行重画一遍（窗格只有一行，重画最省事也最不会错）。返回读到的字符串
（可能是空的 —— 调用方自己决定空串算取消还是算别的）。结束时不擦提示：调用方接着
`MINI:DISPLAY-MESSAGE` 之类会自己擦。

**这是本树里读「自由文本」的唯一一条路**，谁要提示用户敲一段文字都用它。理由见文件头
那段：CLIM 的 `ACCEPT` 在迷你缓冲上不可用（走命令循环会把调用它的那次 Return 漏成
「空输入」而插进默认值的打印形式，不走命令循环则每次都在内部报
『The function COMMON-LISP:STREAM is undefined』）。

**只能在命令里调**（也就是在编辑器的命令循环线程上）：它读的那串事件是**整个 frame
共享的**，另起一个线程去读就会和命令循环抢键 —— 实测聊天面板的读取线程把打字全吃掉了，
编辑器一个字都没收到。"
  (let ((chars (make-array 0 :adjustable t :fill-pointer 0)))
    (flet ((redraw ()
             (eikonal.clim:window-clear pane)
             (format pane "~a~a" prompt (coerce chars 'string))
             (finish-output pane)))
      (redraw)
      (loop
        (let ((gesture (eikonal.clim:read-gesture :stream pane)))
          (cond
            ;; Return／Newline 两种字符都当结束：`ACTIVATION-GESTURE-P` 对**裸字符**手势
            ;; 未必认得（它内部走 EVENT-MATCHES-GESTURE-NAME-P，而那个对裸字符不可靠 ——
            ;; esclados 的输入层注释里记着同一件事），所以自己再判一次。少了这一判，
            ;; 打字进去、按 Return 不结束（实测：消息发不出去）。
            ((or (eikonal.clim:activation-gesture-p gesture)
                 (and (characterp gesture)
                      (or (char= gesture #\Return) (char= gesture #\Newline))))
             (return (coerce chars 'string)))
            ((and (characterp gesture)
                  (or (char= gesture #\Backspace) (char= gesture #\Rubout)))
             (when (plusp (fill-pointer chars))
               (decf (fill-pointer chars))
               (redraw)))
            ((and (characterp gesture) (graphic-char-p gesture))
             (vector-push-extend gesture chars)
             (redraw))))))))

;;; ---------------------------------------------------------------------------
;;; 输入行：点进去就能打字（Trae 的输入框）
;;; ---------------------------------------------------------------------------
;;;
;;; 一个字一个字地收，而不是「提示一行、等回车」：`CHAT-INPUT-TABLE` 把可打印字符绑到
;;; COM-CHAT-INSERT，而那张表只在输入行**被点中**（或按了 C-M-R）时才是命令循环查的表。
;;; Return 发出、Escape 退出、点一下文本区也退出。

(defun chat-input-redraw (frame)
  "让输入行重画一次。"
  (let ((pane (frame-chat-input frame)))
    (when (and pane (eikonal.clim:sheet-grafted-p pane))
      (eikonal.clim:redisplay-frame-pane frame pane :force-p t))))

(defun chat-input-insert (frame char)
  "把一个字符接到输入行的尾巴上。"
  (setf (frame-chat-input-text frame)
        (concatenate 'string (frame-chat-input-text frame) (string char)))
  (chat-input-redraw frame))

(defun chat-input-backspace (frame)
  "删掉输入行最后一个字符。"
  (let ((text (frame-chat-input-text frame)))
    (when (plusp (length text))
      (setf (frame-chat-input-text frame) (subseq text 0 (1- (length text))))
      (chat-input-redraw frame))))

(defun chat-input-activate (frame)
  "进输入行：命令循环从下一轮起查 CHAT-INPUT-TABLE。
已经在里面就不动已打的字（点第二下不该把话擦掉）。"
  (unless (frame-chat-input-active frame)
    (setf (frame-chat-input-text frame) ""))
  (setf (frame-chat-input-active frame) t)
  (chat-input-redraw frame))

(defun chat-input-deactivate (frame)
  "交回编辑器：命令循环重新去查缓冲区当前模式那张表。"
  (when (frame-chat-input-active frame)
    (setf (frame-chat-input-active frame) nil)
    (setf (frame-chat-input-text frame) "")
    (chat-input-redraw frame)))

(defun chat-input-submit (frame)
  "把输入行上的那句发出去（空的不发），清空之后**留在输入行里**接着写。"
  (let ((text (frame-chat-input-text frame)))
    (setf (frame-chat-input-text frame) "")
    (unless (zerop (length (string-trim '(#\Space #\Tab) text)))
      (send-chat-message frame text))
    (chat-input-redraw frame)))

(defun display-chat-input (frame pane)
  "输入行：正在写就画「Message: 已打的字」，没在写就画一句提示。"
  (declare (ignore frame))
  (let* ((frame (eikonal.clim:pane-frame pane))
         (session (and (typep frame 'climacs) (frame-chat-session frame)))
         (active (and (typep frame 'climacs) (frame-chat-input-active frame))))
    (cond
      ((null session)
       (format pane "C-M-O 打开一个目录或文件，AI 就接到这个标签页上"))
      (active
       ;; 铺一条淡黄底色：一眼看出字现在会打到哪里去（纯 +YELLOW+ 太扎眼）。
       (eikonal.clim:draw-rectangle* pane 0 0
                                     (eikonal.clim:bounding-rectangle-width pane)
                                     (eikonal.clim:bounding-rectangle-height pane)
                                     :filled t
                                     :ink (eikonal.clim:make-rgb-color 1.0 0.97 0.78))
       (format pane "Message: ~a" (frame-chat-input-text frame)))
      ((eq (chat:chat-session-state session) :running)
       (format pane "（等回答……）"))
      (t
       (format pane "点这一行或按 C-M-R 就能写一条，回车发出")))))

(defmethod eikonal.clim:handle-event ((pane chat-input-pane)
                                      (event eikonal.clim:pointer-button-press-event))
  "点输入行就进去写。"
  (declare (ignore event))
  (chat-input-activate (eikonal.clim:pane-frame pane)))

(defmethod eikonal.clim:handle-event :before
    ((pane text-pane) (event eikonal.clim:pointer-button-press-event))
  "点文本区就把输入行交回去（与 Trae 一样：点哪儿就谁收字）。"
  (declare (ignore event))
  (let ((frame (eikonal.clim:pane-frame pane)))
    (when (typep frame 'climacs)
      (chat-input-deactivate frame))))

(defmethod cmd:command-for-unbound-gestures ((frame climacs) gestures)
  "**没人绑过的按键**：只要它是个打得出来的字符，就当成「把这个字插进去」。

命令表里只有 ASCII 32–126 逐个绑了（见 insert-table.lisp），所以汉字以及别的非 ASCII
可打印字符走到这里是「一个命令都没匹配上」。ESA 留了这个口子专门给这种情形
（`COMMAND-FOR-UNBOUND-GESTURES`，它自己的文档字符串就写着子类该实现它），于是汉字
不再是「is not bound」：人待在聊天输入行里就接到输入行尾巴上，否则插进缓冲区。

**这里是本树唯一一处「输入汉字」的路**：渲染那一侧早就通了（见 §6.2），输入这一侧原先
两边都缺。合成按键能验到这条路（探针里送一个 `#\\中` 过去），但真键盘上还取决于输入法
能不能把候选字交给 SDL2 的 textinput 事件 —— 那一段没验过。"
  (let ((gesture (car (last gestures))))
    (when (and (characterp gesture) (graphic-char-p gesture))
      (if (frame-chat-input-active frame)
          (list 'com-chat-insert gesture)
          (list 'com-insert-item gesture)))))

(defun send-chat-message (frame text)
  "把 TEXT 送进当前会话：立刻记下用户那条并重画，回合本身交给另一个线程。

当前页面若是一块**还没落盘**的缓冲区，它的正文随这一回合一并带上（见
CURRENT-PAGE-CONTEXT）。用户那条消息显示的仍是 TEXT 本身，正文是拼在**发给后端的**那
一份里（见 CHAT 的 CHAT-ATTACH-CONTEXT）。

回合是**同步**的（dsh 这个移植里没有事件循环），在编辑器线程上跑会把整个编辑器冻住
（打字、切标签、滚动全不响应），所以真正阻塞的那一半走 `CHAT-FINISH-TURN`，在另一个
线程上跑完再重画一次。"
  (let ((session (frame-chat-session frame)))
    (when session
      ;; 当前页面的正文在这里取（还在命令循环线程上）：只有当前页面、且还没落盘的那块，
      ;; 详见上面那两条门槛。取不到就 NIL，这一回合就只发用户打的那句。
      (multiple-value-bind (context label) (current-page-context frame)
        (let ((prompt (chat:chat-begin-turn session text)))
          (when prompt
            (refresh-chat-transcript frame)
            (eikonal.clim.sys:make-process
             (lambda ()
               (unwind-protect
                    (chat:chat-finish-turn session prompt :context context :label label)
                 (refresh-chat-transcript frame)))
             :name "eikonal chat turn")))))))

;;; ---------------------------------------------------------------------------
;;; 命令
;;; ---------------------------------------------------------------------------

(defun show-chat-session (frame session)
  "让面板显示 SESSION，并重画一遍。"
  (setf (frame-chat-session frame) session)
  (refresh-chat-transcript frame)
  ;; 输入行同样只在挂载之后才重画：ENABLE-FRAME 那一次它可能还没挂上（同
  ;; REFRESH-CHAT-TRANSCRIPT 的道理）。
  (let ((input (frame-chat-input frame)))
    (when (and input (eikonal.clim:sheet-grafted-p input))
      (eikonal.clim:redisplay-frame-pane frame input :force-p t)))
  session)

(defun refresh-chat-panel (frame)
  "让面板显示 FRAME **当前标签页**的那条会话。

切标签（SHOW-BUFFER）与 frame 刚启用时都调它；面板因此永远跟着当前标签页走，不再需要
「看项目聊天 / 看本标签页聊天」这样两条命令。"
  ;;
  ;; 当前标签页取 `PRESENT-BUFFER FRAME`，不是 `FRAME:CURRENT-BUFFER`：后者不收参数，
  ;; 读的是 **动态变量** `*ESCLADOS-INSTANCE*`，而这两条调用路（`ENABLE-FRAME` 钩子与
  ;; `SHOW-BUFFER`）里它未必绑在这个 frame 上 —— 实测 `ENABLE-FRAME` 那一趟传 frame 进去
  ;; 直接报「invalid number of arguments: 1」，窗口还没显示就整个崩掉。frame 自己就是
  ;; esclados 实例，直接问它。
  (when (typep frame 'climacs)
    (let ((buffer (frame:present-buffer frame)))
      (when buffer
        (show-chat-session frame (buffer-chat-session buffer))))))

(defun find-buffer-for-object (object &optional (frame eikonal.clim:*application-frame*))
  "FRAME 里已经打开着 OBJECT 的那个标签页；没有就 NIL。"
  (let ((path (namestring (base:object-path object))))
    (find-if (lambda (buffer)
               (let ((filepath (ignore-errors (buf:filepath buffer))))
                 (and filepath (equal (namestring filepath) path))))
             (frame:buffers frame))))

(defun make-anchor-buffer (object &optional (frame eikonal.clim:*application-frame*))
  "给 OBJECT 造一个「锚点标签页」用的缓冲区：名字取对象名（在 FRAME 里不重复），filepath
记着那条路径，正文只有一行路径。

它只是个锚点 —— 不读文件内容、不列目录、不保存（见 README 的「目标与边界」）。"
  (let ((buffer (base::make-empty-standard-buffer)))
    (setf (utils:name buffer) (unique-buffer-name frame (base:object-name object)))
    (setf (buf:filepath buffer) (base:object-path object))
    (with-input-from-string (stream (format nil "~a~%" (namestring (base:object-path object))))
      (base:fill-buffer-from-stream (edit:point buffer) stream))
    buffer))

(defun open-object (input)
  "按用户敲的路径 INPUT 打开一个对象：目录或文件都行。

路径存在就打开，已经开着就切过去。目录与文件同样只当锚点（不读内容、不列目录、不保存）。
返回那个对象；路径不存在就 NIL。"
  (let* ((given (uiop:parse-native-namestring input))
         (absolute (if (uiop:absolute-pathname-p given)
                       given
                       (merge-pathnames given (uiop:getcwd))))
         (path (cond ((uiop:directory-exists-p absolute)
                      (uiop:ensure-directory-pathname absolute))
                     ((probe-file absolute))
                     (t nil))))
    (unless path
      (mini:display-message "没有这个路径：~a" input)
      (return-from open-object nil))
    (let* ((kind (if (base:directory-pathname-p path) :directory :file))
           (object (base:make-object path :kind kind))
           (buffer (or (find-buffer-for-object object)
                       (make-anchor-buffer object))))
      (show-buffer buffer)
      (mini:display-message "打开：~a（~a）" (base:object-name object) (namestring path))
      object)))

(eikonal.clim:define-command (com-open-object :name "Open object" :command-table global-table) ()
  "问一个路径（目录或文件）打开成标签页；它的 AI 就接到面板上。

路径用 READ-MINIBUFFER-LINE 在迷你缓冲里读（**不用 ACCEPT**，理由见它的文档字符串）：
空的就当取消 —— 于是「按一次键、敲路径、回车」就够，不会出现「第一次按只吃掉那一下」。"
  (let* ((frame eikonal.clim:*application-frame*)
         (path (string-trim '(#\Space #\Tab #\Return #\Newline)
                            (read-minibuffer-line
                             (eikonal.clim:frame-standard-input frame)
                             "Path: "))))
    (if (zerop (length path))
        (mini:display-message "没有输入路径，取消")
        (open-object path))))

(eikonal.clim:define-command (com-chat-write :name "Write a chat message"
                                             :command-table global-table) ()
  "进聊天输入行里写一条（也可以直接点面板那一行）。

进去之后**命令循环查的就是 CHAT-INPUT-TABLE 那张表**（见 gui.lisp 的
FIND-APPLICABLE-COMMAND-TABLE），所以打出来的字落到聊天输入行上；Return 发出、Escape
或点一下文本区就出来。"
  (let ((frame eikonal.clim:*application-frame*))
    (if (null (frame-chat-session frame))
        (mini:display-message "还没有对话：C-M-O 先打开一个目录或文件")
        (chat-input-activate frame))))

;;; 输入行自己那张命令表：只管把那几个编辑键与「结束」键挑出来。
;;; **可打印字符不在这里逐个绑** —— 它们走 `COMMAND-FOR-UNBOUND-GESTURES`（见下），
;;; 于是汉字这样的非 ASCII 字符也照样收得到（编辑器那张表只绑了 ASCII 32–126）。
;;; 继承 GLOBAL-TABLE，因此人在输入行里还能按 C-M-O 打开对象、C-M-N 开标签。
(eikonal.clim:define-command-table chat-input-table
  :inherit-from (global-table))

(eikonal.clim:define-command (com-chat-insert :name t :command-table chat-input-table)
    ((char 'character))
  (chat-input-insert eikonal.clim:*application-frame* char))

(eikonal.clim:define-command (com-chat-backspace :name t :command-table chat-input-table) ()
  (chat-input-backspace eikonal.clim:*application-frame*))

(eikonal.clim:define-command (com-chat-submit :name "Send chat message"
                                              :command-table chat-input-table) ()
  (chat-input-submit eikonal.clim:*application-frame*))

(eikonal.clim:define-command (com-chat-leave-input :name "Leave the chat input line"
                                                   :command-table chat-input-table) ()
  (chat-input-deactivate eikonal.clim:*application-frame*))

(bind-key 'chat-input-table '(#\Return) 'com-chat-submit)
(bind-key 'chat-input-table '(#\Newline) 'com-chat-submit)
(bind-key 'chat-input-table '(#\Backspace) 'com-chat-backspace)
(bind-key 'chat-input-table '(#\Rubout) 'com-chat-backspace)
(bind-key 'chat-input-table '(#\Escape) 'com-chat-leave-input)

;;; C-M-O 打开对象（目录或文件）、C-M-R 写一条。面板自己跟着当前标签页走，所以不再有
;;; 「切到哪条会话」的按键。
;;; （C-M-B 是 backward-expression、C-M-T 是 transpose，都已有主，避开。）
(bind-key 'global-table '(#\r :control :meta) 'com-chat-write)
(bind-key 'global-table '(#\o :control :meta) 'com-open-object)
