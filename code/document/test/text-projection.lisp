;;; CM3 T5：正文文本（plain）与渲染文本（rendered）分开。
;;;
;;; plain text = 文档**内容**（公式/图片不占字符，character-count 只数正文）；
;;; rendered text = 读者看到的文本（公式 `$…$`、图片 alt、链接 label……）。
(in-package #:eikonal.document.tests)

(in-suite :document)

(defclass projection-object ()
  ((plain :initarg :plain :initform "" :reader projection-object-plain)
   (display :initarg :display :initform "" :reader projection-object-display)))

(defmethod eikonal.document:document-object-plain-text ((object projection-object))
  (projection-object-plain object))

(defmethod eikonal.document:document-object-display-text ((object projection-object))
  (projection-object-display object))

(test plain-vs-rendered-projection
  "Content text skips objects; rendered text uses their display projection."
  (let* ((document (make-simple-document
                    :nodes (list (make-text-run "a")
                                 (make-inline-object
                                  (make-instance 'projection-object
                                                 :plain "" :display "F"))
                                 (make-text-run "b")
                                 (make-line-break)
                                 (make-block :quote
                                             (list (make-text-run "c")
                                                   (make-inline-object
                                                    (make-instance
                                                     'projection-object
                                                     :plain "" :display "G")))))))
    (is (equal "ab
c" (document-plain-text document)))
    (is (equal "aFb
cG" (eikonal.document:document-rendered-text document)))
    (is (= 4 (eikonal.document:document-character-count document)))
    ;; 逐节点：块递归、对象用 display。
    (is (equal "cG" (eikonal.document:node-rendered-text
                     (document-node-at document 4))))
    (is (equal "" (eikonal.document:node-plain-text
                   (document-node-at document 1))))))

(test display-text-defaults-to-plain
  "Objects without a display method fall back to their content text."
  (let ((document (make-simple-document
                   :nodes (list (make-inline-object
                                 (make-instance 'projection-object
                                                :plain "X" :display "X"))))))
    (is (equal "X" (eikonal.document:document-rendered-text document)))
    (is (equal "X" (document-plain-text document)))))

(test plain-text-laws-ignore-display-text
  "A document that is only a formula has length 0 and an empty content text."
  (let ((document (make-simple-document
                   :nodes (list (make-inline-object
                                 (make-instance 'projection-object
                                                :plain "" :display "$G$")))))))
    (is (equal "" (document-plain-text document)))
    (is (zerop (eikonal.document:document-character-count document)))
    (is (equal "$G$" (eikonal.document:document-rendered-text document)))))
