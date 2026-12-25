;;; check-chat-single-process-header.lisp --- 单条过程组只画一行「思考」标题
;;;
;;;   sbcl --non-interactive --load dev/probes/check-chat-single-process-header.lisp
;;;
;;; 用户 2026-12-25 截图：思考栏是双重折叠 —— 两行「思考」标题嵌套。外行是过程组
;;; 的抬头（:CHAT-PROCESS-GROUP 块的第一行），内行是成员消息自己的过程折叠行
;;; （MESSAGE-FLAT-NODES 默认 :HEADER T）。单条过程组的抬头就是那条消息自己的折叠
;;; 行，成员行不能再画一遍标题。
;;;
;;; 探针用主题化的外观（:PROCESS T）：纯文本档的过程行是角色名，不是「思考」。
;;; 手动探针，不进 make test。

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.chat" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~a ~a~@[  ~a~]~%" (if ok "通过" "失败") name detail)
  (finish-output))

(defun collect-nodes (nodes)
  (loop for node in nodes
        append (cons node (collect-nodes (eikonal.document:node-children node)))))

(defun node-texts (nodes)
  (loop for node in (collect-nodes nodes)
        for text = (ignore-errors (eikonal.document:node-text node))
        when (and (stringp text) (plusp (length text)))
          collect text))

(defun title-nodes (nodes)
  "投影里带「思考」标题的文本节点（每个折叠行一个）。"
  (remove-if-not (lambda (node)
                   (let ((text (ignore-errors (eikonal.document:node-text node))))
                     (and (stringp text) (search "思考" text))))
                 (collect-nodes nodes)))

(defun member-title-nodes (nodes)
  "其中属于过程组成员行（:GROUP-MEMBER）的那些。"
  (remove-if-not (lambda (node)
                   (getf (eikonal.document:node-attributes node) :group-member))
                 (title-nodes nodes)))

(let ((eikonal.chat::*meta-ink* :meta)
      ;; 主题化外观：过程行是「思考」标题（纯文本档是角色名）。
      (eikonal.chat:*chat-presentation*
        '(:role-header :process-only :time (:position :right) :process t)))
  (let* ((session (eikonal.chat:make-chat-session)))
    (eikonal.chat:chat-append-message session :user "q")
    (eikonal.chat:chat-append-message session :assistant "think line one"
                                       :kind :reasoning)
    (flet ((projection (group-open message-expanded)
             (let ((eikonal.chat:*group-expanded-p*
                     (lambda (key) (declare (ignore key)) group-open))
                   (eikonal.chat:*message-expanded-p*
                     (lambda (message) (declare (ignore message)) message-expanded)))
               (eikonal.chat:chat-session-flat-nodes session))))
      (let* ((open (projection t t))
             (open-texts (node-texts open)))
        (check "展开的单条过程组只有一行「思考」标题"
               (= 1 (length (title-nodes open)))
               (format nil "标题数=~d 成员标题=~d"
                       (length (title-nodes open)) (length (member-title-nodes open))))
        (check "展开的单条过程组不再有成员行自己的「思考」标题"
               (zerop (length (member-title-nodes open))))
        (check "展开的单条过程组正文仍然铺出来"
               (some (lambda (text) (search "think line one" text)) open-texts)
               (format nil "文本=~s" open-texts))
        (check "折叠的单条过程组也只有一行「思考」标题"
               (= 1 (length (title-nodes (projection nil t))))
               (format nil "标题数=~d" (length (title-nodes (projection nil t)))))
        (check "消息自己的折叠状态不再多出一行标题"
               (= 1 (length (title-nodes (projection t nil))))
               (format nil "标题数=~d" (length (title-nodes (projection t nil)))))
        (check "单条组的正文不靠消息自己的折叠状态（展开组里就铺）"
               (let ((texts (node-texts (projection t nil))))
                 (some (lambda (text) (search "think line one" text)) texts)))))))

(let ((eikonal.chat::*meta-ink* :meta)
      (eikonal.chat:*chat-presentation*
        '(:role-header :process-only :time (:position :right) :process t)))
  (let* ((session (eikonal.chat:make-chat-session)))
    (eikonal.chat:chat-append-message session :user "q")
    (eikonal.chat:chat-append-message session :assistant "think one" :kind :reasoning)
    (eikonal.chat:chat-append-message session :assistant "call"
                                       :kind :tool-call :tool-name "bash")
    (let* ((eikonal.chat:*group-expanded-p* (lambda (key) (declare (ignore key)) t))
           (eikonal.chat:*message-expanded-p* (lambda (message) (declare (ignore message)) t))
           (nodes (eikonal.chat:chat-session-flat-nodes session)))
      ;; 多条过程组的抬头是总账行，成员继续各留自己的折叠行，不受单条组那条规则影响。
      (check "多条过程组：成员行仍然留着自己的「思考」折叠行"
             (= 1 (length (member-title-nodes nodes)))
             (format nil "成员标题=~d 标题数=~d 文本=~s"
                     (length (member-title-nodes nodes))
                     (length (title-nodes nodes))
                     (node-texts nodes))))))

(format t "~&@@@ 单条过程组标题探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
