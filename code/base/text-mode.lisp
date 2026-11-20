;;; text-mode：纯文本是核心能力，不是“默认视图碰巧只打字”。
;;;
;;; 这个模式只为 `.txt` / `.text` 和没有后缀的纯文本存在：能力只有
;;; `:TEXT.EDIT` / `:SELECTION` / `:COPY`，codec 是纯文本 ↔ text-run + line-break。
;;; 行内对象、块和结构操作都在能力表之外；`SESSION-EDIT` 会在打开事务之前拒绝。
;;;
;;; 打开含对象的旧文件（或把含对象的缓冲区切到 text-mode）时不静默降级：进入模式时把
;;; 缓冲区设成只读并给一条显式诊断，存盘钩子也会拒绝把它写成纯文本。要编辑对象，切到
;;; `eikon-mode`（旧 `eik-mode` 已迁到 eikonal.eikon 包）。
(cl:in-package #:eikonal.base)

(define-condition text-document-has-objects (eikonal.error)
  ((document :initarg :document :initform nil
             :reader text-document-has-objects-document))
  (:report
   (lambda (condition stream)
     (format stream "纯文本文档里有行内对象或块，不能写成 .txt；请切到 eikon mode。~@[（~a）~]"
             (text-document-has-objects-document condition))))
  (:documentation
   "text-mode 的缓冲区含非文本节点时发出：进入模式时只读，存盘时直接拒绝。"))

(defun text-document-has-objects-p (document)
  "DOCUMENT 里有没有 text-run / line-break 之外的节点。"
  (some (lambda (node)
          (not (member (doc:node-kind node) '(:text :line-break) :test #'eq)))
        (doc:document-nodes document)))

(defclass text-mode-state (mode-state)
  ((forced-read-only-p :initform nil
                       :accessor text-mode-state-forced-read-only-p))
  (:documentation
   "text-mode 为一个缓冲区强制的只读标记；离开模式时只撤掉自己设的那一个。"))

(define-mode text-mode
    (:description "Text"
     :documentation "纯文本编辑模式：一个字符一个位置，不做结构解析。"
     :lighter "TXT"
     :state-class 'text-mode-state)
  nil)

(defmethod mode-document-capabilities ((mode text-mode))
  (declare (ignore mode))
  '(:text.edit :selection :copy))

(defmethod mode-parse-document ((mode text-mode) source &key path)
  (declare (ignore mode path))
  (doc:make-text-document source))

(defmethod mode-serialize-document ((mode text-mode) document &key path)
  (declare (ignore mode path))
  (when (text-document-has-objects-p document)
    (error 'text-document-has-objects :document document))
  (doc:document-plain-text document))

(defmethod mode-enter ((mode text-mode) buffer state)
  "含非文本节点时把缓冲区设成只读，并给一条显式诊断。"
  (when (text-document-has-objects-p buffer)
    (when (and state (not (buffer-read-only-p buffer)))
      (setf (buffer-read-only-p buffer) t
            (text-mode-state-forced-read-only-p state) t))
    (report-mode-error
     "text-mode：缓冲区含行内对象或块；已设为只读，需要 eikon mode 才能编辑/保存。"))
  nil)

(defmethod mode-leave ((mode text-mode) buffer state)
  "撤掉 text-mode 自己设的只读；用户/文件系统设的只读不动。"
  (when (and state (text-mode-state-forced-read-only-p state))
    (setf (buffer-read-only-p buffer) nil
          (text-mode-state-forced-read-only-p state) nil))
  nil)

(defun text-mode-before-save (buffer path)
  "纯文本存盘前再查一遍：对象/块只能进 `.eikon` 页面（tree document），不能静默写成字符串。"
  (declare (ignore path))
  (when (and (eq (buffer-mode buffer) text-mode)
             (text-document-has-objects-p buffer))
    (error 'text-document-has-objects :document buffer))
  buffer)

(add-hook 'before-save-hook #'text-mode-before-save)

(define-file-type ("txt" "text") text-mode)
