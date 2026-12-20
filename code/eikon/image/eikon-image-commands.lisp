;;;; `.eikon` 图片命令与对象打开/编辑集成（由 eikonal.image 系统编译）。
;;;;
;;;; 图片对象由 image 子系统提供；核心 eikonal.eikon 不引用本文件里的对象类。
(cl:in-package #:eikonal.image)

(api:define-user-command (eikon-insert-image
                          :name "Insert an image"
                          :command-table api:global-table) ()
  "插入一个图片对象；路径相对当前文档目录。"
  (handler-case
      (let* ((path (eikonal.clim:accept 'string :prompt "Image path" :default ""))
             (session (or (api:current-document-session)
                          (error "当前窗口不是 document surface。"))))
        (when (zerop (length path))
          (error "路径是空的。"))
        (let* ((caret (api:view-state-caret (api:session-view-state session)))
               (node (api:make-inline-object (make-image path))))
          (api:session-edit session :insert-object
                            :range (api:make-document-range caret caret)
                            :nodes (list node))
          (api:refresh-current-pane eikonal.clim:*application-frame*)
          (api:display-message "已插入图片：~a" path)))
    (error (condition)
      (api:display-message "没有插入图片：~a" condition))))

(eval-when (:load-toplevel :execute)
  (api:bind-key 'api:global-table '((#\c :control) (#\i :control))
                'eikon-insert-image))

(defun eikon-open-image (object)
  ; swallow-ok: 图片打开时的候选路径探测回落；后续仍检查 probe-file
  (let ((path (or (ignore-errors (image-object-candidate-path object))
                  (let ((source (image-object-source object)))
                    (and (stringp source) source)))))
    (if (and path (probe-file path))
        (api:open-path (namestring path))
        (api:display-message "图片文件不存在。"))))

(defmethod eikonal.hyperlink:followable-p ((object image-object))
  (declare (ignore object))
  t)

(defmethod api:open-link ((object image-object))
  "图片：用外部打开器/文件打开。"
  (eikon-open-image object))

(defun eikon-edit-image (object)
  (let ((alt (eikonal.clim:accept
              'string :prompt "Alt text"
              :default (or (image-object-alt object) ""))))
    (setf (image-object-alt object) alt)
    (api:refresh-current-pane eikonal.clim:*application-frame*)
    (api:display-message "已改 alt：~a" alt)))

(defmethod eikonal.document:edit-document-object ((object image-object))
  (eikon-edit-image object)
  t)
