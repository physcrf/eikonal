;;; check-inline-object-internal-range.lisp --- IO1 internal endpoints.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-inline-object-internal-range.lisp
;;;
;;; 合同：
;;;   * 文档/树范围遇到 explicit internal 端点时先 slice 预检，再在同一事务内
;;;     收口端点存活片段，最终交给原范围计划；
;;;   * 同容器、同块跨子容器、跨块都覆盖；同对象闭合范围仍 fail-closed；
;;;   * 字符串/复合 copy 走 slice 适配，保留原有 copy 返回契约。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.math" :silent t))

(eikonal.base:define-mode probe-inline-slice-mode
    (:description "Probe inline object internal range" :lighter "IOS"))

(defmethod eikonal.base:mode-document-capabilities
    ((mode probe-inline-slice-mode))
  '(:text.edit :selection :copy :inline.object :object.edit :block.edit))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name
          (and (not ok) detail))
  (finish-output)
  ok)

(defun text (string) (eikonal.document:make-text-run string))
(defun para (&rest nodes)
  (eikonal.document:make-block :paragraph (copy-list nodes)))
(defun pos (path offset &optional internal)
  (eikonal.document:make-document-position-path
   (coerce path 'vector) offset internal))
(defun range (start end)
  (eikonal.document:make-document-range start end))
(defun formula (string &rest initargs)
  (apply #'eikonal.math:make-math-formula
         (eikonal.math:text string) initargs))
(defun ic (path offset)
  (eikonal.math::formula-internal-coordinate path offset))
(defun formula-expression (object)
  (eikonal.math:node->expression
   (eikonal.math:formula-node object)))
(defun make-session (document)
  (eikonal.base:make-document-session
   document :backend :tree
   :mode (eikonal.base:find-mode 'probe-inline-slice-mode)))
(defun inline-child (document top-index child-index)
  (nth child-index
       (eikonal.document:node-children
        (eikonal.document:document-node-at document top-index))))

;;; ---------------------------------------------------------------------------
;;; Fake sliceable object: the protocol must be object-neutral.
;;; ---------------------------------------------------------------------------

(defclass slice-token ()
  ((%text :initarg :text :reader slice-token-text)))

(defmethod eikonal.document:inline-object-slice
    ((object slice-token) start-internal end-internal)
  (let* ((text (slice-token-text object))
         (from (if start-internal (aref start-internal 0) 0))
         (to (if end-internal (aref end-internal 0) (length text))))
    (unless (and (<= 0 from (length text))
                 (<= 0 to (length text))
                 (<= from to))
      (error 'eikonal.document:inline-object-slice-unsupported
             :object object :start start-internal :end end-internal
             :reason "offset 超出 fake object"))
    (values (if (= from to)
                nil
                (list (make-instance 'slice-token
                                     :text (subseq text from to))))
            (subseq text from to))))

(let ((object (make-instance 'slice-token :text "abc")))
  (multiple-value-bind (objects text)
      (eikonal.document:inline-object-slice object #(1) nil)
    (check "fake object：open suffix 返回 OBJECTS + TEXT"
           (and (= 1 (length objects))
                (string= "bc" text)
                (string= "bc" (slice-token-text (first objects))))))
  (check "fake object：非法 offset signal unsupported"
         (handler-case
             (progn
               (eikonal.document:inline-object-slice object #(9) nil)
               nil)
           (eikonal.document:inline-object-slice-unsupported () t))))

(let ((object (formula "abcd")))
  (check "公式：越界 internal offset signal unsupported"
         (handler-case
             (progn
               (eikonal.document:inline-object-slice
                object nil (ic nil 9))
               nil)
           (eikonal.document:inline-object-slice-unsupported () t))))

;;; ---------------------------------------------------------------------------
;;; Tree range operations
;;; ---------------------------------------------------------------------------

(let* ((original (formula "abcd" :label "eq:one" :number "7"))
       (document
         (eikonal.document:make-simple-document
          :nodes
          (list (para (text "alpha ")
                      (eikonal.document:make-inline-object
                       original :attributes '(:probe 1))
                      (text " omega")))))
       (session (make-session document)))
  (eikonal.base:session-edit
   session :delete-text
   :range (range (pos #(0 1) 0 (ic nil 2)) (pos #(0 2) 2)))
  (let* ((child (inline-child document 0 1))
         (survivor (eikonal.document:node-object child)))
    (check "同容器 start internal 保留公式前缀"
           (equal (formula-expression survivor) '(text "ab"))
           (format nil "expr=~s" (formula-expression survivor)))
    (check "保留节点的 attributes"
           (equal '(:probe 1)
                  (eikonal.document:node-attributes child)))
    (check "保留公式 label / number"
           (and (string= "eq:one" (eikonal.math:formula-label survivor))
                (string= "7" (eikonal.math:formula-number survivor))))
    (check "保留公式是新的值（identity 不共享）"
           (not (eq original survivor)))
    (check "删除后 children 顺序和前缀/后缀正确"
           (and (string= "alpha "
                         (eikonal.document:node-text
                          (inline-child document 0 0)))
                (string= "mega"
                         (eikonal.document:node-text
                          (inline-child document 0 2)))))
    (let ((caret (eikonal.base:view-state-caret
                  (eikonal.base:session-view-state session))))
      (check "删除光标停在存活前缀之后"
             (and caret
                  (equalp #(0 2) (eikonal.document:document-position-path caret))
                  (zerop (eikonal.document:document-position-offset caret)))))))

(let* ((document
         (eikonal.document:make-simple-document
          :nodes
          (list (para (text "alpha ")
                      (eikonal.document:make-inline-object (formula "abcd"))
                      (text " omega")))))
       (session (make-session document)))
  (eikonal.document:document-add-annotation
   document
   (eikonal.document:make-annotation
    (pos #(0 0) 2) (pos #(0 2) 1) '(:probe :span)))
  (eikonal.base:session-edit
   session :delete-text
   :range (range (pos #(0 1) 0 (ic nil 2)) (pos #(0 2) 2)))
  (let ((annotation (first (eikonal.document:document-annotations document))))
    (check "跨对象端点的注解仍映射到删除点"
           (and annotation
                (eikonal.document:position=
                 (eikonal.document:annotation-start annotation)
                 (pos #(0 0) 2))
                (eikonal.document:position=
                 (eikonal.document:annotation-end annotation)
                 (pos #(0 2) 0))
                (eikonal.document:document-position-valid-p
                 document
                 (eikonal.document:annotation-start annotation))
                (eikonal.document:document-position-valid-p
                 document
                 (eikonal.document:annotation-end annotation))))))

(let* ((document
         (eikonal.document:make-simple-document
          :nodes
          (list (para (text "alpha ")
                      (eikonal.document:make-inline-object (formula "abcd"))
                      (text " omega")))))
       (session (make-session document)))
  (eikonal.base:session-edit
   session :delete-text
   :range (range (pos #(0 0) 1) (pos #(0 1) 0 (ic nil 2))))
  (check "同容器 end internal 保留公式后缀"
         (and (equal (formula-expression
                      (eikonal.document:node-object
                       (inline-child document 0 1)))
                     '(text "cd"))
              (string= "a"
                       (eikonal.document:node-text
                        (inline-child document 0 0))))))

(let* ((before-formula "abcd")
       (document
         (eikonal.document:make-simple-document
          :nodes
          (list (para (text "x")
                      (eikonal.document:make-inline-object
                       (formula before-formula))
                      (text "mid")
                      (eikonal.document:make-inline-object
                       (formula "efgh"))
                      (text "y")))))
       (session (make-session document)))
  (eikonal.base:session-edit
   session :delete-text
   :range (range (pos #(0 1) 0 (ic nil 2)) (pos #(0 3) 0 (ic nil 2))))
  (check "同容器两端 internal：两对象各留前缀/后缀"
         (and (equal (formula-expression
                      (eikonal.document:node-object
                       (inline-child document 0 1)))
                     '(text "ab"))
              (equal (formula-expression
                      (eikonal.document:node-object
                       (inline-child document 0 2)))
                     '(text "gh"))))
  (check "同容器两端 internal：中间文字删除"
         (null (find "mid" (eikonal.document:node-children
                            (eikonal.document:document-node-at document 0))
                     :key (lambda (node)
                            (and (eq (eikonal.document:node-kind node) :text)
                                 (eikonal.document:node-text node)))
                     :test #'equal)))
  (check "整个 staging+删除 一次撤销"
         (and (eikonal.base:session-undo session)
              (equal (formula-expression
                      (eikonal.document:node-object
                       (inline-child document 0 1)))
                     '(text "abcd")))))

(let* ((document
         (eikonal.document:make-simple-document
          :nodes
          (list (para (text "x")
                      (eikonal.document:make-inline-object (formula "abcd"))
                      (text "y")))))
       (session (make-session document))
       (before (eikonal.document:document-plain-text document))
       (rev (eikonal.document:document-revision document)))
  (check "同对象闭合 internal 范围 fail-closed 且文档不变"
         (and (handler-case
                  (progn
                    (eikonal.base:session-edit
                     session :delete-text
                     :range (range (pos #(0 1) 0 (ic nil 2))
                                   (pos #(0 1) 0 (ic nil 3))))
                    nil)
                (eikonal.document:inline-object-slice-unsupported () t))
              (equal before
                     (eikonal.document:document-plain-text document))
              (= rev (eikonal.document:document-revision document)))))

(let* ((document
         (eikonal.document:make-simple-document
          :nodes
          (list (para (text "alpha ")
                      (eikonal.document:make-inline-object (formula "abcd")))
                (para (text "beta")))))
       (session (make-session document)))
  (eikonal.base:session-edit
   session :delete-text
   :range (range (pos #(0 1) 0 (ic nil 2)) (pos #(1 0) 2)))
  (check "跨块 start internal：前缀保留后合并同类段落"
         (and (= 1 (eikonal.document:document-node-count document))
              (equal (formula-expression
                      (eikonal.document:node-object
                       (inline-child document 0 1)))
                     '(text "ab"))
              (string= "ta"
                       (eikonal.document:node-text
                        (inline-child document 0 2))))))

(let* ((document
         (eikonal.document:make-simple-document
          :nodes
          (list (para (text "alpha ")
                      (eikonal.document:make-inline-object (formula "abcd")))
                (para (eikonal.document:make-inline-object (formula "efgh"))
                      (text " omega")))))
       (session (make-session document)))
  (eikonal.base:session-edit
   session :delete-text
   :range (range (pos #(0 1) 0 (ic nil 2)) (pos #(1 0) 0 (ic nil 2))))
  (check "跨块两端 internal：前块前缀、后块后缀都保留"
         (and (equal (formula-expression
                      (eikonal.document:node-object
                       (inline-child document 0 1)))
                     '(text "ab"))
              (equal (formula-expression
                      (eikonal.document:node-object
                       (inline-child document 0 2)))
                     '(text "gh")))))

(let* ((document
         (eikonal.document:make-simple-document
          :nodes
          (list (para (text "alpha ")
                      (eikonal.document:make-inline-object (formula "abcd")))
                (para (text "beta")))))
       (session (make-session document)))
  (eikonal.base:session-edit
   session :replace-text
   :range (range (pos #(0 1) 0 (ic nil 2)) (pos #(1 0) 2))
   :nodes (list (text "XY")))
  (check "跨块 replace 的 start internal：替换文字在前缀后、后缀前"
         (and (equal (eikonal.document:document-plain-text document)
                     "alpha XYta")
              (equal (formula-expression
                      (eikonal.document:node-object
                       (inline-child document 0 1)))
                     '(text "ab")))))

(let* ((document
         (eikonal.document:make-simple-document
          :nodes
          (list (eikonal.document:make-block
                 :list-item
                 (list (text "one ")
                       (eikonal.document:make-inline-object (formula "abcd"))
                       (eikonal.document:make-block
                        :paragraph (list (text "tail"))))))))
       (session (make-session document)))
  (eikonal.base:session-edit
   session :delete-text
   :range (range (pos #(0 1) 0 (ic nil 2)) (pos #(0 2 0) 2)))
  (check "同块跨子容器 start internal：逐层收口"
         (and (equal (formula-expression
                      (eikonal.document:node-object
                       (inline-child document 0 1)))
                     '(text "ab"))
              (string= "il"
                       (eikonal.document:node-plain-text
                        (inline-child document 0 2))))))

;;; ---------------------------------------------------------------------------
;;; Copy adapter
;;; ---------------------------------------------------------------------------

(let* ((f (eikonal.math:make-math-formula
           (eikonal.math:frac
            (eikonal.math:plus (eikonal.math:var "a") (eikonal.math:var "b"))
            (eikonal.math:times (eikonal.math:var "c") (eikonal.math:var "d"))
            )))
       (copy (eikonal.editor.api:inline-object-copy-object
              f (ic '(0) 0) (ic '(1) 0))))
  (check "copy 复合 internal 选区返回新公式"
         (and (typep copy 'eikonal.math:formula)
              (not (eq copy f))
              (equal (formula-expression copy)
                     '(+ a b)))))

(let* ((f (eikonal.math:make-math-formula (eikonal.math:text "abcd"))))
  (check "copy 字符 internal 范围仍返回字符串"
         (string= "bc"
                  (eikonal.editor.api:inline-object-copy-object
                   f (ic nil 1) (ic nil 3)))))

(let* ((document
         (eikonal.document:make-simple-document
          :nodes
          (list (para (text "alpha ")
                      (eikonal.document:make-inline-object (formula "abcd"))
                      (text " omega"))))))
  (eikonal.document:document-delete
   document (range (pos #(0 1) 0 (ic nil 2)) (pos #(0 2) 2)))
  (check "document 层直接 internal 删除同样一次撤销"
         (and (equal (formula-expression
                      (eikonal.document:node-object
                       (inline-child document 0 1)))
                     '(text "ab"))
              (= 1 (eikonal.document:document-undo-depth document)))))

(format t "~&@@@ 通过 ~a，失败数 = ~a~%@@@ DONE~%"
        (- *checks* *failures*) *failures*)
(finish-output)
