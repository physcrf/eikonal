;;; check-chat-persona-card.lisp --- 身份选择卡不再出现 auto 项（用户 2026-12-15）。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-chat-persona-card.lisp
;;;
;;; 身份卡片（choose-from-list，:eyebrow "身份"）原来第一项是 auto（:value nil）。
;;; 用户 2026-12-15：「身份卡片里面把 auto 去掉」——卡片只列登记身份本身；
;;; 当前会话身份为 NIL（旧会话）时默认停在第一个身份，不另造 auto 项。
;;; 2026-12-26：默认身份增加 eikonal-engineer（eikonal工程师）；卡片仍以 Lisp master 开头。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name (and (not ok) detail))
  (finish-output)
  ok)

(let* ((session (make-instance 'eikonal.chat:chat-session))
       (items (eikonal.editor.base::chat-persona-choice-items session))
       (labels (mapcar (lambda (item) (getf item :label)) items))
       (values (mapcar (lambda (item) (getf item :value)) items))
       (names (eikonal.chat:chat-persona-names)))
  (format t "~&@@@ 参考：条目数=~d 标签=~s 身份名=~s~%" (length items) labels names)
  (check "身份卡片非空且每项都有 :VALUE（没有 auto 的 NIL 项）"
         (and items
              (every (lambda (item)
                       (let ((v (getf item :value)))
                         (and v (eikonal.chat:chat-persona-p v))))
                     items))
         (format nil "values=~s labels=~s" values labels))
  (check "身份卡片里没有 auto 标签"
         (not (some (lambda (label)
                      (and (stringp label)
                           (search "auto" label :test #'char-equal)))
                    labels))
         (format nil "labels=~s" labels))
  (check "条目数 = 登记身份数（不再多一个 auto）"
         (= (length items) (length (rest names)))
         (format nil "items=~d names=~d" (length items) (length names)))
  (check "身份为 NIL 时默认索引指向第一个身份（不是 auto）"
         (= (eikonal.editor.base::chat-persona-choice-default-index items) 0)
         (format nil "default=~s"
                 (eikonal.editor.base::chat-persona-choice-default-index items)))
  (check "第一个身份仍是 Lisp master（自动默认没换）"
         (and (eq :lisp-master (getf (first items) :value))
              (eq :lisp-master (eikonal.chat:chat-persona-for-path nil)))
         (format nil "first=~s auto=~s"
                 (getf (first items) :value)
                 (eikonal.chat:chat-persona-for-path nil)))
  (check "默认卡片里有 eikonal工程师"
         (and (eikonal.chat:chat-persona-p :eikonal-engineer)
              (member "eikonal工程师" labels :test #'string=)
              (search "Eikonal 工程师"
                      (or (eikonal.chat:chat-persona-summary :eikonal-engineer) "")))
         (format nil "labels=~s summary=~s"
                 labels
                 (eikonal.chat:chat-persona-summary :eikonal-engineer)))
  (check "eikonal工程师 中文别名可解析"
         (eq :eikonal-engineer
             (eikonal.chat:chat-persona-from-name "eikonal工程师"))
         (format nil "parsed=~s"
                 (eikonal.chat:chat-persona-from-name "eikonal工程师")))
  (check "eikonal工程师 前缀能反查到状态栏标签"
         (equal "eikonal工程师"
                (eikonal.chat:chat-persona-label-for-prefix
                 (eikonal.chat:chat-persona-prefix :eikonal-engineer)))
         (format nil "label=~s"
                 (eikonal.chat:chat-persona-label-for-prefix
                  (eikonal.chat:chat-persona-prefix :eikonal-engineer))))
  (setf (eikonal.chat:chat-session-persona session) :eikon-document-expert)
  (let* ((items (eikonal.editor.base::chat-persona-choice-items session))
         (current (position-if (lambda (item) (getf item :current-p)) items)))
    (check "选中身份后 :CURRENT-P 落在对应条目"
           (and current (eq :eikon-document-expert (getf (nth current items) :value)))
           (format nil "current=~s items=~s" current
                   (mapcar (lambda (i) (getf i :label)) items)))))

(format t "~&@@@ CHAT-PERSONA-CARD：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ CHAT-PERSONA-CARD-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ CHAT-PERSONA-CARD-FAILED~%") (uiop:quit 1)))
