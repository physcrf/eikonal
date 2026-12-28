;;; 公式打字的 document 事务粒度：一次输入段 = 一步 undo。
;;;
;;;   sbcl --non-interactive --load check-formula-undo.lisp
;;;
;;; 公式在 surface 上打字走 object-edit（同一 FORMULA 对象原地重排）。连续击键是
;;; 多个命令事务，由 undo amalgamation 并进同一条；本审计确认合并后只剩一条
;;; object-edit，撤销/重做各只回退/前进一次，而不是逐键重排。
(cl:in-package #:cl-user)

(defparameter *tests-directory*
  (uiop:pathname-directory-pathname *load-truename*))
(defparameter *root*
  (uiop:pathname-parent-directory-pathname *tests-directory*))

(load (merge-pathnames "load-system.lisp" *tests-directory*))
(asdf:load-asd (merge-pathnames "eikonal.math.asd" *root*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (asdf:load-system "eikonal.math"))


;;; ---------------------------------------------------------------------------
;;; 同一 key 的连续 object-edit 合并成一步
;;; ---------------------------------------------------------------------------

(let* ((document (eikonal.document:make-simple-document
                  :nodes (list (eikonal.document:make-text-run "x"))))
       (key (list :formula))
       (reverts 0)
       (redos 0))
  (labels ((note ()
             (eikonal.document:note-document-object-edit
              document
              (lambda () (incf reverts))
              (lambda () (incf redos))
              :key key)))
    (dotimes (i 3)
      (eikonal.document:call-with-document-command-transaction
       document #'note :amalgamate t))
    (eikonal.document:document-undo document)
    (check "撤销一次只回退整段（不是逐键）" (= reverts 1)
           (format nil "reverts=~d" reverts))
    (eikonal.document:document-redo document)
    (check "重做一次只前进整段（不是逐键）" (= redos 1)
           (format nil "redos=~d" redos))))

;;; 不同 key 的 object-edit 不合并：两段编辑仍是两步。
(let* ((document (eikonal.document:make-simple-document
                  :nodes (list (eikonal.document:make-text-run "x"))))
       (first-key (list :first))
       (second-key (list :second))
       (reverts 0))
  (eikonal.document:call-with-document-command-transaction
   document
   (lambda ()
     (eikonal.document:note-document-object-edit
      document (lambda () (incf reverts)) (lambda () nil) :key first-key)
     (eikonal.document:note-document-object-edit
      document (lambda () (incf reverts)) (lambda () nil) :key second-key))
   :amalgamate t)
  (eikonal.document:document-undo document)
  (check "不同 key 的 object-edit 各回退一次" (= reverts 2)
         (format nil "reverts=~d" reverts)))

;;; ---------------------------------------------------------------------------
;;; 真实 session：连续打字是同一对象上的多步 object-edit，合并后一次撤销/重做。
;;; ---------------------------------------------------------------------------

(eikonal.editor.api:define-mode formula-undo-session-mode
    (:description "Formula undo session" :lighter "FUS")
  nil)

(defmethod eikonal.editor.api:mode-document-capabilities
    ((mode formula-undo-session-mode))
  (declare (ignore mode))
  '(:text.edit :inline.object :object.edit :selection :copy))

(let* ((formula (eikonal.math:make-math-formula (eikonal.math:empty)))
       (document (eikonal.document:make-simple-document
                  :nodes (list (eikonal.editor.api:make-inline-object formula))))
       (session (eikonal.editor.api:make-document-session
                 document :mode (eikonal.editor.api:find-mode
                                 "formula-undo-session-mode")
                 :backend :tree))
       (state (eikonal.math:ensure-formula-edit-state
               (eikonal.editor.api:session-view-state session))))
  (setf (eikonal.math:formula-edit-state-formula state) formula
        (eikonal.math:formula-edit-state-node-index state) 0
        (eikonal.math:formula-edit-state-path state) nil)
  (let ((eikonal.math::*formula-edit-document* document))
    (eikonal.math:formula-editor-focus state formula nil)
    (loop for character across "abc"
          do (eikonal.document:call-with-document-command-transaction
              document
              (lambda ()
                (eikonal.math:formula-editor-type-character state character))
              :amalgamate t :owner session)))
  (check "连续打字后公式是 ABC"
         (equal (eikonal.math:formula-expression
                 (eikonal.math:formula-edit-state-formula state))
                'abc)
         (format nil "~s" (eikonal.math:formula-expression
                           (eikonal.math:formula-edit-state-formula state))))
  (check "一次 session-undo 回到 EMPTY"
         (and (eikonal.editor.api:session-undo session)
              (equal (eikonal.math:formula-expression
                      (eikonal.math:formula-edit-state-formula state))
                     '(empty)))
         (format nil "~s" (eikonal.math:formula-expression
                           (eikonal.math:formula-edit-state-formula state))))
  (check "一次 session-redo 回到 ABC"
         (and (eikonal.editor.api:session-redo session)
              (equal (eikonal.math:formula-expression
                      (eikonal.math:formula-edit-state-formula state))
                     'abc))
         (format nil "~s" (eikonal.math:formula-expression
                           (eikonal.math:formula-edit-state-formula state)))))

;;; 离开公式（没有活动编辑状态）之后，撤销闭包仍要能找到对象并重排。
(let* ((formula (eikonal.math:make-math-formula (eikonal.math:empty)))
       (document (eikonal.document:make-simple-document
                  :nodes (list (eikonal.editor.api:make-inline-object formula))))
       (session (eikonal.editor.api:make-document-session
                 document :mode (eikonal.editor.api:find-mode
                                 "formula-undo-session-mode")
                 :backend :tree))
       (state (eikonal.math:ensure-formula-edit-state
               (eikonal.editor.api:session-view-state session))))
  (setf (eikonal.math:formula-edit-state-formula state) formula
        (eikonal.math:formula-edit-state-node-index state) 0
        (eikonal.math:formula-edit-state-path state) nil)
  (let ((eikonal.math::*formula-edit-document* document))
    (eikonal.math:formula-editor-focus state formula nil)
    (loop for character across "abc"
          do (eikonal.document:call-with-document-command-transaction
              document
              (lambda ()
                (eikonal.math:formula-editor-type-character state character))
              :amalgamate t :owner session)))
  (eikonal.math:formula-editor-deactivate state)
  (check "离开公式后 undo 一次回到 EMPTY（不报没有活动编辑）"
         (and (eikonal.editor.api:session-undo session)
              (equal (eikonal.math:formula-expression
                      (eikonal.document:node-object
                       (eikonal.document:document-node-at document 0)))
                     '(empty)))
         (format nil "~s" (eikonal.math:formula-expression
                           (eikonal.document:node-object
                            (eikonal.document:document-node-at document 0)))))
  (check "离开公式后 redo 一次回到 ABC"
         (and (eikonal.editor.api:session-redo session)
              (equal (eikonal.math:formula-expression
                      (eikonal.document:node-object
                       (eikonal.document:document-node-at document 0)))
                     'abc))
         (format nil "~s" (eikonal.math:formula-expression
                           (eikonal.document:node-object
                            (eikonal.document:document-node-at document 0))))))

;;; 打字（object-edit）之后接结构命令（换节点），两步 history 必须各是一条。;;; 打字（object-edit）之后接结构命令（换节点），两步 history 必须各是一条。
(let* ((formula (eikonal.math:make-math-formula (eikonal.math:empty)))
       (document (eikonal.document:make-simple-document
                  :nodes (list (eikonal.editor.api:make-inline-object formula))))
       (session (eikonal.editor.api:make-document-session
                 document :mode (eikonal.editor.api:find-mode
                                 "formula-undo-session-mode")
                 :backend :tree))
       (state (eikonal.math:ensure-formula-edit-state
               (eikonal.editor.api:session-view-state session))))
  (setf (eikonal.math:formula-edit-state-formula state) formula
        (eikonal.math:formula-edit-state-node-index state) 0
        (eikonal.math:formula-edit-state-path state) nil)
  (let ((eikonal.math::*formula-edit-document* document))
    (eikonal.math:formula-editor-focus state formula nil)
    (eikonal.document:call-with-document-command-transaction
     document
     (lambda ()
       (eikonal.math:formula-editor-type-character state #\a))
     :amalgamate t :owner session))
  (let ((eikonal.math::*formula-edit-document* document))
    (eikonal.document:call-with-document-command-transaction
     document
     (lambda ()
       (eikonal.math:formula-editor-wrap state :frac))
     :amalgamate nil :owner session))
  (check "打字后接分数命令：公式是 (FRAC A (EMPTY))"
         (equal (eikonal.math:formula-expression
                 (eikonal.math:formula-edit-state-formula state))
                '(frac a (empty)))
         (format nil "~s" (eikonal.math:formula-expression
                           (eikonal.math:formula-edit-state-formula state))))
  (check "第一次 undo 只撤结构命令，回到 A"
         (and (eikonal.editor.api:session-undo session)
              (equal (eikonal.math:formula-expression
                      (eikonal.math:formula-edit-state-formula state))
                     'a))
         (format nil "~s" (eikonal.math:formula-expression
                           (eikonal.math:formula-edit-state-formula state))))
  (check "第二次 undo 撤打字，回到 EMPTY"
         (and (eikonal.editor.api:session-undo session)
              (equal (eikonal.math:formula-expression
                      (eikonal.math:formula-edit-state-formula state))
                     '(empty)))
         (format nil "~s" (eikonal.math:formula-expression
                           (eikonal.math:formula-edit-state-formula state)))))

;;; ---------------------------------------------------------------------------
;;; P5 验收：多个窗口/会话的 undo 历史互不影响；redo 恢复同一个对象。
;;; ---------------------------------------------------------------------------

(labels ((make-session (formula)
           (let* ((document (eikonal.document:make-simple-document
                             :nodes (list (eikonal.editor.api:make-inline-object formula))))
                  (session (eikonal.editor.api:make-document-session
                            document :mode (eikonal.editor.api:find-mode
                                            "formula-undo-session-mode")
                            :backend :tree))
                  (state (eikonal.math:ensure-formula-edit-state
                          (eikonal.editor.api:session-view-state session))))
             (setf (eikonal.math:formula-edit-state-formula state) formula
                   (eikonal.math:formula-edit-state-node-index state) 0
                   (eikonal.math:formula-edit-state-path state) nil)
             (let ((eikonal.math::*formula-edit-document* document))
               (eikonal.math:formula-editor-focus state formula nil))
             (list document session state)))
         (type-char (entry char)
           (destructuring-bind (document session state) entry
             (let ((eikonal.math::*formula-edit-document* document))
               (eikonal.document:call-with-document-command-transaction
                document
                (lambda ()
                  (eikonal.math:formula-editor-type-character state char))
                :amalgamate t :owner session)))))
  (let* ((formula-a (eikonal.math:make-math-formula (eikonal.math:empty)))
         (formula-b (eikonal.math:make-math-formula (eikonal.math:empty)))
         (a (make-session formula-a))
         (b (make-session formula-b)))
    (type-char a #\a)
    (type-char b #\b)
    (check "两个 session 的公式各自到达 A / B"
           (and (equal (eikonal.math:formula-expression formula-a) 'a)
                (equal (eikonal.math:formula-expression formula-b) 'b))
           (format nil "~s / ~s" (eikonal.math:formula-expression formula-a)
                   (eikonal.math:formula-expression formula-b)))
    (check "撤销 A 的窗口不影响 B 的窗口"
           (and (eikonal.editor.api:session-undo (second a))
                (equal (eikonal.math:formula-expression formula-a) '(empty))
                (equal (eikonal.math:formula-expression formula-b) 'b))
           (format nil "~s / ~s" (eikonal.math:formula-expression formula-a)
                   (eikonal.math:formula-expression formula-b)))
    (check "B 的窗口仍可独立撤销回 EMPTY"
           (and (eikonal.editor.api:session-undo (second b))
                (equal (eikonal.math:formula-expression formula-b) '(empty)))
           (format nil "~s" (eikonal.math:formula-expression formula-b)))
    (check "重做 A 恢复同一 FORMULA 对象与同一表达式"
           (and (eikonal.editor.api:session-redo (second a))
                (eq formula-a
                    (eikonal.document:node-object
                     (eikonal.document:document-node-at (first a) 0)))
                (equal (eikonal.math:formula-expression formula-a) 'a))
           (format nil "~s" (eikonal.math:formula-expression formula-a)))))

;;; ME3.1: document undo restores the caret address the edit started from,
;;; including a character offset inside a text leaf.
(let* ((formula (eikonal.math:make-math-formula
                 (eikonal.math:upright "bath")))
       (document (eikonal.document:make-simple-document
                  :nodes (list (eikonal.editor.api:make-inline-object formula))))
       (session (eikonal.editor.api:make-document-session
                 document :mode (eikonal.editor.api:find-mode
                                 "formula-undo-session-mode")
                 :backend :tree))
       (state (eikonal.math:ensure-formula-edit-state
               (eikonal.editor.api:session-view-state session))))
  (setf (eikonal.math:formula-edit-state-formula state) formula
        (eikonal.math:formula-edit-state-node-index state) 0
        (eikonal.math:formula-edit-state-path state) nil)
  (let ((eikonal.math::*formula-edit-document* document))
    (eikonal.math:formula-editor-focus state formula nil 2)
    (eikonal.document:call-with-document-command-transaction
     document
     (lambda ()
       (eikonal.math:formula-editor-type-character state #\x))
     :amalgamate t :owner session))
  (check "文档内叶中键入后 offset 前进"
         (= 3 (eikonal.math:formula-edit-state-offset state))
         (format nil "~s" (eikonal.math:formula-expression formula)))
  (check "文档 undo 恢复表达式与叶内 offset"
         (and (eikonal.editor.api:session-undo session)
              (equal (eikonal.math:formula-expression formula)
                     '(upright "bath"))
              (null (eikonal.math:formula-edit-state-path state))
              (= 2 (eikonal.math:formula-edit-state-offset state)))
         (format nil "~s offset=~s"
                 (eikonal.math:formula-expression formula)
                 (eikonal.math:formula-edit-state-offset state))))

(report-audit :label "公式 undo 粒度")
(if (zerop *failures*)
    (progn (format t "~&@@@ FORMULA-UNDO-GRANULARITY-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ FORMULA-UNDO-GRANULARITY-FAILED~%") (uiop:quit 1)))
