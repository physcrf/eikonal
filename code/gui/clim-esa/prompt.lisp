;;; PROMPT.LISP --- NY1: 与视图无关的 prompt/source/session 模型。
;;;
;;; 这一层只做数据与流程：source 提供 suggestion，session 持有输入、过滤结果、
;;; 选中身份、marks、actions；绘制/焦点/按键由 chooser-pane 负责。suggestion 沿用
;;; chooser 条目的 plist（:label/:value/...），并额外带 :source-index/:source-token/
;;; :identity，所以既有 chooser-card 访问器可以直接用。
;;;
;;; 约定：
;;;   * source 的 filter 签名是 `(input suggestions)`，返回 suggestions；默认按 label
;;;     做大小写不敏感的子串匹配，和 chooser 的既有筛选一致。
;;;   * marks 以 `(source-token . suggestion-identity)` 为键，不依赖列表下标；过滤后
;;;     仍能保留，批量顺序由 all-suggestions 的稳定顺序决定。
;;;   * actions 可以是函数，或 `(:name ... :command ... :enabled-p ...)` plist；命令
;;;     以 `(values session)` 两个参数调用。没有 action 时 submit 走结果回调。
(cl:in-package #:eikonal.editor.base)

(defstruct (prompt-source (:constructor %make-prompt-source) (:copier nil))
  "一个 prompt 的数据来源。"
  (name nil)
  (kind :list)
  (items nil)
  (constructor nil)
  (fetcher nil)
  (filter nil)
  (identity-function nil)
  (marks-p t)
  (actions nil)
  (token nil))

(defun make-prompt-source (&key name (kind :list) items constructor fetcher filter
                                 identity-function (marks-p t) actions token)
  "构造一个 prompt source。

ITEMS 是初始 suggestion plist 列表；CONSTRUCTOR 是返回该列表的函数。FILTER 是
`(input suggestions)`；不给就按 label 做子串匹配。MARKS-P 只是 UI 是否允许打标记的
提示，marks 本身由 session 持有。"
  (%make-prompt-source
   :name name
   :kind kind
   :items (coerce items 'list)
   :constructor constructor
   :fetcher fetcher
   :filter filter
   :identity-function identity-function
   :marks-p (not (null marks-p))
   :actions actions
   :token token))

(defun prompt-source-raw-suggestions (source)
  "取 SOURCE 的初始 suggestions；ITEMS 优先，其次 CONSTRUCTOR。"
  (let ((items (prompt-source-items source)))
    (cond
      (items items)
      ((prompt-source-constructor source)
       (coerce (funcall (prompt-source-constructor source)) 'list))
      (t nil))))

(defun make-suggestion (&key value (label "") description current-p disabled-p
                             badge chip recommended (kind :option) display-label
                             attributes score match-data identity source source-index)
  "构造一个 suggestion 条目 plist；显示字段与 chooser 条目同形。"
  (list :value value
        :label label
        :description description
        :current-p current-p
        :disabled-p disabled-p
        :badge badge
        :chip chip
        :recommended recommended
        :kind kind
        :display-label display-label
        :attributes attributes
        :score score
        :match-data match-data
        :identity identity
        :source source
        :source-index source-index))

(defun suggestion-value (suggestion)
  (getf suggestion :value))

(defun suggestion-label (suggestion)
  (or (getf suggestion :display-label) (getf suggestion :label) ""))

(defun suggestion-identity (suggestion)
  (or (getf suggestion :identity)
      (getf suggestion :id)
      (getf suggestion :value)
      (suggestion-label suggestion)))

(defun suggestion-attributes (suggestion)
  (getf suggestion :attributes))

(defun suggestion-score (suggestion)
  (getf suggestion :score))

(defun suggestion-match-data (suggestion)
  (getf suggestion :match-data))

(defun suggestion-source (suggestion)
  (getf suggestion :source))

(defun suggestion-source-index (suggestion)
  (getf suggestion :source-index))

(defun suggestion-key (suggestion)
  "marks 用的稳定键：source 身份 + suggestion 身份。"
  (cons (or (getf suggestion :source-token)
            (getf suggestion :source))
        (suggestion-identity suggestion)))

(defun prompt-default-filter (input suggestions)
  "默认过滤：按 label 做大小写不敏感的子串匹配。"
  (let ((query (or input "")))
    (if (zerop (length query))
        suggestions
        (remove-if-not (lambda (suggestion)
                         (search query (suggestion-label suggestion)
                                 :test #'char-equal))
                       suggestions))))

(defun prompt-source-filter-suggestions (source input suggestions)
  (let ((filter (prompt-source-filter source)))
    (coerce (if filter
                (funcall filter input suggestions)
                (prompt-default-filter input suggestions))
            'list)))

(defun %suggestion-identity-for (source suggestion)
  (or (getf suggestion :identity)
      (getf suggestion :id)
      (and (prompt-source-identity-function source)
           (funcall (prompt-source-identity-function source) suggestion))
      (list (getf suggestion :value) (suggestion-label suggestion))))

(defun %annotate-suggestion (item source token source-index global-index local-index)
  (let ((suggestion (copy-list item)))
    (setf (getf suggestion :source-index) global-index
          (getf suggestion :source-ordinal) source-index
          (getf suggestion :source-token) token
          (getf suggestion :source) source
          (getf suggestion :source-local-index) local-index
          (getf suggestion :identity)
          (%suggestion-identity-for source suggestion))
    suggestion))

(defstruct (prompt-session (:constructor %make-prompt-session) (:copier nil))
  "一次 prompt 的状态；不挂全局，按 frame/overlay 持有。"
  (sources nil)
  (input "" :type string)
  (current-key nil)
  (current-source-index 0)
  (all-suggestions nil)
  (suggestions nil)
  (marks nil)
  (history nil)
  (callback nil)
  (own-actions nil)
  (selected-action nil)
  (done nil)
  ;; 异步 source：每个 source 一个 async-session；结果是最近一次接受的原 suggestions。
  (source-results nil)
  (source-async nil)
  (source-errors nil)
  (dispatch nil)
  (refresh-callback nil))

(defun prompt-session-find-suggestion (session key suggestions)
  (and key
       (find-if (lambda (suggestion)
                  (equal (suggestion-key suggestion) key))
                suggestions)))

(defun prompt-session-current-suggestion (session)
  (prompt-session-find-suggestion
   session
   (prompt-session-current-key session)
   (prompt-session-suggestions session)))

(defun prompt-session-source-result (session source)
  (cdr (assoc source (prompt-session-source-results session) :test #'eq)))

(defun (setf prompt-session-source-result) (value session source)
  (let ((pair (assoc source (prompt-session-source-results session) :test #'eq)))
    (if pair
        (setf (cdr pair) value)
        (push (cons source value) (prompt-session-source-results session))))
  value)

(defun prompt-session-source-error (session source)
  (cdr (assoc source (prompt-session-source-errors session) :test #'eq)))

(defun (setf prompt-session-source-error) (value session source)
  (let ((pair (assoc source (prompt-session-source-errors session) :test #'eq)))
    (if value
        (if pair
            (setf (cdr pair) value)
            (push (cons source value) (prompt-session-source-errors session)))
        (when pair
          (setf (prompt-session-source-errors session)
                (delete source (prompt-session-source-errors session)
                        :key #'car :test #'eq))))
    value))

(defun %prompt-session-source-async (session source)
  (or (cdr (assoc source (prompt-session-source-async session) :test #'eq))
      (let ((async (make-instance 'eikonal.focus:async-session)))
        (push (cons source async) (prompt-session-source-async session))
        async)))

(defun %prompt-session-async-raw-suggestions (session source)
  "异步 source 在最近一次接受结果（或初始 constructor）时的原 suggestions。"
  (let ((pair (assoc source (prompt-session-source-results session) :test #'eq)))
    (if pair
        (cdr pair)
        (prompt-source-raw-suggestions source))))

(defun prompt-session-refresh (session &key (fetch t))
  "按当前输入重建全部与过滤后的 suggestions；不丢 marks，只校验当前选中。

FETCH 为 T 时给所有带 :FETCHER 的 source 发新一轮请求；异步结果回来时用
`FETCH NIL` 只重算，不再发请求。"
  (let ((input (or (prompt-session-input session) ""))
        (all nil)
        (filtered nil))
    (loop for source in (prompt-session-sources session)
          for source-index from 0
          do
      (let* ((raw (if (prompt-source-fetcher source)
                      (%prompt-session-async-raw-suggestions session source)
                      (prompt-source-raw-suggestions source)))
             (token (or (prompt-source-token source) source))
             (annotated
               (loop for item in raw
                     for local from 0
                     for global from (length all)
                     collect (%annotate-suggestion item source token
                                                  source-index global local))))
        (setf all (append all annotated))
        (setf filtered
              (append filtered
                      (prompt-source-filter-suggestions source input annotated)))))
    (setf (prompt-session-all-suggestions session) all
          (prompt-session-suggestions session) filtered)
    ;; 当前选中按身份保留；过滤掉就落到当前可见的第一项。
    (let ((current (prompt-session-current-suggestion session)))
      (if current
          (setf (prompt-session-current-source-index session)
                (or (getf current :source-ordinal) 0))
          (let ((first (first filtered)))
            (setf (prompt-session-current-key session)
                  (and first (suggestion-key first))
                  (prompt-session-current-source-index session)
                  (or (and first (getf first :source-ordinal)) 0)))))
    (when fetch
      (dolist (source (prompt-session-sources session))
        (when (prompt-source-fetcher source)
          (let* ((async (%prompt-session-source-async session source))
                 (generation (eikonal.focus:async-session-begin async))
                 (input (prompt-session-input session)))
            (handler-case
                (funcall (prompt-source-fetcher source)
                         input
                         (lambda (suggestions &optional error)
                           (%prompt-session-deliver-async
                            session source generation suggestions error)))
              (error (condition)
                (%prompt-session-deliver-async
                 session source generation nil condition)))))))
    session))

(defun %prompt-session-deliver-async (session source generation suggestions error)
  (let ((thunk
          (lambda ()
            (let* ((async (%prompt-session-source-async session source))
                   (accepted (eikonal.focus:async-session-accept-result
                              async generation (or suggestions '()))))
              (when (eq accepted :accepted)
                (setf (prompt-session-source-result session source)
                      (coerce suggestions 'list)
                      (prompt-session-source-error session source)
                      error)
                (prompt-session-refresh session :fetch nil)
                (when (prompt-session-refresh-callback session)
                  (funcall (prompt-session-refresh-callback session)
                           session source)))))))
    (if (prompt-session-dispatch session)
        (funcall (prompt-session-dispatch session) thunk)
        (funcall thunk))
    (eikonal.focus:async-session-state
     (%prompt-session-source-async session source))))

(defun make-prompt-session (&key sources input callback actions
                                  dispatch refresh-callback)
  "构造 session 并立刻做一次 refresh。SOURCES 按顺序列出。"
  (let* ((sources (coerce sources 'list))
         (session (%make-prompt-session
                   :sources sources
                   :input (or input "")
                   :callback callback
                   :own-actions actions
                   :dispatch dispatch
                   :refresh-callback refresh-callback)))
    (dolist (source sources)
      (when (prompt-source-fetcher source)
        (setf (prompt-session-source-result session source)
              (prompt-source-raw-suggestions source))))
    (prompt-session-refresh session)))

(defun prompt-session-set-input (session input)
  "更新输入并重建过滤结果。"
  (setf (prompt-session-input session) (or input ""))
  (prompt-session-refresh session))

(defun prompt-session-select-suggestion (session suggestion)
  "把 SUGGESTION 设为当前选中项；返回它。"
  (when suggestion
    (when (and (prompt-session-selected-action session)
               (/= (or (getf suggestion :source-ordinal) 0)
                   (prompt-session-current-source-index session)))
      ;; 换了 source，之前选中的 action 不再属于当前来源。
      (setf (prompt-session-selected-action session) nil))
    (setf (prompt-session-current-key session) (suggestion-key suggestion)
          (prompt-session-current-source-index session)
          (or (getf suggestion :source-ordinal) 0)))
  suggestion)

(defun prompt-session-current-source (session)
  (or (nth (or (prompt-session-current-source-index session) 0)
           (prompt-session-sources session))
      (first (prompt-session-sources session))))

(defun prompt-session-actions (session)
  "当前 source 的 actions 在前，调用方本次追加的 actions 在后。"
  (let ((source (prompt-session-current-source session)))
    (append (and source (prompt-source-actions source))
            (prompt-session-own-actions session))))

(defun prompt-session-toggle-mark-key (session key)
  (if (member key (prompt-session-marks session) :test #'equal)
      (setf (prompt-session-marks session)
            (remove key (prompt-session-marks session) :test #'equal))
      (push key (prompt-session-marks session)))
  session)

(defun prompt-session-toggle-mark (session suggestion)
  (prompt-session-toggle-mark-key session (suggestion-key suggestion)))

(defun prompt-session-set-marks (session keys)
  (setf (prompt-session-marks session)
        (remove-duplicates (coerce keys 'list) :test #'equal))
  session)

(defun prompt-session-marked-suggestions (session)
  "按 all-suggestions 的稳定顺序返回带 marks 的条目（过滤掉的也算）。"
  (let ((marks (prompt-session-marks session)))
    (remove-if-not (lambda (suggestion)
                     (member (suggestion-key suggestion) marks :test #'equal))
                   (prompt-session-all-suggestions session))))

(defun prompt-session-marked-values (session)
  (mapcar #'suggestion-value (prompt-session-marked-suggestions session)))

(defun prompt-session-clear-marks (session)
  (setf (prompt-session-marks session) nil)
  session)

(defun prompt-action-name (action)
  (or (and (listp action) (getf action :name))
      (and (symbolp action) (symbol-name action))
      (and (functionp action) "action")
      "action"))

(defun prompt-action-command (action)
  (cond
    ((functionp action) action)
    ((symbolp action) action)
    ((and (listp action) (getf action :command))
     (getf action :command))
    (t action)))

(defun prompt-action-enabled-p (action session)
  (let ((predicate (and (listp action) (getf action :enabled-p))))
    (if predicate
        (not (null (funcall predicate session)))
        t)))

(defun prompt-session-default-action (session)
  (find-if (lambda (action)
             (prompt-action-enabled-p action session))
           (prompt-session-actions session)))

(defun prompt-session-cycle-action (session &optional (delta 1))
  "在当前 source 的 actions 里循环选一个；返回新选中的 action（可能为 NIL）。

Tab 用它显露非默认 action；Enter 时用选中的 action，未选就用默认 action。"
  (let* ((actions (prompt-session-actions session))
         (current (or (prompt-session-selected-action session)
                      (prompt-session-default-action session)))
         (position (position current actions :test #'eq))
         (action (and actions
                      (nth (mod (+ (or position (if (plusp delta) -1 0))
                                   delta)
                                (length actions))
                           actions))))
    (setf (prompt-session-selected-action session) action)
    action))

(defun prompt-session-selected-values (session)
  "有 marks 取全部 marked 值；否则取当前项的单值列表。"
  (if (prompt-session-marks session)
      (prompt-session-marked-values session)
      (let ((current (prompt-session-current-suggestion session)))
        (and current (list (suggestion-value current))))))

(defun prompt-session-cancel-async (session)
  "取消所有在途的 source 请求；已接受的 marks/选中不受影响。"
  (dolist (pair (prompt-session-source-async session))
    (eikonal.focus:async-session-cancel (cdr pair)))
  session)

(defun prompt-session-run-action (session action &optional values)
  "调用 ACTION，参数是 `(values session)`；VALUES 默认取当前选择。"
  (let* ((values (or values (prompt-session-selected-values session)))
         (command (prompt-action-command action)))
    (cond
      ((functionp command)
       (funcall command values session))
      ((symbolp command)
       (funcall (symbol-function command) values session))
      (t
       (error "不支持的 prompt action：~s" action)))))

(defun prompt-session-submit (session &key cancel action)
  "结束 session：取消、跑 action，或把 values 列表交给回调。"
  (unless (prompt-session-done session)
    (let* ((values (unless cancel
                     (prompt-session-selected-values session)))
           (chosen (and (not cancel)
                        (or action
                            (prompt-session-default-action session)))))
      (cond
        (cancel
         (setf (prompt-session-done session) t)
         (when (prompt-session-callback session)
           (funcall (prompt-session-callback session) nil t)))
        (chosen
         (setf (prompt-session-done session) t
               (prompt-session-selected-action session) chosen)
         (prompt-session-run-action session chosen values))
        (t
        (setf (prompt-session-done session) t)
         (when (prompt-session-callback session)
           (funcall (prompt-session-callback session) values nil))))))
  session)
