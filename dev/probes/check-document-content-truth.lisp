;;; check-document-content-truth.lisp --- UC1.0：内容权威源按 backend 的审计探针。
;;;
;;;   sbcl --non-interactive --load dev/probes/check-document-content-truth.lisp
;;;
;;; 口径（batch11 包内 UC1 任务页 §0.5、§D1）：
;;;   `:BUFFER` / `:TREE` 的权威源是 document/buffer 的节点树；
;;;   `:BUILDER`/chat 的权威源是 builder/message list，document 是投影；
;;;   layout cache / text index / record / plain text 都是派生，按自己的键失效，
;;;   不能反向写回内容。
;;;
;;; 断言按 backend 分，不写“全局唯一 document”；编辑后投影必须跟随节点。
;;; 不是门禁，不进 `make test`。

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.base" :silent t)
  (ql:quickload "eikonal.typesetting" :silent t)
  (ql:quickload "eikonal.chat" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  (finish-output)
  ok)

(defun class-slot-names (class-name)
  (let ((class (find-class class-name nil)))
    (when class
      (ignore-errors (sb-mop:finalize-inheritance class))
      (ignore-errors
        (mapcar #'sb-mop:slot-definition-name
                (sb-mop:class-slots class))))))

(defun flat-offset (document position)
  "根层位置在整篇 plain text 里的偏移（探针用；不做嵌套）。"
  (let ((index (eikonal.document:document-position-index position))
        (offset (eikonal.document:document-position-offset position)))
    (+ offset
       (loop for i below index
             sum (length (eikonal.document:node-plain-text
                          (eikonal.document:document-node-at document i)))))))

(defun empty-range (position)
  (eikonal.document:make-document-range position position))

(defun insert-text-at (session index offset text)
  (eikonal.base:session-edit
   session :insert-nodes
   :range (empty-range
           (eikonal.document:make-document-position index offset))
   :nodes (list (eikonal.document:make-text-run text))))

;;; ---------------------------------------------------------------------------
;;; 1. :BUFFER —— buffer 的 text-document 是权威源
;;; ---------------------------------------------------------------------------

(let* ((buffer (eikonal.base:make-text-buffer-from-string "alpha beta"))
       (session (eikonal.base:make-buffer-document-session buffer)))
  (check "buffer 自己就是 document（正文没有第二份）"
         (typep buffer 'eikonal.document:document))
  (check "buffer-text 与 document-plain-text 同口径"
         (string= (eikonal.base:buffer-text buffer)
                  (eikonal.document:document-plain-text buffer))
         (format nil "buffer=~s plain=~s"
                 (eikonal.base:buffer-text buffer)
                 (eikonal.document:document-plain-text buffer)))
  (check "text-buffer 没有第二 content 槽"
         (let ((names (class-slot-names 'eikonal.buffer:text-buffer)))
           (and names
                (null (intersection '(%text %content %source %string %body %buffer-text)
                                   names)))))
  (check "buffer 的 annotations 不是投影（span 唯一存储）"
         (not (eikonal.document:document-annotations-projection-p buffer)))
  (check "simple-document 的 annotations 不是投影"
         (not (eikonal.document:document-annotations-projection-p
               (eikonal.document:make-simple-document
                :nodes (list (eikonal.document:make-text-run "x"))))))
  (insert-text-at session 0 5 " gamma")
  (check "buffer 编辑后正文跟随节点（不是反向写缓存）"
         (and (string= "alpha gamma beta" (eikonal.base:buffer-text buffer))
              (string= (eikonal.base:buffer-text buffer)
                       (eikonal.document:document-plain-text buffer)))
         (format nil "buffer=~s" (eikonal.base:buffer-text buffer)))
  (check "buffer 的修订号由编辑推进"
         (plusp (eikonal.document:document-revision buffer))))

;;; ---------------------------------------------------------------------------
;;; 2. :TREE —— 节点树是权威源，纯文本索引按 revision 失效
;;; ---------------------------------------------------------------------------

(let* ((tree (eikonal.file-io:make-tree-document
              :nodes (list (eikonal.document:make-text-run "one")
                           (eikonal.document:make-line-break)
                           (eikonal.document:make-text-run "two"))))
       (session (eikonal.base:make-document-session tree :backend :tree))
       (index (eikonal.file-io:tree-document-text-index tree))
       (revision (eikonal.document:document-revision tree)))
  (check "tree 的正文由节点拼出"
         (string= (format nil "one~%two")
                  (eikonal.document:document-plain-text tree))
         (format nil "plain=~s" (eikonal.document:document-plain-text tree)))
  (check "text index 是派生：revision 与 document 一致"
         (= (eikonal.file-io::tree-text-index-revision index) revision))
  (check "text index 长度与 document-plain-text 一致"
         (= (eikonal.file-io:tree-document-text-length tree)
            (length (eikonal.document:document-plain-text tree))))
  (insert-text-at session 0 3 "!")
  (check "tree 编辑后 plain text 跟随节点"
         (string= (format nil "one!~%two")
                  (eikonal.document:document-plain-text tree))
         (format nil "plain=~s" (eikonal.document:document-plain-text tree)))
  (check "tree 编辑后 text index 按新 revision 重建"
         (and (= (eikonal.file-io::tree-text-index-revision
                  (eikonal.file-io:tree-document-text-index tree))
                 (eikonal.document:document-revision tree))
              (= (eikonal.file-io:tree-document-text-length tree)
                 (length (eikonal.document:document-plain-text tree))))))

;;; ---------------------------------------------------------------------------
;;; 3. :BUILDER —— document 是投影，写入口必须拒绝
;;; ---------------------------------------------------------------------------

(let* ((document (eikonal.document:make-simple-document
                  :nodes (list (eikonal.document:make-text-run "projected"))))
       (session (eikonal.base:make-document-session document :backend :builder))
       (condition (handler-case
                      (progn
                        (insert-text-at session 0 0 "x")
                        nil)
                    (error (error) error))))
  (check "builder backend 拒绝写（document 是投影，不是源）"
         (typep condition 'eikonal.document:document-immutable-error)
         (format nil "condition=~a" (and condition (type-of condition))))
  (check "builder 拒绝后内容未变"
         (string= "projected" (eikonal.document:document-plain-text document))))

;;; ---------------------------------------------------------------------------
;;; 4. 派生投影：layout cache 按自己的键失效，不是“只看 revision”
;;; ---------------------------------------------------------------------------

(let* ((document (eikonal.document:make-simple-document
                  :nodes (list (eikonal.document:make-text-run "hello world"))))
       (metrics (eikonal.typesetting:make-fixed-metrics)))
  (eikonal.typesetting:layout-cache-clear)
  (let* ((first (eikonal.typesetting:typeset-document
                 document metrics :width 200))
         (same (eikonal.typesetting:typeset-document
                document metrics :width 200))
         (narrow (eikonal.typesetting:typeset-document
                  document metrics :width 100)))
    (check "同 document/宽度/度量 -> 复用同一个 layout" (eq first same))
    (check "宽度变化 -> 新 layout（key 含宽度）" (not (eq first narrow)))
    ;; 只动 edit-epoch（内容 revision 不变）：layout 仍必须失效，证明键不是
    ;; “只看 revision”。这一点是 §1.1 的合同，不是实现细节。
    (eikonal.document::note-document-edit-epoch document)
    (let ((after-epoch (eikonal.typesetting:typeset-document
                        document metrics :width 200)))
      (check "edit-epoch 变化 -> 新 layout（key 不是只看 revision）"
             (not (eq first after-epoch)))
      (check "layout version 单调递增"
             (> (eikonal.typesetting:layout-version after-epoch)
                (eikonal.typesetting:layout-version first)))
      (eikonal.document:document-add-annotation
       document
       (eikonal.document:make-annotation
        (eikonal.document:make-document-position 0 0)
        (eikonal.document:make-document-position 0 5)
        '(:ink :red)))
      (let ((after-annotation (eikonal.typesetting:typeset-document
                               document metrics :width 200)))
        (check "annotation 变化 -> 新 layout（key 含注解指纹）"
               (not (eq after-epoch after-annotation)))))))

;;; ---------------------------------------------------------------------------
;;; 5. annotation 平移：派生数据跟随节点，不是第二份内容
;;; ---------------------------------------------------------------------------

(let* ((document (eikonal.document:make-simple-document
                  :nodes (list (eikonal.document:make-text-run "alpha beta"))))
       (annotation (eikonal.document:make-annotation
                    (eikonal.document:make-document-position 0 6)
                    (eikonal.document:make-document-position 0 10)
                    '(:ink :red))))
  (eikonal.document:document-add-annotation document annotation)
  (eikonal.document:document-insert
   document (eikonal.document:make-document-position 0 0)
   (list (eikonal.document:make-text-run "XXX")))
  (let ((mapped (first (eikonal.document:document-annotations document))))
    (check "annotation 随编辑平移（不丢、不复制）"
           (and mapped
                (= (flat-offset document
                                (eikonal.document:annotation-start mapped))
                   9)
                (= (flat-offset document
                                (eikonal.document:annotation-end mapped))
                   13))
           (format nil "start=~s end=~s"
                   (and mapped (flat-offset
                                document
                                (eikonal.document:annotation-start mapped)))
                   (and mapped (flat-offset
                                document
                                (eikonal.document:annotation-end mapped)))))))

;;; ---------------------------------------------------------------------------
;;; 6. 对象 identity：一个来源，编辑后不换对象
;;; ---------------------------------------------------------------------------

(let* ((object (eikonal.document:make-placeholder :name "probe-object"))
       (document (eikonal.document:make-simple-document
                  :nodes (list (eikonal.document:make-text-run "a")
                               (eikonal.document:make-inline-object object)
                               (eikonal.document:make-text-run "b")))))
  (check "inline object identity 唯一（document 节点持有原对象）"
         (eq object (eikonal.document:node-object
                     (eikonal.document:document-node-at document 1))))
  (eikonal.document:document-insert
   document (eikonal.document:make-document-position 0 1)
   (list (eikonal.document:make-text-run "Z")))
  (check "前面的文字编辑不会替换对象（identity 稳定）"
         (eq object (eikonal.document:node-object
                     (eikonal.document:document-node-at document 2)))
         (format nil "nodes=~d" (eikonal.document:document-node-count document))))

;;; ---------------------------------------------------------------------------
;;; 7. 审计发现的第二真相 / 失效缺口（UC1.1 要收口；今天是红）
;;; ---------------------------------------------------------------------------

;; 7a. 命令事务内节点已经变了，revision 要到提交才动；只按 revision 失效的
;; text index 会返回旧长度。投影的失效键必须包含 edit-epoch（或节点变更）。
(let* ((tree (eikonal.file-io:make-tree-document
              :nodes (list (eikonal.document:make-text-run "one")))))
  (eikonal.file-io:tree-document-text-length tree) ; 预热索引
  (let ((stale nil))
    (eikonal.document:with-document-command-transaction (tree)
      (eikonal.document:document-insert
       tree (eikonal.document:make-document-position 0 0)
       (list (eikonal.document:make-text-run "ZZ")))
      (setf stale (eikonal.file-io:tree-document-text-length tree)))
    (check "命令事务内 text index 跟随节点（key 含 edit-epoch）"
           (= stale (length (eikonal.document:document-plain-text tree)))
           (format nil "index=~s plain=~s"
                   stale (length (eikonal.document:document-plain-text tree))))))

;; 7b. text-buffer 的 span 唯一存储是 annotations；decorations 是它的
;; (行, 列) 投影，不再是第二份可写列表。
(let* ((buffer (eikonal.base:make-text-buffer-from-string "alpha beta")))
  (eikonal.document:document-add-annotation
   buffer
   (eikonal.document:make-annotation
    (eikonal.document:make-document-position 0 6)
    (eikonal.document:make-document-position 0 10)
    '(:ink :red)))
  (eikonal.document:document-insert
   buffer (eikonal.document:make-document-position 0 0)
   (list (eikonal.document:make-text-run "X")))
  (check "buffer 的 annotations 存在 %annotations 槽（唯一存储）"
         (= 1 (length (slot-value buffer 'eikonal.document::%annotations)))
         (format nil "stored=~s"
                 (slot-value buffer 'eikonal.document::%annotations)))
  (check "annotations 仍随编辑平移（内容没丢）"
         (= 1 (length (eikonal.document:document-annotations buffer))))
  (check "decorations 从 annotations 投影（行/列随编辑平移）"
         (let ((decoration (first (eikonal.base:buffer-decorations buffer))))
           (and decoration
                (= 0 (eikonal.base:decoration-start-line decoration))
                (= 7 (eikonal.base:decoration-start-column decoration))
                (= 0 (eikonal.base:decoration-end-line decoration))
                (= 11 (eikonal.base:decoration-end-column decoration))))))

;; 7c. §0.5 的 :BUILDER 行必须有生产者：chat 投影 document 带 provenance，
;; GUI 的只读 session 按 provenance 选 :builder。
(let* ((chat (eikonal.chat:make-chat-session))
       (document (eikonal.chat:chat-session-document chat)))
  (check "chat 投影 document 的 provenance 是 :builder"
         (eq :builder (eikonal.document:document-projection document))
         (format nil "projection=~s"
                 (eikonal.document:document-projection document)))
  (check "源 document 的 provenance 是 NIL"
         (null (eikonal.document:document-projection
                (eikonal.document:make-simple-document
                 :nodes (list (eikonal.document:make-text-run "x")))))))
(let* ((file (merge-pathnames "../../code/gui/clim-esa/document-editor.lisp"
                              *load-truename*))
       (text (ignore-errors (uiop:read-file-string file))))
  (check "只读/chat session 按 provenance 选 :builder（§0.5）"
         (and text (search ":backend :builder" text))
         "make-read-only-session 必须对 :builder 投影走 :builder backend"))

;;; ---------------------------------------------------------------------------
;;; 8. chat/builder 的投影接口：消息列表是源，节点是投影
;;; ---------------------------------------------------------------------------

(let* ((chat (eikonal.chat:make-chat-session)))
  (eikonal.chat:chat-append-message chat :user "hello")
  (eikonal.chat:chat-append-message chat :assistant "world")
  (let* ((document (eikonal.chat:chat-session-document chat :flat t))
         (text (eikonal.document:document-plain-text document))
         (messages (eikonal.chat:chat-session-messages chat)))
    (check "chat 投影正文来自 message list"
           (and (search "hello" text) (search "world" text))
           (format nil "text=~s" text))
    (check "chat 投影的节点数/消息数不互相冒充（2 条消息 -> 一个投影文档）"
           (and (= 2 (length messages))
                (= 2 (eikonal.chat:chat-session-message-count chat))))
    ;; 投影是只读的：改 document 不能回写 message list，message list 也不因投影变化。
    (eikonal.document:document-insert
     document (eikonal.document:make-document-position 0 0)
     (list (eikonal.document:make-text-run "X")))
    (check "改投影 document 不回写 message list（源仍是 message list）"
           (not (search "X" (eikonal.chat:chat-message-text
                             (first (eikonal.chat:chat-session-messages chat)))))
           (format nil "first=~s"
                   (eikonal.chat:chat-message-text
                    (first (eikonal.chat:chat-session-messages chat)))))))

;;; ---------------------------------------------------------------------------

(format t "~&@@@ 内容权威源探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ DOCUMENT-CONTENT-TRUTH-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ DOCUMENT-CONTENT-TRUTH-FAILED~%") (uiop:quit 1)))
