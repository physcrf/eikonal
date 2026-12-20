;;; 2026-11-02 LF1：本文件保留文件头、条件、view state、session 类与能力检查；
;;; 位置规范化、tree backend、编辑入口分别在 DOCUMENT-SESSION-POSITIONS /
;;; TREE / EDIT.LISP。
;;; document session：document + mode + backend + view state 的唯一一层。
;;;
;;; 命令层只调 SESSION-EDIT；它按固定顺序做四件事：先问 mode 允不允许、在一个
;;; document 事务里改节点、提交、最后更新光标/选区。buffer backend 直接改
;;; TEXT-DOCUMENT（text-buffer 自己就是存储），tree backend 改 SIMPLE-DOCUMENT
;;; （`.md` / `.eikon` 的内容真相）；上层不关心 backend 的差别
;;; （Session API 见 [document-model.md](../../documentation/document-model.md)）。
;;;
;;; SESSION-EDIT 现在实现：:INSERT-TEXT / :DELETE-TEXT / :REPLACE-TEXT /
;;; :INSERT-NODES / :INSERT-OBJECT / :INSERT-BLOCK。每一项先过
;;; ENSURE-DOCUMENT-EDITABLE（只读 + mode 可编辑）；操作 → 能力的映射在
;;; MODE.LISP 里，mode 声明完整的能力集合。
;;;
;;; **拒绝发生在打开事务之前**：能力检查、节点种类检查、位置规范化都在编辑之前，
;;; 于是被拒绝的操作不会留下半截修改，也不会留下空的撤销条目。
(cl:in-package #:eikonal.base)

;;; ---------------------------------------------------------------------------
;;; 条件
;;; ---------------------------------------------------------------------------

(define-condition document-operation-not-allowed (eikonal.error)
  ((mode :initarg :mode :initform nil
         :reader document-operation-not-allowed-mode)
   (operation :initarg :operation :initform nil
              :reader document-operation-not-allowed-operation)
   (capability :initarg :capability :initform nil
               :reader document-operation-not-allowed-capability)
   (node :initarg :node :initform nil
         :reader document-operation-not-allowed-node))
  (:report
   (lambda (condition stream)
     (let ((mode (document-operation-not-allowed-mode condition)))
       (format stream "模式 ~a 不允许 document 操作 ~s~@[（需要能力 ~s）~]~@[；节点 ~s~]。"
               (if mode (mode-name mode) "fundamental")
               (document-operation-not-allowed-operation condition)
               (document-operation-not-allowed-capability condition)
               (document-operation-not-allowed-node condition)))))
  (:documentation
   "SESSION-EDIT 在 mode 的能力集合之外执行操作时发出。

它在打开 document 事务之前发出，所以被拒绝的操作不会改内容、不会留下撤销条目。"))

(define-condition document-operation-unsupported (eikonal.error)
  ((operation :initarg :operation :initform nil
              :reader document-operation-unsupported-operation)
   (mode :initarg :mode :initform nil
         :reader document-operation-unsupported-mode))
  (:report
   (lambda (condition stream)
     (let ((mode (document-operation-unsupported-mode condition)))
       (format stream "模式 ~a 声明了能力，但 session 还没实现操作 ~s。"
               (if mode (mode-name mode) "fundamental")
               (document-operation-unsupported-operation condition)))))
  (:documentation
   "mode 允许、但当前 session/backend 还没实现的操作。

保留给未来的 backend 与少数未接的兼容操作；不是“Phase A 只有文本”那个早期状态。

继承 EIKONAL.ERROR，于是命令循环会把它显示成一条消息，而不是让窗口卡住。"))

;;; ---------------------------------------------------------------------------
;;; View state
;;; ---------------------------------------------------------------------------

(defvar *document-command-context-p* nil
  "True while a command runs with a document transaction.

The command loop and the document audit bind it; no core reader consumes it
today.  It is an extension point: packages may ask whether they are inside a
command transaction without depending on the command loop.")

(defclass document-view-state ()
  (;; UC1.3：caret 的唯一真相是 %focus-cursor 的 location；不再有 pre-cursor
   ;; 缓存。session 创建时就把 cursor 建好（MAKE-DOCUMENT-SESSION）。
   ;; UC1.4：选区与 mark 也不是 view state 的状态 —— ANCHOR/
   ;; SELECTION-ACTIVE-P/GOAL 都在 cursor 上，下面的访问器只是投影。
   ;; FM1.5：session caret 的 cursor 镜像。display 仍读 %CARET；这个 cursor 先在
   ;; 值层与 caret 同步，下一步再把 display/hit-test 切过来。
   (%focus-cursor :initform nil :accessor view-state-focus-cursor)
   (%scroll :initarg :scroll :initform 0 :accessor view-state-scroll)
   ;; 包自己的每窗状态（alist：key -> 任意对象）。link 的命中/选中/编辑草稿放在这里，
   ;; 于是同一份 document 的两个窗格各有一份，不再需要全局的「当前链接」。
   (%package-state :initform nil :accessor %view-state-package-state)
   ;; 这个视图显式选的 font profile（R-font-scopes P1）；NIL = 继承窗格角色 /
   ;; buffer / mode。只影响本视图，同一 document 的另一个分区不受影响。
   (%font-profile :initform nil :accessor view-font-profile)
   ;; 这个视图的逐文段样式覆盖：函数 (NODE START END ATTRIBUTES) -> plist。
   ;; 同一 document 的两个分区各有一份；改一次递增 EPOCH，版面缓存据此失效。
   (%view-style-function :initform nil :accessor view-style-function)
   (%view-style-epoch :initform 0 :accessor view-style-epoch))
  (:documentation
   "一个 surface 的临时状态：滚动与包私有数据。

光标、选区、mark、goal 都不在这里：它们是 cursor 的状态（UC1.3/UC1.4）。
同一份 document 可以在两个窗格里各有一个 cursor，因此各有一个选区与 goal。"))

(defun view-state-caret (state)
  "VIEW-STATE 的 caret：唯一真相是 cursor 的 location（UC1.3，没有 cache）。

session 创建时 cursor 已经建好；独立 make-view-state 没有 cursor 时返回 NIL。
"
  (let ((cursor (view-state-focus-cursor state)))
    (and cursor
         (eikonal.focus:cursor-location cursor)
         (eikonal.focus:location-position
          (eikonal.focus:cursor-location cursor)))))

(defun (setf view-state-caret) (value state)
  "写 caret：只写 cursor 的 location（UC1.3，没有第二份 cache）。

UC1.5：独立的 view state（没有 session/document，公式结构编辑的 headless 测试
就是这样用）第一次写 caret 时懒建一个 detached cursor。位置仍是值，只是暂时没有
navigable；真正的 session cursor 由 MAKE-DOCUMENT-SESSION 建，永远带 document。
"
  (let ((cursor (or (view-state-focus-cursor state)
                    (setf (view-state-focus-cursor state)
                          (make-document-cursor nil nil)))))
    (if (null value)
        (progn (setf (eikonal.focus:cursor-location cursor) nil) nil)
        (let* ((location (eikonal.focus:cursor-location cursor))
               ;; FM2 D1：location 的 navigable 可能是表格/公式 scope；位置算术
               ;; 仍用根 document。
               (navigable (and location
                               (eikonal.focus:location-navigable location)))
               (document (and navigable
                              (eikonal.focus:navigable-document navigable))))
          (if (null document)
              ;; 没有 document：保留位置值（headless 公式状态只读它），不做
              ;; canonical——没有 document 就没有协议可折。
              (progn
                (setf (eikonal.focus:cursor-location cursor)
                      (eikonal.focus:make-location
                       :navigable navigable :position value :revision 0))
                value)
              ; swallow-ok: session caret/selection/position 校验与 post-commit session clamp 回落；文档事务本身在别处提交
              (let ((position (or (ignore-errors
                                    (doc:document-position-canonical document value))
                                  value)))
                (setf (eikonal.focus:cursor-location cursor)
                      (eikonal.focus:make-location
                       :navigable navigable :position position
                       :revision (eikonal.focus:navigable-revision navigable)))
                value))))))

(defun view-state-selection (state)
  "STATE 的选区：由 cursor 的 ANCHOR 与 location 派生（UC1.4），只读投影。

没有活动选区（ANCHOR 为 NIL、SELECTION-ACTIVE-P 为 NIL、或 anchor == point）
时返回 NIL。site/pane 的 mark 都是 ANCHOR 的投影，view state 不再存 range。
"
  (let* ((cursor (view-state-focus-cursor state))
         (anchor (and cursor (eikonal.focus:cursor-anchor cursor)))
         (location (and cursor (eikonal.focus:cursor-location cursor)))
         (point (and location (eikonal.focus:location-position location))))
    (when (and anchor point
               (eikonal.focus:cursor-selection-active-p cursor))
      ; swallow-ok: session caret/selection/position 校验与 post-commit session clamp 回落；文档事务本身在别处提交
      (if (ignore-errors (doc:position-same-gap-p
                          (eikonal.focus:navigable-document
                           (eikonal.focus:location-navigable location))
                          anchor point))
          nil
          (if (doc:position<= anchor point)
              (doc:make-document-range anchor point)
              (doc:make-document-range point anchor))))))

(defun (setf view-state-selection) (range state)
  "兼容 setter：把 RANGE 折成 cursor 的 ANCHOR + 活动标志（UC1.4）。

光标是选区的活动端：RANGE 的某个端点等于当前光标时保留光标不动，另一端写
ANCHOR；否则光标落到 RANGE 末端、ANCHOR 落在起点（与旧 `view-state-selection`
“选区是一个 range”的调用方语义一致）。NIL 清掉选区。
"
  (let ((cursor (view-state-focus-cursor state)))
    (unless cursor
      (error "view state 没有 cursor；session 必须由 MAKE-DOCUMENT-SESSION 创建。"))
    (cond
      ((null range)
       (setf (eikonal.focus:cursor-anchor cursor) nil
             (eikonal.focus:cursor-selection-active-p cursor) nil)
       nil)
      (t
       (let* ((start (doc:document-range-start range))
              (end (doc:document-range-end range))
              (point (view-state-caret state))
              (location (eikonal.focus:cursor-location cursor))
              (document (and location
                             (eikonal.focus:navigable-document
                              (eikonal.focus:location-navigable location)))))
         (cond
           ((and document
                 ; swallow-ok: session caret/selection/position 校验与 post-commit session clamp 回落；文档事务本身在别处提交
                 (ignore-errors
                   (doc:position-same-gap-p document start end)))
            (setf (eikonal.focus:cursor-anchor cursor) nil
                  (eikonal.focus:cursor-selection-active-p cursor) nil)
            nil)
           ; swallow-ok: session caret/selection/position 校验与 post-commit session clamp 回落；文档事务本身在别处提交
           ((and point (ignore-errors (doc:position= point start)))
            (setf (eikonal.focus:cursor-anchor cursor) end
                  (eikonal.focus:cursor-selection-active-p cursor) t)
            range)
           ; swallow-ok: session caret/selection/position 校验与 post-commit session clamp 回落；文档事务本身在别处提交
           ((and point (ignore-errors (doc:position= point end)))
            (setf (eikonal.focus:cursor-anchor cursor) start
                  (eikonal.focus:cursor-selection-active-p cursor) t)
            range)
           (t
            (setf (view-state-caret state) end
                  (eikonal.focus:cursor-anchor cursor) start
                  (eikonal.focus:cursor-selection-active-p cursor) t)
            range)))))))

(defun view-state-mark (state)
  "STATE 的 mark：cursor ANCHOR 的兼容访问器（UC1.4；不再是第二个写点）。"
  (let ((cursor (view-state-focus-cursor state)))
    (and cursor (eikonal.focus:cursor-anchor cursor))))

(defun (setf view-state-mark) (value state)
  "写 mark = 写 cursor 的 ANCHOR；NIL 同时关掉选区。"
  (let ((cursor (view-state-focus-cursor state)))
    (unless cursor
      (error "view state 没有 cursor；session 必须由 MAKE-DOCUMENT-SESSION 创建。"))
    (setf (eikonal.focus:cursor-anchor cursor) value
          (eikonal.focus:cursor-selection-active-p cursor) (and value t))
    value))

(defun view-state-package-state (state key &optional default)
  "STATE 里 KEY 这个包私有状态；没有时 DEFAULT。"
  (getf (%view-state-package-state state) key default))

(defun (setf view-state-package-state) (value state key)
  "把 STATE 里 KEY 的包私有状态设成 VALUE。"
  (setf (getf (%view-state-package-state state) key) value))

(defun make-view-state (&key selection (scroll 0) mark)
  "造一个 view state；caret/selection/mark 不再预存（UC1.3/UC1.4）。

SELECTION/MARK 只为旧调用方保留参数形状；它们的状态在 cursor 上，由
MAKE-DOCUMENT-SESSION 建好 cursor 后经 setter 写入。独立 view state 没有 cursor
时这两个参数没有可写的地方，忽略。
"
  (declare (ignore selection mark))
  (make-instance 'document-view-state :scroll scroll))

(defgeneric view-document-session (view)
  (:documentation
   "VIEW 正在显示的 DOCUMENT-SESSION；不是 document surface 就 NIL。

这是给包（math/link/eikon）的唯一入口：包拿到一个流或窗格，问它属不属于
某个编辑会话，再从这个 session 的 view state 取自己的每窗状态。基类默认
NIL，界面层给 document-surface-pane 加方法。")
  (:method ((view t))
    (declare (ignore view))
    nil))

;;; ---------------------------------------------------------------------------
;;; Session
;;; ---------------------------------------------------------------------------

;;; 后端是对象，不是关键字：插入/删除/替换由 CLOS 方法分派（见
;;; DOCUMENT-SESSION-EDIT.LISP）。公开的 SESSION-BACKEND 仍回答关键字，GUI 与兄弟
;;; 包（eikonal.eikon 的测试）继续用 `(eq ... :tree)`，不需要跟着改。

(defclass session-backend ()
  ()
  (:documentation "How a document session writes its document (buffer / tree / builder)."))

(defclass buffer-session-backend (session-backend) ()
  (:documentation "The buffer itself is the document storage."))

(defclass tree-session-backend (session-backend) ()
  (:documentation "The tree document owns the content; block edits go through the tree layer."))

(defclass builder-session-backend (session-backend) ()
  (:documentation "A read-only projection: writes signal DOCUMENT-IMMUTABLE-ERROR."))

(defgeneric session-backend-kind (backend)
  (:documentation "The keyword form of BACKEND: :BUFFER, :TREE or :BUILDER.")
  (:method ((backend buffer-session-backend)) :buffer)
  (:method ((backend tree-session-backend)) :tree)
  (:method ((backend builder-session-backend)) :builder))

(defun make-session-backend (designator)
  "Coerce a backend designator (keyword or object) to a backend object.

This is the single construction point; adding a backend means adding one class
and one clause here, not editing every edit verb."
  (if (typep designator 'session-backend)
      designator
      (ecase designator
        (:buffer (make-instance 'buffer-session-backend))
        (:tree (make-instance 'tree-session-backend))
        (:builder (make-instance 'builder-session-backend)))))

(defclass document-session ()
  ((%document :initarg :document :reader session-document)
   (%mode :initarg :mode :initform nil :reader session-mode)
   ;; :BUFFER = 缓冲区是源码真相（txt/md）；:TREE = document 是真相（.md/.eikon）；
   ;; :BUILDER = 只读的会话/帮助/转录文档。槽里是对象；公开关键字由
   ;; SESSION-BACKEND 给出。
   (%backend :initarg :backend :initform (make-session-backend :tree)
             :type session-backend
             :reader session-backend-object)
   (%view-state :initarg :view-state :initform (make-view-state)
                :reader session-view-state)
   ;; 只读 header（.eikon）或文件权限给的只读；与 mode 能力是两道独立的门。
   (%read-only-p :initarg :read-only :initform nil :accessor session-read-only-p)
   ;; UC1.4：per-view 的 vendored site（懒建，POINT = 本 session 的 live cursor）。
   ;; 两个窗格看同一 buffer 时各有一个，mark/active/goal 都投影到各自的 cursor。
   (%document-site :initform nil :accessor %session-document-site))
  (:documentation
   "surface 与 backend 之间唯一的一层：内容（document）、能力（mode）、来源
（backend）与临时状态（view state）绑在一起。命令层只调 SESSION-EDIT。

撤销归属记在 **document 事务**上（DOCUMENT-TRANSACTION-OWNER），不再有每 session
的本地栈：事务全局栈是共享的，只有栈顶那条属于本 session 时才允许撤销（见
SESSION-UNDO）。之前用本地栈，一条命令里多次 SESSION-EDIT 会重复压入同一条事务，
之后的撤销会被这条永远对不上的旧条目卡住（见 document-model.md §2.7）。"))

(defun session-backend (session)
  "The backend kind of SESSION: :BUFFER, :TREE or :BUILDER.

The session holds a backend object (SESSION-BACKEND-OBJECT); this function keeps
the keyword answer that the GUI and sibling packages compare against."
  (session-backend-kind (session-backend-object session)))

(defmethod print-object ((session document-session) stream)
  ;; 不数节点：buffer backend 的 node count 要扫全文，调试器打印一个 session 不该
  ;; 变成 O(缓冲区) 的操作。
  (print-unreadable-object (session stream :type t)
    (let ((mode (session-mode session)))
      (format stream "~a / ~a backend"
              (if mode (mode-name mode) "fundamental")
              (session-backend session)))))

(defvar *document-sessions* (make-hash-table :test #'eq :weakness :key)
  "document -> 正在显示它的 session（FM1.5 主动映射休眠分窗的 caret）。")

(defun register-document-session (session)
  (let ((document (session-document session)))
    (when document
      (pushnew session (gethash document *document-sessions*) :test #'eq)))
  session)

(declaim (ftype (function (document-session) t) session-focus-cursor))

(defun make-document-session (document &key mode (backend :tree) view-state read-only)
  "为 DOCUMENT 造一个 session；BACKEND 缺省 `:TREE`。

MODE 为 NIL 表示 fundamental 行为（纯文本能力）。READ-ONLY 为真时 SESSION-EDIT 拒绝
所有编辑操作（`:SELECT` / `:COPY` 仍允许）；`.eikon` 的只读 header 走这一条。只读的
builder document 用 `:BUILDER`，它的写入口会报 `DOCUMENT-IMMUTABLE-ERROR`。

UC1.3：session 创建时就把 live cursor 建好（caret 的唯一真相在 cursor 的
location）；view state 不再有 pre-cursor cache。"
  (let ((session (make-instance 'document-session
                                :document document
                                :mode mode
                                :backend (make-session-backend backend)
                                :view-state (or view-state (make-view-state))
                                :read-only read-only)))
    (session-focus-cursor session)
    (register-document-session session)))

(defun %safe-document-end-position (document)
  "DOCUMENT 的合法末尾位置；节点数/末节点异常时退到 0:0。"
  ; swallow-ok: session caret/selection/position 校验与 post-commit session clamp 回落；文档事务本身在别处提交
  (let ((count (ignore-errors (doc:document-node-count document))))
    (if (or (null count) (zerop count))
        (doc:make-document-position 0 0)
        (let* ((last (1- count))
               ; swallow-ok: session caret/selection/position 校验与 post-commit session clamp 回落；文档事务本身在别处提交
               (node (ignore-errors (doc:document-node-at document last))))
          (cond
            ((null node) (doc:make-document-position 0 0))
            ((eq (doc:node-kind node) :text)
             (doc:make-document-position last (length (doc:node-text node))))
            (t (doc:make-document-position count 0)))))))

(defun %document-position-overflow-p (document position)
  "POSITION 的节点/偏移是否已被外部编辑删掉（越界）？合法位置给 NIL。

2026-12-12（FM1.7.1）：旧检查只看**根**节点：块内路径 `#(1 2) 1` 的根节点是块，
offset 1 于是被当成越界，所有块内 caret 读一次就被折到文档末尾。现在按路径取
真正落脚的节点再判；根下标 == 节点数仍然只有 `(count, 0)` 一个合法拼法。
"
  ; swallow-ok: session caret/selection/position 校验与 post-commit session clamp 回落；文档事务本身在别处提交
  (let* ((path (ignore-errors (doc:document-position-path position)))
         ; swallow-ok: session caret/selection/position 校验与 post-commit session clamp 回落；文档事务本身在别处提交
         (count (ignore-errors (doc:document-node-count document)))
         ; swallow-ok: session caret/selection/position 校验与 post-commit session clamp 回落；文档事务本身在别处提交
         (offset (ignore-errors (doc:document-position-offset position)))
         ; swallow-ok: session caret/selection/position 校验与 post-commit session clamp 回落；文档事务本身在别处提交
         (index (and path (ignore-errors (aref path 0)))))
    (cond
      ((or (null path) (null count) (null offset) (null index)) t)
      ((>= index count)
       (not (and (= (length path) 1) (= index count) (zerop offset))))
      (t
       ; swallow-ok: session caret/selection/position 校验与 post-commit session clamp 回落；文档事务本身在别处提交
       (let ((node (ignore-errors (doc:document-node-at-path document path))))
         (if node
             (case (doc:node-kind node)
               (:text (> offset (length (doc:node-text node))))
               (:line-break (plusp offset))
               (t (plusp offset)))
             ;; 路径落在容器的末尾缝隙（最后一个下标 == 子节点数）是合法的，
             ;; 例如块内最后一行行尾 `#(1 3) 0`；其它 NIL 才是失效路径。
             (let* ((parent (subseq path 0 (1- (length path))))
                    (container (if (zerop (length parent))
                                   nil
                                   ; swallow-ok: session caret/selection/position 校验与 post-commit session clamp 回落；文档事务本身在别处提交
                                   (ignore-errors
                                     (doc:document-node-at-path document parent))))
                    (container-count (if (zerop (length parent))
                                         count
                                         (and container
                                              (length (doc:node-children container)))))
                    (last-index (aref path (1- (length path)))))
               (or (null container-count)
                   (/= last-index container-count)
                   (plusp offset)))))))))

(defun %session-safe-caret-position (session)
  (let* ((document (session-document session))
         (raw (view-state-caret (session-view-state session))))
    (when document
      (if (%document-position-overflow-p document raw)
          (%safe-document-end-position document)
          ; swallow-ok: session caret/selection/position 校验与 post-commit session clamp 回落；文档事务本身在别处提交
          (or (ignore-errors
                (%canonical-document-position document raw))
              (%safe-document-end-position document))))))

(defvar *clamp-session-carets-p* t
  "外部编辑后是否把其它 session 的光标夹回合法位置。

投影（把会话重新铺成显示 document）也是「外部编辑」：它先删掉变过的那条消息的节点、
再按新正文补回来，删的那一下会走到 `MAP-DOCUMENT-SESSIONS'。那种中间态不是编辑，
夹出来的位置是临时的（流式正文在末尾 → 光标被拽回那条消息开头，用户 2026-12-14 报
「输入框输入内容之后，光标在对话区突然弹到最上面」）。投影期间把它绑成 NIL。")

(defun map-document-sessions (document &optional owner)
  "把 DOCUMENT 上其它 session 的坏 caret 主动 clamp 到合法末尾。

只修越界/失效的位置；正常 caret 不动。FM1.5：编辑/undo 后调用。
"
  (when (and document *clamp-session-carets-p*)
    (dolist (session (gethash document *document-sessions*))
      (unless (eq session owner)
        (let ((safe (%session-safe-caret-position session)))
          (when (and safe
                     ; swallow-ok: session caret/selection/position 校验与 post-commit session clamp 回落；文档事务本身在别处提交
                     (not (ignore-errors
                            (doc:position= safe
                                           (view-state-caret
                                            (session-view-state session))))))
            (setf (view-state-caret (session-view-state session)) safe)))))))

(defmethod eikonal.document:document-transaction-commit :after
    ((document eikonal.document:simple-document) transaction)
  "任何 document 事务提交后都映射一次注册 session；外部的直接编辑也能兜住。"
  (declare (ignore transaction))
  ; swallow-ok: session caret/selection/position 校验与 post-commit session clamp 回落；文档事务本身在别处提交
  (ignore-errors
    (map-document-sessions document
                           ; swallow-ok: session caret/selection/position 校验与 post-commit session clamp 回落；文档事务本身在别处提交
                           (ignore-errors
                             (eikonal.document:document-transaction-owner transaction)))))

(defun session-focus-cursor (session)
  "SESSION 的 live cursor（MAKE-DOCUMENT-SESSION 已建好）；location 总是当前
规范化 caret。

UC1.3：cursor 是 caret 的唯一真相；这里只把外部编辑造成的位置越界 clamp 回
合法位置，并重建 location 的 navigable/revision。"
  (let* ((state (session-view-state session))
         (cursor (view-state-focus-cursor state))
         (document (session-document session))
         (raw (or (and cursor
                       (eikonal.focus:cursor-location cursor)
                       (eikonal.focus:location-position
                        (eikonal.focus:cursor-location cursor)))
                  (and document
                       ; swallow-ok: session caret/selection/position 校验与 post-commit session clamp 回落；文档事务本身在别处提交
                       (or (ignore-errors (document-position-caret-start document))
                           ; swallow-ok: session caret/selection/position 校验与 post-commit session clamp 回落；文档事务本身在别处提交
                           (ignore-errors (document-position-end document))))
                  (doc:make-document-position 0 0)))
         (position (if document
                       (if (%document-position-overflow-p document raw)
                           ;; 外部编辑把旧 caret 的节点/偏移删掉了：退到末尾。
                           (%safe-document-end-position document)
                           ; swallow-ok: session caret/selection/position 校验与 post-commit session clamp 回落；文档事务本身在别处提交
                           (or (ignore-errors
                                 (%canonical-document-position document raw))
                               (%safe-document-end-position document)))
                       raw))
         (navigable (and document
                         (document-navigable-at document position
                                                :view-state state)))
         (location (eikonal.focus:make-location
                    :navigable navigable
                    :position position
                    :revision (and navigable
                                    (eikonal.focus:navigable-revision navigable)))))
    (if cursor
        ;; 读时同步：GUI 仍有一些 `(setf (base:view-state-caret ...))` 直写路径。
        (setf (eikonal.focus:cursor-location cursor) location)
        ;; UC1 D2：session cursor 就是 document-cursor（兼容子类），
        ;; edit:point 与 focus:text-cursor 从此同类。
        (setf cursor (make-instance 'document-cursor :location location)
              (view-state-focus-cursor state) cursor))
    cursor))

(defun session-document-site (session)
  "SESSION 的 per-view `document-site`（UC1.4，懒建）。

site 的 POINT 是本 session 的 live cursor；vendored `edit:` 协议（marking/
copying/pop-mark）经由它读写 cursor 的 anchor/selection-active-p/goal。两个
窗格看同一个 buffer 时各有自己的 site，不共享。
"
  (or (%session-document-site session)
      (setf (%session-document-site session)
            (make-document-site (session-focus-cursor session)))))

(defgeneric session-command-table-override (session)
  (:documentation
   "A command table this SESSION wants while its editing context is active.

The document surface normally picks the table from the focused pane, its mode
and the help/completion overlays.  A package that owns a transient editing
context (math editing inside a formula is the first user) returns its table
here; the focus target consults it before the mode table.  NIL means no
override.  The table may be a designator or a table object.")
  ;; 默认方法挂在 T 上，不是 DOCUMENT-SESSION：包（eikonal.math 的公式编辑上下文）
  ;; 要在同一个类上给出自己的覆盖。挂在 DOCUMENT-SESSION 上时，那边一编译就报
  ;; 「redefining SESSION-COMMAND-TABLE-OVERRIDE (DOCUMENT-SESSION)」——同一个
  ;; specializer，其实是**合法覆盖**，不是重复定义。挂在 T 上语义不变（没有覆盖
  ;; 就是 NIL），警告也没了。
  (:method ((session t))
    (declare (ignore session))
    nil))

;;; ---------------------------------------------------------------------------
;;; 插件声明的会话命令表
;;; ---------------------------------------------------------------------------
;;;
;;; `SESSION-COMMAND-TABLE-OVERRIDE` 的默认/特化方法只能有一个：math 已经对
;;; DOCUMENT-SESSION 特化了它，别的包再对同一个类特化就会覆盖掉 math。所以再给
;;; 一个**注册表**：包把自己的 provider 函数登记进来，focus target 在两个都问；
;;; provider 自己判断「现在是否该由我接管」。返回 NIL 表示不接管。

(defvar *session-command-table-providers* '()
  "会话命令表的插件 provider：每个函数收 SESSION，返回表设计符或 NIL。")

(defun register-session-command-table-provider (function)
  "登记 FUNCTION 为会话命令表 provider；重复登记是幂等的。"
  (check-type function function)
  (pushnew function *session-command-table-providers* :test #'eq)
  function)

(defun unregister-session-command-table-provider (function)
  "摘掉 FUNCTION；返回是否真的摘掉了。"
  (let ((before (length *session-command-table-providers*)))
    (setf *session-command-table-providers*
          (delete function *session-command-table-providers* :test #'eq))
    (/= before (length *session-command-table-providers*))))

(defun session-plugin-command-table (session)
  "按登记顺序问 provider，第一个非 NIL 的表设计符胜出；都没有给 NIL。"
  (loop for provider in *session-command-table-providers*
        ; swallow-ok: session caret/selection/position 校验与 post-commit session clamp 回落；文档事务本身在别处提交
        for table = (ignore-errors (funcall provider session))
        when table return table))

(defun make-buffer-document-session (buffer &key mode)
  "为 BUFFER 造一个 `:BUFFER` backend 的 session。

MODE 缺省取 `BUFFER-MODE`；没有模式时是 fundamental。缓冲区本来就实现 document
协议，所以 document 就是缓冲区本身，不复制一份正文。缓冲区自己只读时 session 也
只读，命令层能在打开事务之前拒绝。"
  (make-document-session buffer
                         :mode (or mode (buffer-mode buffer))
                         :backend :buffer
                         :read-only (buffer-read-only-p buffer)))

;;; ---------------------------------------------------------------------------
;;; 能力检查
;;; ---------------------------------------------------------------------------

(defun document-operation-read-only-p (operation)
  "OPERATION 是不是只读的（不改变 document），如 :SELECT / :COPY。

只读面板也要能选区和复制；`MODE-DOCUMENT-EDITABLE-P` 不该把这两种操作也挡掉。"
  (member operation '(:select :copy) :test #'eq))

(defun page-read-only-reason
    (session &optional (document (and session (session-document session))))
  "SESSION 这一页为什么只读：`:SESSION` / `:DOCUMENT` / NIL。

这一页是否只读只有这一个答案：session 上的标志（打开时给的只读 header、命令层显式
设的）与 **document 自己的**只读标志（buffer 的 minor mode / tree document 的 header）
都算。document 标志是共享真相 —— C-x C-q 在一个窗格里翻转后，同一 document 的另一个
session 也立刻看到，不再各自抄一份快照（2026-11-21）。

`MAKE-READ-ONLY-SESSION`（line view）只设 session 标志、不动 document；那种显示用的
只读视图也因此答 `:SESSION`，与底层页面是否可写无关。
"
  (cond
    ((and session (session-read-only-p session)) :session)
    ((typep document 'tree-document)
     (and (tree-document-read-only-p document) :document))
    ((typep document 'buffer)
     (and (buffer-read-only-p document) :document))
    (t nil)))

(defun page-read-only-p
    (session &optional (document (and session (session-document session))))
  "SESSION 这一页现在是不是只读（见 PAGE-READ-ONLY-REASON）。"
  (and (page-read-only-reason session document) t))

(defun ensure-document-editable (session operation &key node)
  "确认 SESSION 现在允许写 OPERATION：只读状态与 mode 可编辑性两道门。

`:SELECT` / `:COPY` 不改变 document，不受这两道门限制。这个函数不打开事务，所以它
报错时 document 一定没变。`SESSION-EDIT` 的每个写操作都要先过这里；`INSERT-NODES`
可以跳过逐节点的 mode 能力检查，但不能跳过只读。

只读判定走 PAGE-READ-ONLY-P：session 标志与 document 标志一起看，不再只认建 session
时的快照。"
  (let ((mode (session-mode session)))
    (unless (document-operation-read-only-p operation)
      (when (page-read-only-p session)
        ;; 只读是「这一层不让写」，不是 mode 的能力边界：给一个显式的恢复项
        ;; `:allow-once`，人/agent 决定这次是否按可编辑处理。mode 能力检查（见
        ;; ENSURE-DOCUMENT-OPERATION）没有恢复项 —— 那是边界，不是状态。
        (restart-case
            (error 'document-operation-not-allowed
                   :mode mode
                   :operation operation
                   :node node
                   :capability :document.read-only)
          (:allow-once ()
            :report "这一次按可编辑处理（绕过只读状态）"
            nil)))
      (unless (mode-document-editable-p mode)
        (error 'document-operation-not-allowed
               :mode mode
               :operation operation
               :node node
               :capability :document.read-only)))
    t))

(defun ensure-document-operation (session operation &key node)
  "确认 SESSION 的 mode 允许 OPERATION（给了 NODE 时也允许这个节点）。

先看只读，再看能力，两种拒绝都报 `DOCUMENT-OPERATION-NOT-ALLOWED`：只读的
CAPABILITY 是 `:DOCUMENT.READ-ONLY`，其余是操作或节点真正需要的能力。这个函数
不打开事务，所以它报错时 document 一定没变。

`:SELECT` / `:COPY` 不改变 document，只受能力集合约束，不受“可编辑”门限制 ——
否则只读面板既不能选也不能复制，与收敛路线图（batch14）§3.1 矛盾。"
  (ensure-document-editable session operation :node node)
  (let ((mode (session-mode session)))
    (unless (mode-allows-operation-p mode operation :node node)
      (error 'document-operation-not-allowed
             :mode mode
             :operation operation
             :node node
             :capability (or (and node (document-node-capability node))
                             (document-operation-capability operation))))
    t))

;;; ---------------------------------------------------------------------------
;;; 页面身份：这一页背后的文件/目录
;;;
;;; 「这一页是哪个文件」以前每个消费者自己问具体 document 类型（tree document 的
;;; TREE-DOCUMENT-PATH、buffer 的 BUFFER-FILEPATH），于是聊天锚点、自动保存、平台
;;; 自省各写一份 TYPECASE —— 漏一支就出「树文档上 C-x n 静默失效」那一类 bug
;;; （用户 2026-11-19）。现在身份只有一条出处：DOCUMENT-PATHNAME 答 document 背后
;;; 的路径，SESSION-PATHNAME 转一层给 session；显式覆盖（`*Chats*` 的
;;; `:CHAT-ANCHOR`）走 DOCUMENT-CHAT-ANCHOR-OVERRIDE。
;;;
;;; 没有路径的页面（builder 的聊天转录/帮助、没落过盘的 scratch）一律答 NIL，
;;; 由调用方决定回落 —— 这里不编一个路径出来。
;;; ---------------------------------------------------------------------------

(defmethod doc:document-pathname ((document buffer))
  "缓冲区答它的 FILEPATH：目录标签页也是目录路径（不是「没有文件」）。"
  (buffer-filepath document))

(defgeneric document-chat-anchor-override (document)
  (:documentation
   "这一页显式声明的 AI 锚点；目前只有缓冲区的 `:CHAT-ANCHOR` 本地值（`*Chats*` 用它）。")
  (:method ((document t)) nil))

(defmethod document-chat-anchor-override ((document buffer))
  (buffer-local-value document :chat-anchor))

(defgeneric session-pathname (session)
  (:documentation
   "SESSION 背后的文件/目录路径；等价于对它的 document 问 DOCUMENT-PATHNAME。")
  (:method ((session document-session))
    (doc:document-pathname (session-document session))))

;;; ---------------------------------------------------------------------------
;;; TX1.3：GUI 线程归属（frame 线程是唯一允许编辑的线程）
;;; ---------------------------------------------------------------------------
;;;
;;; document 层的 *DOCUMENT-CONTEXT* 记的是「创建事务的线程」；这里补的是更外一层
;;; 的约定：frame 的编辑入口（SESSION-EDIT / EXECUTE-COMMAND）只该在 frame 线程
;;; 调用。第一个进入口的线程被记成 editor thread；strict 模式下别的线程进来报
;;; THREAD-OWNERSHIP-ERROR，平时只在第一次 warn 一次。

(defvar *editor-thread* nil
  "The thread that owns the editor frame (TX1.3). NIL until the first entry.

Set at frame creation (NOTE-EDITOR-THREAD) and lazily by CHECK-EDITOR-THREAD so
headless probes and tests that never create a frame still work.")

(defvar *editor-thread-warned-p* nil
  "Non-strict mode warns once for the first cross-thread entry.")

(defun note-editor-thread ()
  "Record the current thread as the editor's thread. Frame creation calls this."
  (setf *editor-thread* sb-thread:*current-thread*)
  nil)

(defun check-editor-thread (operation)
  "Require the current thread to be the editor thread (strict) or warn once.

No editor thread yet (headless tests, probes) means this call claims it, so normal
single-threaded use never warns. The GUI entry points call this before touching a
session; document-level ownership is checked separately with the transaction
context's thread."
  (let ((current sb-thread:*current-thread*)
        (owner *editor-thread*))
    (cond
      ((null owner) (setf *editor-thread* current) nil)
      ((eq owner current) nil)
      (eikonal.document:*strict-document-transactions*
       (error 'doc:thread-ownership-error
              :operation operation
              :owner-thread owner
              :current-thread current))
      ((not *editor-thread-warned-p*)
       (setf *editor-thread-warned-p* t)
       (warn "~a 在 editor 线程之外调用（editor ~a，当前 ~a）；GUI 编辑应留在 frame 线程。"
             operation owner current))
      (t nil))))
