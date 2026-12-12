;;; check-ask-form.lisp --- FM3 F3.0/F3.1：自绘表单的字段模型 + FORM-CURSOR。
;;;
;;;   sbcl --non-interactive --load dev/probes/check-ask-form.lisp
;;;
;;; F3.0 的现状结论（记录在 FM3 任务页）：CLIM accept-values 表单只注册一个
;;; query、Tab 不切字段、取消会崩；本探针改为断言**自绘表单模型**，不依赖
;;; accept-values。F3.1 模型：字段构造/编辑/布尔/校验/收集/焦点 (:field)。
;;;
;;; 手动探针，不进 make test。

(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  (finish-output)
  ok)

(defun field (&rest plist) plist)

(defun sample-form ()
  (eikonal.editor.base:make-ask-form
   (list (field :name :name :prompt "Name: " :type 'string :default "pane")
         (field :name :count :prompt "Count: " :type 'integer)
         (field :name :enabled :prompt "Enabled: " :type :boolean :default t)
         (field :name :path :prompt "Path: " :type 'pathname
                :required t
                :validate (lambda (value) (string= "ok" (file-namestring value)))))))

;;; 1. 字段构造
(let* ((form (sample-form))
       (fields (eikonal.editor.base:ask-form-fields form)))
  (check "四个字段按顺序构造"
         (equal '(:name :count :enabled :path)
                (mapcar #'eikonal.editor.base:ask-field-name fields)))
  (check "current 是第一个字段"
         (eq :name (eikonal.editor.base:ask-field-name
                    (eikonal.editor.base:ask-form-current-field form))))
  (check "string 默认值进编辑值"
         (equal "pane" (eikonal.editor.base:ask-form-current-text form)))
  (check "caret 初始在默认值末尾"
         (= 4 (eikonal.editor.base:ask-field-caret
               (eikonal.editor.base:ask-form-current-field form))))
  ;; 2. 文本编辑
  (eikonal.editor.base:ask-form-insert-character form #\!)
  (check "插入字符"
         (equal "pane!" (eikonal.editor.base:ask-form-current-text form)))
  (eikonal.editor.base:ask-form-move-caret form :left)
  (eikonal.editor.base:ask-form-insert-character form #\-)
  (check "caret 处插入"
         (equal "pane-!" (eikonal.editor.base:ask-form-current-text form)))
  (eikonal.editor.base:ask-form-backspace form)
  (check "backspace 删 caret 前一个"
         (equal "pane!" (eikonal.editor.base:ask-form-current-text form)))
  (eikonal.editor.base:ask-form-delete form)
  (check "delete 删 caret 处"
         (equal "pane" (eikonal.editor.base:ask-form-current-text form))))

;;; 3. 字段切换 + FORM-NAVIGABLE
(let* ((form (sample-form))
       (navigable (eikonal.editor.base:ask-form-navigable form)))
  (check "form navigable 声明 :field"
         (equal '(:field) (eikonal.focus:navigable-capabilities navigable)))
  (check "默认位置 0"
         (eql 0 (eikonal.focus:navigable-default-position navigable)))
  (check "next 到字段 1"
         (eql 1 (eikonal.focus:navigable-next navigable 0 :field)))
  (check "prev 到字段 0"
         (eql 0 (eikonal.focus:navigable-prev navigable 1 :field)))
  (check "末字段 next 是 NIL"
         (null (eikonal.focus:navigable-next navigable 3 :field)))
  (let ((move (eikonal.focus:navigable-focus-move
               navigable 3 :forward :field)))
    (check "末字段 focus-move 边界 :exit"
           (eq :exit (eikonal.focus:focus-move-boundary move))))
  (check "form 的 next/prev 与 navigable 一致"
         (and (eikonal.editor.base:ask-form-next-field form)
              (eql 1 (eikonal.editor.base:ask-form-index form))
              (eikonal.editor.base:ask-form-previous-field form)
              (eql 0 (eikonal.editor.base:ask-form-index form))))
  (check "goto-field 拒绝非法下标"
         (null (eikonal.editor.base:ask-form-goto-field form 99)))
  (progn
    (setf (eikonal.editor.base:ask-form-index form) 99)
    (check "setf 下标被夹到最后一个字段"
           (eql 3 (eikonal.editor.base:ask-form-index form))))
  (check "form-cursor 的位置是字段下标"
         (eql (eikonal.editor.base:ask-form-index form)
              (eikonal.focus:location-position
               (eikonal.focus:cursor-location
                (eikonal.editor.base:ask-form-cursor form))))))

;;; 4. 布尔
(let ((form (sample-form)))
  (eikonal.editor.base:ask-form-goto-field form 2)
  (check "boolean 默认 true"
         (equal "true" (eikonal.editor.base:ask-form-current-text form)))
  (eikonal.editor.base:ask-form-toggle-boolean form)
  (check "toggle 后 false"
         (equal "false" (eikonal.editor.base:ask-form-current-text form)))
  (check "boolean 字段不接受字符插入"
         (null (eikonal.editor.base:ask-form-insert-character form #\x))))

;;; 5. 校验与收集
(let ((form (sample-form)))
  ;; name=pane, count 空, path 空（必填）
  (let ((result (eikonal.editor.base:ask-form-result form)))
    (declare (ignore result))
    (check "必填 path 缺失 → invalid 含 :path"
           (member :path (eikonal.editor.base:ask-form-invalid form))))
  (eikonal.editor.base:ask-form-goto-field form 1)
  (dolist (character (coerce "abc" 'list))
    (eikonal.editor.base:ask-form-insert-character form character))
  (eikonal.editor.base:ask-form-validate form)
  (check "count=abc → invalid 含 :count"
         (member :count (eikonal.editor.base:ask-form-invalid form))))
;; 合法表单
(let* ((form (sample-form))
       (submit nil)
       (result nil))
  (eikonal.editor.base:ask-form-goto-field form 1)
  (dolist (character (coerce "42" 'list))
    (eikonal.editor.base:ask-form-insert-character form character))
  (eikonal.editor.base:ask-form-goto-field form 3)
  (dolist (character (coerce "/tmp/ok" 'list))
    (eikonal.editor.base:ask-form-insert-character form character))
  (multiple-value-setq (submit result) (eikonal.editor.base:ask-form-submit form))
  (check "合法表单提交成功"
         (and submit (eikonal.editor.base:ask-form-submitted-p form))
         (format nil "~s" result))
  (check "结果按 name 收集并解析类型"
         (and (equal "pane" (cdr (assoc :name result)))
              (= 42 (cdr (assoc :count result)))
              (eq t (cdr (assoc :enabled result)))
              (typep (cdr (assoc :path result)) 'pathname))
         (format nil "~s" result))
  (check "提交后无 invalid"
         (null (eikonal.editor.base:ask-form-invalid form))))
;; 校验失败时焦点到第一个错误字段
(let ((form (sample-form)))
  (eikonal.editor.base:ask-form-goto-field form 3)
  (eikonal.editor.base:ask-form-insert-character form #\/)
  (multiple-value-bind (ok invalid) (eikonal.editor.base:ask-form-submit form)
    (declare (ignore invalid))
    (check "校验失败不提交"
           (and (null ok) (not (eikonal.editor.base:ask-form-submitted-p form))))
    (check "失败后焦点到第一个错误字段 :path"
           (eq :path (eikonal.editor.base:ask-field-name
                      (eikonal.editor.base:ask-form-current-field form))))))
;; 取消
(let ((form (sample-form)))
  (eikonal.editor.base:ask-form-cancel form)
  (check "取消后 done 且 cancelled"
         (and (eikonal.editor.base:ask-form-done-p form)
              (eikonal.editor.base:ask-form-cancelled-p form))))

(format t "~&@@@ ASK-FORM：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ ASK-FORM-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ ASK-FORM-FAILED~%") (uiop:quit 1)))
