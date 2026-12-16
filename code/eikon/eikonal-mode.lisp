;;; eikon-mode 与 `.eikon` 的格式注册。
;;;
;;; 模式声明全量文档能力；格式由本包通过 EIKONAL.API 注册，核心不硬编码任何后缀。
;;; 旧 `.eik` 后缀已于 2026-11-14 退役：不再登记，按普通纯文本打开。
(cl:in-package #:eikonal.eikon)

  (api:define-mode eikon-mode
    ;; 底部 info 行、帮助、平台自述都显示 DESCRIPTION，取短的：`eikon`
    ;; （用户 2026-11-22：「右下角显示 eikon 就行」；原来写 "eikonal document"）。
    (:description "eikon"
     :lighter "EIKON"
     ;; GM1.1：`.eikon` 页是阅读面，默认比例字体；源码/代码块仍 :fix。
     :variables ((:font-profile :prose)))
  nil)

(defmethod api:mode-document-capabilities ((mode eikon-mode))
  (declare (ignore mode))
  '(:text.edit
    :text.markup
    :inline.link
    :inline.image
    :inline.object
    :object.edit
    :block.heading
    :block.heading.numbered
    :block.list
    :block.quote
    :block.code
    :block.table
    :block.edit
    :selection
    :copy))

(defmethod api:mode-parse-document ((mode eikon-mode) source &key path)
  (declare (ignore mode))
  (let ((*load-pathname* path)
        (*default-pathname-defaults*
          (if path
              (uiop:pathname-directory-pathname path)
              *default-pathname-defaults*)))
    (with-input-from-string (stream source)
      (eikon-document-from-page (api:load-document-from-stream stream)
                                :path path))))

(defmethod api:mode-serialize-document ((mode eikon-mode) document &key path)
  (declare (ignore mode path))
  (with-output-to-string (stream)
    (write-eikon-document-to-stream document stream)))

;;; ---------------------------------------------------------------------------
;;; 格式注册
;;; ---------------------------------------------------------------------------

(defun %eikon-serializer (document)
  (with-output-to-string (stream)
    (write-eikon-document-to-stream document stream)))

(defun register-eikon-format ()
  "登记 `.eikon` 以及后缀 → eikon-mode。

重复调用（ASDF 重载）是覆盖而不是追加。"
  (base:register-document-format
   "eikon"
   :types '("eikon")
   :mode 'eikon-mode
   :reader #'eikon-document-load
   :writer #'write-eikon-document-to-stream
   :serializer #'%eikon-serializer
   :form-function #'eikon-document-form
   :suggested-extension "eikon"
   :description "eikonal 全量文档（.eikon）")
  (api:define-file-type ("eikon") eikon-mode)
  t)

(defun unregister-eikon-format ()
  "摘掉 `.eikon` 的格式与模式关联（卸载/测试用）。"
  (base:unregister-document-format '("eikon"))
  (api:unregister-file-type '("eikon"))
  t)
