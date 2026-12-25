;;; check-math-env-delete.lisp --- 数学环境（公式行内对象）的整删：
;;;   空环境再按退格删掉环境本身（顶层与块内都要能删）；
;;;   C-Backspace / M-Backspace 把整个数学环境一次删掉（不按字符删）。
;;;
;;; 用户 2026-12-25：「数学环境如果已空，再按退格应该删除该数学环境。另外
;;; C-backspace和M-backspace应该可以直接删除整个数学环境」
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-math-env-delete.lisp

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-case
    (handler-bind ((warning #'muffle-warning))
      (ql:quickload "eikonal.editor" :silent t)
      (ql:quickload "eikonal.eikon" :silent t)
      (ql:quickload "eikonal.math" :silent t))
  (error (e)
    (format t "~&@@@ ERROR-LOAD: ~a~%"
            (substitute #\Space #\Newline (princ-to-string e)))
    (uiop:quit 1)))
(format t "~&@@@ 环境就绪~%") (finish-output)

(defvar *checks* 0)
(defvar *failures* 0)
(defvar *failed* nil)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok
    (incf *failures*)
    (push (list name detail) *failed*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name (and (not ok) detail)))

(defun empty-formula ()
  (eikonal.math:make-math-formula (eikonal.math:empty)))

(defun simple-formula ()
  (eikonal.math:make-math-formula (eikonal.math:var "x")))

(defun make-top-doc (formula)
  "顶层：\"intro \" + 公式 + \" tail\"。"
  (let ((doc (eikonal.document:make-simple-document)))
    (eikonal.document:document-insert
     doc (eikonal.document:make-document-position 0 0)
     (list (eikonal.document:make-text-run "intro ")
           (eikonal.document:make-inline-object formula)
           (eikonal.document:make-text-run " tail")))
    doc))

(defun make-list-doc (formula)
  "顶层：\"intro\" + :list-item 块（\"Item \" / 公式 / \" end\"）。"
  (let ((doc (eikonal.document:make-simple-document)))
    (eikonal.document:document-insert
     doc (eikonal.document:make-document-position 0 0)
     (list (eikonal.document:make-text-run "intro")
           (eikonal.document:make-block
            :list-item
            (list (eikonal.document:make-text-run "Item ")
                  (eikonal.document:make-inline-object formula)
                  (eikonal.document:make-text-run " end")))))
    doc))

(defun list-block (doc)
  (eikonal.document:document-node-at doc 1))

(defun fresh-state (formula &optional (path nil))
  (let* ((view (eikonal.editor.api:make-view-state))
         (state (eikonal.math:ensure-formula-edit-state view)))
    (eikonal.math:formula-editor-focus state formula path)
    state))

;;; 1. 顶层空公式：再按退格删掉公式节点（旧行为，作为对照）。
(let* ((formula (empty-formula))
       (doc (make-top-doc formula))
       (eikonal.math::*formula-edit-document* doc)
       (state (fresh-state formula)))
  (check "顶层空公式退格删除公式节点"
         (and (eikonal.math::formula-editor-delete-formula state)
              (= 2 (eikonal.document:document-node-count doc))
              (string= "intro  tail" (eikonal.document:document-plain-text doc)))
         (format nil "nodes=~d text=~s"
                 (eikonal.document:document-node-count doc)
                 (eikonal.document:document-plain-text doc))))

;;; 2. 块内（列表项）空公式：再按退格也要删掉公式节点，列表项本身保留。
(let* ((formula (empty-formula))
       (doc (make-list-doc formula))
       (eikonal.math::*formula-edit-document* doc)
       (state (fresh-state formula)))
  (let ((deleted (eikonal.math::formula-editor-delete-formula state))
        (block (list-block doc)))            ; 删后重新取：块节点不可变
    (check "列表项内空公式退格删除公式节点"
           (and deleted
                (= 2 (length (eikonal.document:node-children block)))
                (string= "Item  end"
                         (eikonal.document:node-plain-text block)))
           (format nil "deleted=~s kids=~d kinds=~s text=~s"
                   deleted
                   (length (eikonal.document:node-children block))
                   (mapcar #'eikonal.document:node-kind
                           (eikonal.document:node-children block))
                   (eikonal.document:node-plain-text block)))))

;;; 3. C-BS / M-BS（:object）：顶层非空公式整个删掉。
(let* ((formula (simple-formula))
       (doc (make-top-doc formula))
       (eikonal.math::*formula-edit-document* doc))
  (check "C-BS/M-BS 顶层非空公式整删"
         (and (eikonal.editor.api:inline-object-delete formula :object)
              (= 2 (eikonal.document:document-node-count doc))
              (string= "intro  tail" (eikonal.document:document-plain-text doc)))
         (format nil "nodes=~d text=~s"
                 (eikonal.document:document-node-count doc)
                 (eikonal.document:document-plain-text doc))))

;;; 4. C-BS / M-BS（:object）：块内非空公式也整个删掉，列表项保留。
(let* ((formula (simple-formula))
       (doc (make-list-doc formula))
       (eikonal.math::*formula-edit-document* doc))
  (let ((deleted (eikonal.editor.api:inline-object-delete formula :object))
        (block (list-block doc)))
    (check "C-BS/M-BS 列表项内非空公式整删"
           (and deleted
                (= 2 (length (eikonal.document:node-children block)))
                (string= "Item  end"
                         (eikonal.document:node-plain-text block)))
           (format nil "deleted=~s kids=~d kinds=~s text=~s"
                   deleted
                   (length (eikonal.document:node-children block))
                   (mapcar #'eikonal.document:node-kind
                           (eikonal.document:node-children block))
                   (eikonal.document:node-plain-text block)))))

;;; 5. :object 对不在文档里的公式不动手（返回 NIL）。
(let* ((formula (simple-formula))
       (doc (eikonal.document:make-simple-document))
       (eikonal.math::*formula-edit-document* doc))
  (check ":object 对不在文档里的公式不删东西"
         (null (eikonal.editor.api:inline-object-delete formula :object))
         (format nil "nodes=~d" (eikonal.document:document-node-count doc))))

;;; 6. 走真实编辑链（eikon-mode 会话 → SESSION-EDIT）：块内空公式的删除不能被
;;;    能力检查（%ENSURE-TEXT-RANGE 的块内分支）拒绝。用户 2026-12-25 重启后
;;;    在列表项里的空数学环境按退格报 DOCUMENT-OPERATION-NOT-ALLOWED。
(let* ((formula (empty-formula))
       (doc (make-list-doc formula))
       (mode (eikonal.editor.api:find-mode "eikon-mode"))
       (session (eikonal.editor.api:make-document-session doc :mode mode))
       (eikonal.math::*formula-edit-document* doc)
       (state (fresh-state formula))
       (deleted nil)
       (err nil))
  (handler-case
      (setf deleted (eikonal.math::formula-editor-delete-formula state :session session))
    (error (e) (setf err e)))
  (let ((block (list-block doc)))
    (check "eikon-mode 会话里块内空公式退格能删掉（不被能力检查拒绝）"
           (and deleted (null err)
                (= 2 (length (eikonal.document:node-children block)))
                (string= "Item  end"
                         (eikonal.document:node-plain-text block)))
           (format nil "deleted=~s err=~s kids=~d"
                   deleted
                   (and err (substitute #\Space #\Newline (princ-to-string err)))
                   (length (eikonal.document:node-children block))))))

;;; 7. 表面层入口存在（C-BS/M-BS 命令先问它）。
(check "表面层有整删行内对象的入口"
       (fboundp 'eikonal.editor.surface::document-surface-try-inline-object-delete-object)
       "document-surface-try-inline-object-delete-object")

(format t "~&@@@ 检查 ~d 项，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ MATH-ENV-DELETE-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ MATH-ENV-DELETE-FAILED~%") (uiop:quit 1)))
