;;; hyperlink 的查询与命令边界，以及每窗的命中/选中/编辑状态（HX1）。
;;;
;;; 这一层实现统一 OPEN-LINK、surface/聊天命中、插入/编辑命令、`link` face 与
;;; M-N/M-P 导航历史；边界仍然清楚：
;;;
;;;   * 查询是 document 上的纯函数：HYPERLINK-AT-POSITION / HYPERLINKS-IN-DOCUMENT；
;;;   * follow 查询把 hyperlink 与 cross-reference 放在同一个谓词下：
;;;     FOLLOW-TARGET-AT-POSITION / FOLLOW-TARGETS-IN-DOCUMENT；
;;;   * 当前命中/选中/编辑草稿属于 view state（每窗一份），不属于 hyperlink
;;;     对象，也不属于任何全局变量；
;;;   * 打开/编辑/导航命令只改 view state 与 document 事务，不加第二份真相。
;;;
;;; 见 eikonal/documentation/hyperlink-system.md。
(cl:in-package #:eikonal.hyperlink)

;;; ---------------------------------------------------------------------------
;;; 链接值
;;; ---------------------------------------------------------------------------

(defun hyperlink-target (thing)
  "THING 指向的目标：hyperlink-object 取 URL，字符串原样，其余 NIL。

打开策略按这个值分派；hyperlink 对象本身不记「打开过/当前」这类状态。"
  (typecase thing
    (hyperlink-object (hyperlink-url thing))
    (string thing)
    (t nil)))

;;; ---------------------------------------------------------------------------
;;; document 上的查询（纯函数）
;;; ---------------------------------------------------------------------------

(defun %node-follow-object (node)
  "NODE 里的 follow 值（hyperlink URL / cross-reference 对象），没有就 NIL。"
  (when (eq (doc:node-kind node) :inline-object)
    (let ((object (doc:node-object node)))
      (when (followable-p object)
        (follow-target-of object)))))

(defun follow-target-at-position (document position)
  "POSITION 处的可打开目标，返回 (values 目标 节点/对象)。

行内 followable 对象与带 :LINK 属性的 text-run 都算，别处返回 NIL。
HYPERLINK-AT-POSITION 只认超链接；这个函数是 M-n/M-p 与点击共用的宽口径。"
  (let ((node (doc:document-node-at document
                                    (doc:document-position-index position))))
    (when node
      (cond
        ((eq (doc:node-kind node) :inline-object)
         (let ((object (doc:node-object node)))
           (when (followable-p object)
             (values (follow-target-of object) object))))
        ((eq (doc:node-kind node) :text)
         (let ((target (getf (doc:node-attributes node) :link)))
           (when target (values target node))))
        (t nil)))))

(defun follow-targets-in-document (document)
  "DOCUMENT 里所有可打开目标，按节点顺序：(:index :target :object) 的 plist 表。"
  (loop for index from 0 below (doc:document-node-count document)
        for node = (doc:document-node-at document index)
        for object = (and (eq (doc:node-kind node) :inline-object)
                          (doc:node-object node))
        for target = (cond ((and object (followable-p object))
                            (follow-target-of object))
                           ((eq (doc:node-kind node) :text)
                            (getf (doc:node-attributes node) :link)))
        when target
          collect (list :index index :target target
                        :object (if (and object (followable-p object)) object node))))

(defun hyperlink-at-position (document position)
  "POSITION 处的超链接，返回 (values 目标 节点/对象)；text-run 的 :LINK 也算。"
  (let ((node (doc:document-node-at document
                                    (doc:document-position-index position))))
    (when node
      (cond
        ((eq (doc:node-kind node) :inline-object)
         (let ((object (doc:node-object node)))
           (when (typep object 'hyperlink-object)
             (values (hyperlink-url object) object))))
        ((eq (doc:node-kind node) :text)
         (let ((target (getf (doc:node-attributes node) :link)))
           (when target (values target node))))
        (t nil)))))

(defun hyperlinks-in-document (document)
  "DOCUMENT 里的所有超链接，按节点顺序：(:index :target :object) 的 plist 表。"
  (loop for index from 0 below (doc:document-node-count document)
        for node = (doc:document-node-at document index)
        for object = (and (eq (doc:node-kind node) :inline-object)
                          (doc:node-object node))
        for target = (cond ((typep object 'hyperlink-object)
                            (hyperlink-url object))
                           ((eq (doc:node-kind node) :text)
                            (getf (doc:node-attributes node) :link)))
        when target
          collect (list :index index :target target
                        :object (if (typep object 'hyperlink-object) object node))))

(defun hyperlink-at-point (session)
  "SESSION 光标处的超链接，语义同 HYPERLINK-AT-POSITION。"
  (hyperlink-at-position (base:session-document session)
                         (base:view-state-caret (base:session-view-state session))))

;;; ---------------------------------------------------------------------------
;;; 每窗状态
;;; ---------------------------------------------------------------------------

(defclass hyperlink-view-state ()
  ((hit :initform nil :accessor hyperlink-view-state-hit
        :documentation "这个窗格当前命中的链接（URL 或对象）；别的窗格看不见。")
   (selected :initform nil :accessor hyperlink-view-state-selected
             :documentation "这个窗格当前选中的 HYPERLINK-OBJECT（编辑入口用）。")
   (edit :initform nil :accessor hyperlink-view-state-edit
         :documentation "这个窗格的链接编辑草稿 plist（label/url/title）。")
   (history :initform '() :accessor hyperlink-view-state-history
            :documentation "这个窗格的 follow 历史（HX1.4：URL 与 cross-reference 对象）。")
   (forward :initform '() :accessor hyperlink-view-state-forward
            :documentation "这个窗格的前进历史。"))
  (:documentation
   "A window's hyperlink/follow state: what the pointer is over, what is
selected, the edit draft, and this window's back history.

It lives in the DOCUMENT-VIEW-STATE of one surface, so two windows on the same
document are independent and nothing global names an \"active link\".  None of
it is part of HYPERLINK-OBJECT: the object stays data."))

(defun hyperlink-state (view-state &key (create t))
  "VIEW-STATE 的 hyperlink 状态；CREATE 为真时按需创建。"
  (or (base:view-state-package-state view-state :hyperlink)
      (when create
        (let ((state (make-instance 'hyperlink-view-state)))
          (setf (base:view-state-package-state view-state :hyperlink) state)
          state))))

(defvar *recording-hyperlink-history-p* t)

(defun current-hyperlink-view-state ()
  (let ((session (eb:current-document-session)))
    (and session (base:session-view-state session))))

(defun note-followed (target)
  "把一个刚打开的 follow 目标记进当前窗格历史；同一目标连续打开不重复。

TARGET 是 URL 字符串或 cross-reference 等对象；hyperlink / cross-reference
公用这一条历史（HX1.4）。"
  (when *recording-hyperlink-history-p*
    (let ((state (and (current-hyperlink-view-state)
                      (hyperlink-state (current-hyperlink-view-state) :create t))))
      (when state
        (unless (equal target (first (hyperlink-view-state-history state)))
          (push target (hyperlink-view-state-history state)))
        (setf (hyperlink-view-state-forward state) '())))))

(defun install-hyperlink-open-hook ()
  "把历史记录挂到核心的 *LINK-OPENED-HOOK*（字符串链接打开成功时调用）。"
  (setf eb:*link-opened-hook* #'note-followed))

(defun hyperlink-history-back ()
  "回到本窗格上一个 follow 目标；返回目标或 NIL。"
  (let* ((view-state (current-hyperlink-view-state))
         (state (and view-state (hyperlink-state view-state :create nil)))
         (history (and state (hyperlink-view-state-history state))))
    (when (and history (rest history))
      (let ((current (pop (hyperlink-view-state-history state)))
            (previous (second history)))
        (push current (hyperlink-view-state-forward state))
        (let ((*recording-hyperlink-history-p* nil))
          (eb:open-link previous))
        previous))))

(defun hyperlink-history-forward ()
  "本窗格下一个 follow 目标（后退之后）；返回目标或 NIL。"
  (let* ((view-state (current-hyperlink-view-state))
         (state (and view-state (hyperlink-state view-state :create nil)))
         (forward (and state (hyperlink-view-state-forward state))))
    (when forward
      (let ((target (pop (hyperlink-view-state-forward state))))
        (push target (hyperlink-view-state-history state))
        (let ((*recording-hyperlink-history-p* nil))
          (eb:open-link target))
        target))))

(eb:define-user-command (hyperlink-back
                         :name "Go back in hyperlink history"
                         :command-table eb:global-table) ()
  "链接/引用后退（每窗独立）。"
  (or (hyperlink-history-back)
      (display-message "没有更早的链接")))

(eb:define-user-command (hyperlink-forward
                         :name "Go forward in hyperlink history"
                         :command-table eb:global-table) ()
  "链接/引用前进（每窗独立）。"
  (or (hyperlink-history-forward)
      (display-message "没有更晚的链接")))

(install-hyperlink-open-hook)

(defun clear-hyperlink-state (view-state)
  "清空这一窗的命中/选中/编辑草稿/历史；返回真当它原来有状态。

同一份 document 的其他窗格不受影响。"
  (let ((state (base:view-state-package-state view-state :hyperlink)))
    (when state
      (setf (hyperlink-view-state-hit state) nil
            (hyperlink-view-state-selected state) nil
            (hyperlink-view-state-edit state) nil
            (hyperlink-view-state-history state) '()
            (hyperlink-view-state-forward state) '())
      t)))

;;; ---------------------------------------------------------------------------
;;; follow 导航：一个只读/可编辑 surface 里按节点顺序走可打开目标。
;;; ---------------------------------------------------------------------------

(defun follow-targets-in-session (session)
  "SESSION 的 document 里所有可打开目标（按节点顺序）。"
  (follow-targets-in-document (base:session-document session)))

(defun session-follow-index (session)
  (doc:document-position-index
   (base:view-state-caret (base:session-view-state session))))

(defun goto-follow-target (session direction)
  "DIRECTION 为 :NEXT/:PREVIOUS；把光标放到下一个可打开节点，返回目标。"
  (let* ((targets (follow-targets-in-session session))
         (index (session-follow-index session))
         (target (if (eq direction :next)
                     (find-if (lambda (entry) (> (getf entry :index) index)) targets)
                     (car (last (remove-if (lambda (entry)
                                             (>= (getf entry :index) index))
                                           targets))))))
    (when target
      (base:session-set-caret
       session
       (base:document-block-start-position
        (base:session-document session)
        (doc:make-document-position (getf target :index) 0)))
      (eb:refresh-current-pane clim:*application-frame*)
      (getf target :target))))

(eb:define-user-command (hyperlink-goto-next
                         :name "Go to next hyperlink"
                         :command-table eb:global-table) ()
  "把光标移到本窗格下一个链接/引用。"
  (let ((session (eb:current-document-session)))
    (if session
        (or (goto-follow-target session :next)
            (display-message "后面没有链接了"))
        (display-message "当前没有 document session"))))

(eb:define-user-command (hyperlink-goto-previous
                         :name "Go to previous hyperlink"
                         :command-table eb:global-table) ()
  "把光标移到本窗格上一个链接/引用。"
  (let ((session (eb:current-document-session)))
    (if session
        (or (goto-follow-target session :previous)
            (display-message "前面没有链接了"))
        (display-message "当前没有 document session"))))
