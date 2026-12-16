;;; check-chat-fold-row-preview.lisp --- 思考时的折叠行显示正文预览，不是「N 行 / M 字」
;;;
;;;   sbcl --non-interactive --load dev/probes/check-chat-fold-row-preview.lisp
;;;
;;; 2026-12-15：用户报 eikonal 思考时候的折叠行现在只有几行/多少字，要恢复成之前那种
;;; 截断信息。单条过程消息被 UD3.5 包成单条过程组后，组抬头走
;;; CHAT-PROCESS-GROUP-SUMMARY 的单条分支（CHAT-MESSAGE-FOLD-SUMMARY → N 行 / M 字）。
;;; 现在单条组抬头复用 CHAT-PROCESS-HEADER-NODES：图标 + 标题 + 正文第一行，按面板
;;; 宽度截断。
;;;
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

(defun group-block (document)
  (loop for index below (eikonal.document:document-node-count document)
        for node = (eikonal.document:document-node-at document index)
        when (and (eq (eikonal.document:node-kind node) :block)
                  (eq (eikonal.document:node-block-kind node) :chat-process-group))
          return node))

(defun group-header-icon (block)
  (loop for child in (eikonal.document:node-children block)
        when (eq (eikonal.document:node-kind child) :inline-object)
          return (eikonal.document:node-object child)))

(let* ((session (eikonal.chat:make-chat-session)))
  (eikonal.chat:chat-append-message session :user "q")
  (eikonal.chat:chat-append-message
   session :assistant
   (format nil "先看看目录里有没有相关文件，再决定怎么改。~%第二行不该出现在折叠行里。")
   :kind :reasoning)
  (let* ((eikonal.chat:*message-expanded-p* (lambda (message)
                                              (declare (ignore message)) nil))
         (eikonal.chat:*group-expanded-p* (lambda (key)
                                            (declare (ignore key)) nil))
         (eikonal.chat:*process-summary-fitter*
           (lambda (message text)
             (declare (ignore message))
             (concatenate 'string text "…[FIT]"))))
    (let* ((document (eikonal.chat:chat-session-document
                      session :flat t :live nil))
           (block (group-block document))
           (text (and block (eikonal.document:node-plain-text block))))
      (check "折叠行是单条过程组块"
             (not (null block)))
      (check "折叠行用「思考」那档图标，不再是总账的 sparkle"
             (let ((icon (and block (group-header-icon block))))
               (and icon
                    (eq (eikonal.chat:chat-icon-category icon) :think)))
             (let ((icon (and block (group-header-icon block))))
               (format nil "~s" (and icon (eikonal.chat:chat-icon-category icon)))))
      (check "折叠行保留「思考」标题"
             (and text (search "思考" text) t)
             (format nil "~s" text))
      (check "折叠行显示正文第一行的截断预览"
             (and text
                  (search "先看看目录里有没有相关文件" text)
                  (search "…[FIT]" text)
                  t)
             (format nil "~s" text))
      (check "折叠行不再显示行数/字数"
             (and text
                  (not (search " 行 / " text))
                  (not (search " 字" text)))
             (format nil "~s" text))
      (check "折叠行不带正文第二行"
             (and text (not (search "第二行" text)) t)
             (format nil "~s" text))
      ;; 展开后抬头只留标题，不在成员正文上面重复摘要。
      (let* ((eikonal.chat:*group-expanded-p* (lambda (key)
                                                (declare (ignore key)) t))
             (expanded-document (eikonal.chat:chat-session-document
                                 session :flat t :live nil))
             (expanded-block (group-block expanded-document))
             (expanded-text (and expanded-block
                                 (eikonal.document:node-plain-text expanded-block))))
        (check "展开后的抬头保留标题、不重复摘要"
               (and expanded-text
                    (search "思考" expanded-text)
                    (not (search "先看看目录里有没有相关文件" expanded-text))
                    t)
               (format nil "~s" expanded-text))))))

(format t "~&@@@ 折叠行预览探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
