;;; 大小写变换的 document 写路径（T7：不再直写 Cluffer）。
;;;
;;; 原 transform-table 只剩这个后端辅助函数；命令表已删除。
(cl:in-package #:eikonal.editor.base)

(defun capitalize-text (text)
  "Emacs CAPITALIZE：空白后的首字母大写，词内其余字母小写。"
  (with-output-to-string (out)
    (let ((state :whitespace))
      (labels ((process (character)
                 (case state
                   (:whitespace
                    (cond ((or (lower-case-p character) (upper-case-p character))
                           (setf state :prefix)
                           (process character))
                          (t (write-char character out))))
                   (:prefix
                    (cond ((or (lower-case-p character) (upper-case-p character))
                           (setf state :suffix)
                           (write-char (char-upcase character) out))
                          (t (write-char character out))))
                   (:suffix
                    (cond ((or (lower-case-p character) (upper-case-p character))
                           (write-char (char-downcase character) out))
                          (t (setf state :whitespace)
                             (process character)))))))
        (loop for character across text do (process character))))))

(defun case-transform-text (text case)
  (ecase case
    (:down (string-downcase text))
    (:up (string-upcase text))
    (:capital (capitalize-text text))))

(defun change-case-document (buffer unit direction case)
  "通过 DOCUMENT-REPLACE 改大小写；inline object 或表达式不在此处理。"
  (let ((range (deletion-range buffer unit direction)))
    (when range
      (destructuring-bind (start-line start-column end-line end-column) range
        (let* ((fragment (base:buffer-fragment buffer
                                               start-line start-column
                                               end-line end-column))
               (object-p (some (lambda (node)
                                 (eq (eikonal.document:node-kind node)
                                     :inline-object))
                               (eikonal.document:document-fragment-nodes fragment)))
               (text (eikonal.document:document-fragment-plain-text fragment))
               (new (and (not object-p) (case-transform-text text case))))
          (when new
            (let ((decorations (and (typep buffer 'base:decorated-buffer-mixin)
                                    (copy-list (base:buffer-decorations buffer)))))
              (multiple-value-bind (nodes lines)
                  (%string-document-nodes new)
                (declare (ignore lines))
                (eikonal.document:document-replace
                 buffer
                 (eikonal.document:make-document-range
                  (base:document-line-column-position buffer start-line start-column)
                  (base:document-line-column-position buffer end-line end-column))
                 nodes))
              (when decorations
                (setf (base:buffer-decorations buffer) decorations)))
            (edit:move-cursor-to-line
             (edit:point buffer)
             (if (eq direction :forward) end-line start-line)
             (if (eq direction :forward) end-column start-column))))))))
