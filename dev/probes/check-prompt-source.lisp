;;; check-prompt-source.lisp --- NY1.1: prompt/source/session 纯层合同。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --disable-debugger \
;;;     --load dev/probes/check-prompt-source.lisp
;;;
;;; 不打开 frame：验证 source 顺序、过滤、marks 身份、选中身份、actions 与结果回调。
(cl:in-package #:cl-user)

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_RUN") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defun labels-of (suggestions)
  (mapcar #'eikonal.editor.base:suggestion-label suggestions))

(defun values-of (suggestions)
  (mapcar #'eikonal.editor.base:suggestion-value suggestions))

(let* ((items (list (eikonal.editor.base:make-suggestion :value :a :label "Alpha")
                    (eikonal.editor.base:make-suggestion :value :b :label "Beta")
                    (eikonal.editor.base:make-suggestion :value :c :label "Gamma")))
       (source (eikonal.editor.base:make-prompt-source
                :name "test" :kind :test :items items))
       (session (eikonal.editor.base:make-prompt-session
                 :sources (list source))))
  (check "session 建好" (eikonal.editor.base:prompt-session-p session))
  (check "初始 all-suggestions 保持 source 顺序"
         (equal '(:a :b :c) (values-of
                            (eikonal.editor.base:prompt-session-all-suggestions
                             session))))
  (check "suggestion 带全局 source-index"
         (equal '(0 1 2)
                (mapcar #'eikonal.editor.base:suggestion-source-index
                        (eikonal.editor.base:prompt-session-all-suggestions
                         session))))
  (check "默认当前项是第一项"
         (equal :a
                (eikonal.editor.base:suggestion-value
                 (eikonal.editor.base:prompt-session-current-suggestion
                  session))))
  (eikonal.editor.base:prompt-session-set-input session "be")
  (check "默认过滤按 label 子串缩小"
         (equal '("Beta")
                (labels-of
                 (eikonal.editor.base:prompt-session-suggestions session))))
  (check "过滤后当前项保留身份"
         (equal :b
                (eikonal.editor.base:suggestion-value
                 (eikonal.editor.base:prompt-session-current-suggestion
                  session))))
  ;; marks 按身份保留：先标 A，再过滤到 B。
  (eikonal.editor.base:prompt-session-set-input session "")
  (let ((suggestion (first
                     (eikonal.editor.base:prompt-session-all-suggestions
                      session))))
    (eikonal.editor.base:prompt-session-toggle-mark session suggestion))
  (eikonal.editor.base:prompt-session-set-input session "be")
  (check "mark 在过滤后仍保留"
         (equal '(:a)
                (eikonal.editor.base:prompt-session-marked-values session)))
  (check "marked-suggestions 不按过滤视图截断"
         (equal '("Alpha")
                (labels-of
                 (eikonal.editor.base:prompt-session-marked-suggestions
                  session))))
  (check "带 marks 的 selected-values 是全部 marked"
         (equal '(:a)
                (eikonal.editor.base:prompt-session-selected-values
                 session)))
  ;; 当前项被过滤掉后落到第一个可见项。
  (eikonal.editor.base:prompt-session-set-input session "ga")
  (check "当前项被过滤掉后回落到首项"
         (equal :c
                (eikonal.editor.base:suggestion-value
                 (eikonal.editor.base:prompt-session-current-suggestion
                  session)))))

;; 多 source：顺序、过滤与 source token。
(let* ((s1 (eikonal.editor.base:make-prompt-source
            :name "one" :token :one
            :items (list (eikonal.editor.base:make-suggestion
                          :value :one :label "One"))))
       (s2 (eikonal.editor.base:make-prompt-source
            :name "two" :token :two
            :items (list (eikonal.editor.base:make-suggestion
                          :value :two :label "Two"))))
       (session (eikonal.editor.base:make-prompt-session
                 :sources (list s1 s2))))
  (check "多 source 保持 source 顺序"
         (equal '(:one :two)
                (values-of
                 (eikonal.editor.base:prompt-session-all-suggestions
                  session))))
  (eikonal.editor.base:prompt-session-set-input session "t")
  (check "多 source 过滤后含 Two"
         (equal '(:two)
                (values-of
                 (eikonal.editor.base:prompt-session-suggestions session))))
  (check "marks 键含 source token"
         (let ((a (first
                   (eikonal.editor.base:prompt-session-all-suggestions
                    session))))
           (equal :one (car (eikonal.editor.base:suggestion-key a))))))

;; actions：默认 action 收到 values 与 session。
(let* ((seen nil)
       (action (list :name "记录"
                     :command (lambda (values session)
                                (setf seen (list values
                                                 (eikonal.editor.base:prompt-session-p
                                                  session))))))
       (source (eikonal.editor.base:make-prompt-source
                :name "actions" :items
                (list (eikonal.editor.base:make-suggestion :value :x :label "X"))
                :actions (list action)))
       (session (eikonal.editor.base:make-prompt-session
                 :sources (list source))))
  (check "source action 可被发现"
         (eq action (first (eikonal.editor.base:prompt-session-actions session))))
  (eikonal.editor.base:prompt-session-submit session)
  (check "默认 action 收到当前值的列表" (equal '(:x) (first seen)))
  (check "action 收到 session" (eq t (second seen)))
  (check "action submit 后 session done"
         (eikonal.editor.base:prompt-session-done session)))

;; 无 action 时交回回调，取消交回 (nil t)。
(let* ((result :unset)
       (cancelled :unset)
       (source (eikonal.editor.base:make-prompt-source
                :name "callback"
                :items (list (eikonal.editor.base:make-suggestion
                              :value :y :label "Y"))))
       (session (eikonal.editor.base:make-prompt-session
                 :sources (list source)
                 :callback (lambda (values cancelled-p)
                             (setf result values
                                   cancelled cancelled-p)))))
  (eikonal.editor.base:prompt-session-submit session)
  (check "无 action 回调 values 列表" (equal '(:y) result))
  (check "无 action 回调 cancelled=NIL" (eq nil cancelled))
  (let* ((cancel-result :unset)
         (cancel-cancelled :unset)
         (cancel-session
           (eikonal.editor.base:make-prompt-session
            :sources (list source)
            :callback (lambda (values cancelled-p)
                        (setf cancel-result values
                              cancel-cancelled cancelled-p)))))
    (eikonal.editor.base:prompt-session-submit cancel-session :cancel t)
  (check "取消回调 (nil t)"
           (and (null cancel-result) (eq t cancel-cancelled)))))

;; 异步 source：初始 constructor 先显示；每次输入换 generation；过期回调丢弃。
(let* ((pending nil)
       (refreshed nil)
       (source (eikonal.editor.base:make-prompt-source
                :name "async" :kind :async
                :items (list (eikonal.editor.base:make-suggestion
                              :value :old :label "Old"))
                :fetcher (lambda (input then)
                           (setf pending (list input then)))))
       (session (eikonal.editor.base:make-prompt-session
                 :sources (list source)
                 :refresh-callback (lambda (session source)
                                     (declare (ignore session source))
                                     (push :refreshed refreshed)))))
  (check "async source 先显示 constructor 结果"
         (equal '(:old)
                (values-of
                 (eikonal.editor.base:prompt-session-suggestions session))))
  (check "初始 refresh 已发异步请求"
         (and pending (string= "" (first pending))))
  (let ((first-pending (second pending)))
    (eikonal.editor.base:prompt-session-set-input session "o")
    (check "输入变化触发新一轮异步请求"
           (and pending (string= "o" (first pending))))
    (let ((second-pending (second pending)))
      (funcall first-pending
               (list (eikonal.editor.base:make-suggestion
                      :value :stale :label "Stale")))
      (check "过期 generation 的回调被丢弃"
             (equal '(:old)
                    (values-of
                     (eikonal.editor.base:prompt-session-all-suggestions
                      session))))
      (funcall second-pending
               (list (eikonal.editor.base:make-suggestion
                      :value :new :label "Other")))
      (check "当前 generation 的结果被接受"
             (equal '(:new)
                    (values-of
                     (eikonal.editor.base:prompt-session-suggestions
                      session))))
      (check "异步结果触发 refresh 回调"
             (equal '(:refreshed) refreshed)))))

(format t "~&@@@ 检查：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(sb-ext:quit :unix-status (if (zerop *failures*) 0 1))
