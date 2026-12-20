;;; ASK-FORM：ASK-PANE 自绘表单的字段模型 + FORM-CURSOR（FM3 F3.1）。
;;;
;;; 这一层不碰 CLIM：字段值/当前字段/编辑/校验/收集都是纯函数；FORM-NAVIGABLE 只
;;; 声明 `:field` 单位，`FORM-CURSOR` 的位置是字段下标。渲染与键盘接线在
;;; ASK-PANE（F3.2/F3.3），校验/提交在 F3.4。
;;;
;;; 字段 plist 沿用 ASK-FIELDS 的格式：
;;;   :name :prompt :type :default :view :validate :required
;;; 类型先收 string/integer/boolean/pathname；其它类型走 ask-field-text-p 的
;;; 字符串回退（不在本片验收）。
(cl:in-package #:eikonal.editor.base)

;;; ---------------------------------------------------------------------------
;;; 字段
;;; ---------------------------------------------------------------------------

(defstruct (ask-field (:constructor %make-ask-field))
  (name nil :read-only t)
  (prompt-text "" :read-only t)
  (type 'string)
  (default nil :read-only t)
  ;; 编辑中的值：文本类字段是字符串；boolean 是 T/NIL。
  (current-value nil)
  ;; 文本字段里的插入点（0..length）；按字符编辑。
  (caret 0)
  (error nil)
  (required nil :read-only t)
  (validate nil :read-only t))

(defun ask-type-kind (type)
  "字段类型的归一化 kind：:string/:integer/:boolean/:pathname/:other。"
  (let ((name (and type (string-upcase (string type)))))
    (cond ((equal name "STRING") :string)
          ((equal name "INTEGER") :integer)
          ((equal name "BOOLEAN") :boolean)
          ((equal name "PATHNAME") :pathname)
          (t :other))))

(defun ask-field-text-p (field)
  "FIELD 的值是不是可编辑字符串。"
  (not (eq (ask-type-kind (ask-field-type field)) :boolean)))

(defun make-ask-field-from-plist (plist)
  (let* ((type (getf plist :type 'string))
         (kind (ask-type-kind type))
         (default (getf plist :default)))
    (let ((value (cond ((eq kind :boolean) (and default t))
                       ((null default) "")
                       (t (princ-to-string default)))))
      (%make-ask-field
       :name (getf plist :name)
       :prompt-text (or (getf plist :prompt) "")
       :type type
       :default default
       :current-value value
       ;; 默认值之后按 End/继续输入都从末尾开始，与用户看到的预填一致。
       :caret (if (eq kind :boolean) 0 (length value))
       :required (getf plist :required)
       :validate (getf plist :validate)))))

(defun ask-field-parsed-value (field)
  "FIELD 的当前值按类型解析；非法给 (values NIL NIL)。"
  (let ((value (ask-field-current-value field)))
    (ecase (ask-type-kind (ask-field-type field))
      (:boolean (values (and value t) t))
      (:integer
       (let ((text (string-trim " " (or value ""))))
         (if (zerop (length text))
             (values nil nil)
             (multiple-value-bind (number end)
                 ; swallow-ok: ask 表单的数值解析回落；只影响当前输入表单字段
                 (ignore-errors (parse-integer text :junk-allowed t))
               (if (and number (= end (length text)))
                   (values number t)
                   (values nil nil))))))
      (:pathname
       (let ((text (or value "")))
         (if (zerop (length text))
             (values nil nil)
             (values (pathname text) t))))
      ((:string :other)
       (values (or value "") t)))))

(defun ask-field-error (field)
  "FIELD 的校验错误（字符串）或 NIL。"
  (let* ((kind (ask-type-kind (ask-field-type field)))
         (text (and (ask-field-text-p field) (or (ask-field-current-value field) ""))))
    (cond
      ((and (ask-field-required field)
            (if (eq kind :boolean)
                nil
                (zerop (length text))))
       "必填")
      ((and (ask-field-text-p field)
            (plusp (length text))
            (eq kind :integer)
            (multiple-value-bind (value valid) (ask-field-parsed-value field)
              (declare (ignore value))
              (not valid)))
       "需要整数")
      ((and (ask-field-validate field)
            (multiple-value-bind (value ok) (ask-field-parsed-value field)
              (cond ((not ok) nil)          ; 类型错误由上一支处理
                    ((eq kind :boolean)
                     (not (funcall (ask-field-validate field) value)))
                    (t (and (plusp (length text))
                            (not (funcall (ask-field-validate field) value)))))))
       "校验失败")
      (t nil))))

;;; ---------------------------------------------------------------------------
;;; FORM-NAVIGABLE：字段序列（单元 :field）
;;; ---------------------------------------------------------------------------

(defclass form-navigable ()
  ((fields :initarg :fields :reader form-navigable-fields)
   (revision :initform 0 :accessor form-navigable-revision))
  (:documentation "一张表单的字段序列；位置是字段下标（0 起）。"))

(defmethod eikonal.focus:navigable-capabilities ((navigable form-navigable))
  (declare (ignore navigable))
  '(:field))

(defmethod eikonal.focus:navigable-revision ((navigable form-navigable))
  (form-navigable-revision navigable))

(defmethod eikonal.focus:navigable-focus-mode ((navigable form-navigable))
  (declare (ignore navigable))
  :caret)

(defmethod eikonal.focus:navigable-default-position ((navigable form-navigable))
  (declare (ignore navigable))
  0)

(defmethod eikonal.focus:navigable-item-at ((navigable form-navigable) position)
  (and (integerp position)
       (<= 0 position)
       (< position (length (form-navigable-fields navigable)))
       position))

(defmethod eikonal.focus:position= ((navigable form-navigable) first second)
  (declare (ignore navigable))
  (and first second (= first second)))

(defmethod eikonal.focus:navigable-next ((navigable form-navigable) position
                                         (unit (eql :field)))
  (eikonal.focus:navigable-item-at navigable (1+ position)))

(defmethod eikonal.focus:navigable-prev ((navigable form-navigable) position
                                         (unit (eql :field)))
  (eikonal.focus:navigable-item-at navigable (1- position)))

(defmethod eikonal.focus:navigable-focus-move ((navigable form-navigable)
                                               position direction unit
                                               &key (count 1))
  (if (eq unit :field)
      (let ((current position)
            (boundary nil))
        (loop repeat count
              do (let ((next (ecase direction
                               (:forward (eikonal.focus:navigable-next
                                          navigable current :field))
                               (:down (eikonal.focus:navigable-next
                                       navigable current :field))
                               (:backward (eikonal.focus:navigable-prev
                                           navigable current :field))
                               (:up (eikonal.focus:navigable-prev
                                     navigable current :field)))))
                   (if next
                       (setf current next)
                       (progn
                         (setf boundary (if (member direction '(:forward :down))
                                            :exit
                                            :exit))
                         (return)))))
        (eikonal.focus:make-focus-move
         :location (eikonal.focus:make-location
                    :navigable navigable
                    :position current
                    :revision (form-navigable-revision navigable))
         :boundary boundary
         :direction direction))
      (call-next-method)))

(defmethod eikonal.focus:navigable-focus-state ((navigable form-navigable)
                                                position)
  (declare (ignore navigable))
  position)

(defmethod eikonal.focus:navigable-restore-focus-state
    ((navigable form-navigable) state)
  (when (eikonal.focus:navigable-item-at navigable state)
    (values state state)))

;;; ---------------------------------------------------------------------------
;;; 表单
;;; ---------------------------------------------------------------------------

(defclass ask-form ()
  ((fields :initarg :fields :reader ask-form-field-vector)
   (navigable :initarg :navigable :reader ask-form-navigable)
   (index :initform 0 :accessor %ask-form-index)
   (submitted-p :initform nil :accessor ask-form-submitted-p)
   (cancelled-p :initform nil :accessor ask-form-cancelled-p)
   (invalid :initform nil :accessor ask-form-invalid)))

(defun make-ask-form (fields)
  "FIELDS（ASK-FIELDS plist 列表）→ ASK-FORM；保持顺序。"
  (let* ((vector (coerce (mapcar #'make-ask-field-from-plist fields) 'vector))
         (navigable (make-instance 'form-navigable :fields vector)))
    (make-instance 'ask-form :fields vector :navigable navigable)))

(defun ask-form-index (form)
  "当前字段下标。"
  (%ask-form-index form))

(defun ask-form-fields (form)
  "字段列表（按表单顺序）。"
  (coerce (ask-form-field-vector form) 'list))

(defun ask-form-field-count (form)
  (length (ask-form-field-vector form)))

(defun ask-form-field (form index)
  (let ((fields (ask-form-field-vector form)))
    (and (integerp index) (<= 0 index) (< index (length fields))
         (aref fields index))))

(defun ask-form-current-field (form)
  (ask-form-field form (ask-form-index form)))

(defun (setf ask-form-index) (index form)
  "只接受合法字段下标；返回设置后的下标。"
  (let ((fields (ask-form-field-vector form)))
    (setf (%ask-form-index form) (max 0 (min index (1- (length fields)))))))

(defun ask-form-current-text (form)
  "当前字段的编辑文本（boolean 给 \"true\"/\"false\"）。"
  (let ((field (ask-form-current-field form)))
    (when field
      (if (eq (ask-type-kind (ask-field-type field)) :boolean)
          (if (ask-field-current-value field) "true" "false")
          (or (ask-field-current-value field) "")))))

(defun %ask-form-bump (form)
  (incf (form-navigable-revision (ask-form-navigable form))))

(defun ask-form-insert-character (form character)
  "在当前字段的 caret 处插入字符；boolean/只读字段返回 NIL。"
  (let ((field (ask-form-current-field form)))
    (when (and field (ask-field-text-p field))
      (let* ((value (or (ask-field-current-value field) ""))
             (caret (max 0 (min (ask-field-caret field) (length value))))
             (new (concatenate 'string
                               (subseq value 0 caret)
                               (string character)
                               (subseq value caret))))
        (setf (ask-field-current-value field) new
              (ask-field-caret field) (1+ caret)
              (ask-field-error field) nil)
        (%ask-form-bump form)
        t))))

(defun ask-form-backspace (form)
  "删除当前字段 caret 前一个字符；caret 在 0 时返回 NIL。"
  (let ((field (ask-form-current-field form)))
    (when (and field (ask-field-text-p field) (plusp (ask-field-caret field)))
      (let* ((value (or (ask-field-current-value field) ""))
             (caret (min (ask-field-caret field) (length value)))
             (new (concatenate 'string
                               (subseq value 0 (1- caret))
                               (subseq value caret))))
        (setf (ask-field-current-value field) new
              (ask-field-caret field) (1- caret)
              (ask-field-error field) nil)
        (%ask-form-bump form)
        t))))

(defun ask-form-delete (form)
  "删除当前字段 caret 处字符（Delete）。"
  (let ((field (ask-form-current-field form)))
    (when (and field (ask-field-text-p field)
               (< (ask-field-caret field) (length (or (ask-field-current-value field) ""))))
      (let* ((value (or (ask-field-current-value field) ""))
             (caret (ask-field-caret field))
             (new (concatenate 'string
                               (subseq value 0 caret)
                               (subseq value (1+ caret)))))
        (setf (ask-field-current-value field) new
              (ask-field-error field) nil)
        (%ask-form-bump form)
        t))))

(defun ask-form-move-caret (form direction)
  "字段内 caret 左/右移动；到头返回 NIL。"
  (let* ((field (ask-form-current-field form))
         (length (if (and field (ask-field-text-p field))
                     (length (or (ask-field-current-value field) ""))
                     0)))
    (when field
      (let ((target (+ (ask-field-caret field)
                       (ecase direction (:left -1) (:right 1)))))
        (when (<= 0 target length)
          (setf (ask-field-caret field) target)
          t)))))

(defun ask-form-toggle-boolean (form)
  (let ((field (ask-form-current-field form)))
    (when (and field (eq (ask-type-kind (ask-field-type field)) :boolean))
      (setf (ask-field-current-value field) (not (ask-field-current-value field))
            (ask-field-error field) nil)
      (%ask-form-bump form)
      t)))

(defun ask-form-goto-field (form index)
  "直接跳字段（点击/校验失败定位用）；非法下标 NIL。"
  (let ((field (ask-form-field form index)))
    (when field
      (setf (ask-form-index form) index)
      (%ask-form-bump form)
      t)))

(defun ask-form-next-field (form)
  "下一个字段；已在最后一个返回 NIL（F3.3 把它译成 Tab 的退出/循环策略）。"
  (ask-form-goto-field form (1+ (ask-form-index form))))

(defun ask-form-previous-field (form)
  (ask-form-goto-field form (1- (ask-form-index form))))

(defun ask-form-validate (form)
  "校验所有字段：返回非法字段名列表（空 = 全部通过），并把错误写回字段。"
  (let ((invalid '()))
    (loop for field across (ask-form-field-vector form)
          for error = (ask-field-error field)
          do (setf (ask-field-error field) error)
             (when error (push (ask-field-name field) invalid)))
    (setf (ask-form-invalid form) (nreverse invalid))
    (ask-form-invalid form)))

(defun ask-form-result (form)
  "收集 name→解析值；有非法字段时返回 NIL 并保留 invalid。"
  (let ((invalid (ask-form-validate form)))
    (unless invalid
      (loop for field across (ask-form-field-vector form)
            collect (multiple-value-bind (value valid)
                        (ask-field-parsed-value field)
                      (if valid
                          (cons (ask-field-name field) value)
                          (cons (ask-field-name field) nil)))))))

(defun ask-form-submit (form)
  "校验并提交：成功 (values T result)；失败 (values NIL invalid)。"
  (let ((result (ask-form-result form)))
    (cond
      (result
       (setf (ask-form-submitted-p form) t
             (ask-form-cancelled-p form) nil)
       (values t result))
      (t
       ;; 焦点到第一个错误字段（F3.4 的行为先在模型里定死）。
       (let ((fields (ask-form-field-vector form)))
         (loop for index below (length fields)
               when (ask-field-error (aref fields index))
                 do (setf (ask-form-index form) index)
                    (return)))
       (values nil (ask-form-invalid form))))))

(defun ask-form-cancel (form)
  (setf (ask-form-submitted-p form) nil
        (ask-form-cancelled-p form) t)
  form)

(defun ask-form-done-p (form)
  (or (ask-form-submitted-p form) (ask-form-cancelled-p form)))

;;; FM3 F3.2/F3.3 用：把表单的当前字段映射成 FORM-CURSOR（position = 下标）。
(defun ask-form-cursor (form)
  (make-instance 'eikonal.focus:form-cursor
                 :location (eikonal.focus:make-location
                            :navigable (ask-form-navigable form)
                            :position (ask-form-index form)
                            :revision (form-navigable-revision
                                       (ask-form-navigable form)))))
