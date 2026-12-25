;;; check-math-bs-undo.lisp --- 公式序列左缘退格删前一个字符；公式编辑进 document 撤销栈。
;;;
;;; 用户 2026-12-25：
;;;   1) 「光标现在的位置按 BS，删除的不是前面的 d 而是后面的 τ」
;;;   2) 「数学公式的操作按 undo 没有响应」
;;;
;;; 第一条在模型层：`(seq #\d #\τ #\= #\d #\t)` 焦点 (1) 偏移 0 是 d 与 τ 之间，
;;; 旧代码把当前格 τ 清成空槽；应当清掉前一个字符 d。
;;; 第二条在命令层：公式键入只走 NOTE-DOCUMENT-OBJECT-EDIT，需要命令循环给文档页
;;; （document 不是 buffer）开事务，否则撤销栈是空的，session-undo 返回 NIL。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-math-bs-undo.lisp

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-case
    (handler-bind ((warning #'muffle-warning))
      (ql:quickload "eikonal.editor" :silent t)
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
    (push name *failed*)
    (format t "~&@@@ FAIL ~a~@[ ~a~]~%" name detail))
  (finish-output)
  ok)

(defun fresh-state ()
  (eikonal.math:ensure-formula-edit-state
   (eikonal.editor.api:make-view-state)))

(defun expression-string (formula)
  (format nil "~s"
          (eikonal.math:node->expression (eikonal.math:formula-node formula))))

;;; --- 1. 模型层：单元格左缘的 Backspace -------------------------------------

(handler-case
    (progn
      (let* ((formula (eikonal.math:make-math-formula
                       (eikonal.math:seq #\d #\τ #\= #\d #\t)))
             (state (fresh-state)))
        (eikonal.math:formula-editor-focus state formula '(1) 0)
        (eikonal.math:formula-editor-backspace state)
        (check "BS 在 d|τ 之间删掉前面的 d（不是后面的 τ）"
               ;; ME1 §3.1.1：序列内容格删内容即摘格。
               (equal (expression-string formula) "(LIST TAU = D T)")
               (expression-string formula))
        (eikonal.math:formula-editor-backspace state)
        (check "再按一次 BS 删掉首位 τ"
               (equal (expression-string formula) "(LIST = D T)")
               (expression-string formula)))
      (let* ((formula (eikonal.math:make-math-formula
                       (eikonal.math:seq #\d #\τ)))
             (state (fresh-state)))
        (eikonal.math:formula-editor-focus state formula '(0) 0)
        (eikonal.math:formula-editor-backspace state)
        (check "最左单元格左缘 BS 仍摘掉该格（不越界）"
               (equal (expression-string formula) "TAU")
               (expression-string formula))))
  (error (e)
    (incf *failures*)
    (push :model-error *failed*)
    (format t "~&@@@ ERROR-MODEL: ~a~%"
            (substitute #\Space #\Newline (princ-to-string e)))))

;;; --- 1b. 光标在直立文字叶内部（路径 (0 0)）按 Backspace ---------------------
;;;
;;; 用户 2026-12-25：「光标所在位置按 BS 显示删除不被接受」。点进 `(upright "d")`
;;; 的叶内部后路径是 `(0 0)`、偏移 1（d 之后）；旧代码把 `(EMPTY)` 写进直立节点
;;; 的参数，构造节点时报 `(EMPTY) is not of type VECTOR`。应当清空整格。

(handler-case
    (progn
      (let* ((formula (eikonal.math:make-math-formula
                       (eikonal.math:seq (eikonal.math:uprt "d") #\τ #\= #\d #\t)))
             (state (fresh-state)))
        (eikonal.math:formula-editor-focus state formula '(0 0) 1)
        (eikonal.math:formula-editor-backspace state)
        (check "直立文字叶内部的 BS 摘掉该格（不报 (EMPTY) 不是 VECTOR）"
               (equal (expression-string formula) "(LIST TAU = D T)")
               (expression-string formula))
        (check "摘格后焦点落在顶上来的格子路径 (0)"
               (equal (eikonal.math::formula-edit-state-path state) '(0))
               (format nil "path=~s" (eikonal.math::formula-edit-state-path state)))))
  (error (e)
    (incf *failures*)
    (push :leaf-error *failed*)
    (format t "~&@@@ ERROR-LEAF: ~a~%"
            (substitute #\Space #\Newline (princ-to-string e)))))

;;; --- 2. 命令层：公式键入要能被 document undo 撤销 -------------------------

(defun wait-until (predicate &key (seconds 20))
  (loop repeat (round (* seconds 200))
        until (funcall predicate)
        do (sleep 0.005))
  (funcall predicate))

(defparameter *dir* (merge-pathnames "eikonal-math-bs-undo/" (uiop:temporary-directory)))
(when (uiop:directory-exists-p *dir*)
  (uiop:delete-directory-tree *dir* :validate t))
(ensure-directories-exist *dir*)

(defun write-probe-document (name)
  (let ((path (merge-pathnames name *dir*)))
    (with-open-file (out path :direction :output :if-exists :supersede
                              :external-format :utf-8)
      (format out "(preamble :version 1 :requires ())~%")
      (format out "(document~%")
      (format out "  (block :paragraph (list \"The oriented element is \"))~%")
      (format out ")~%"))
    path))

(defparameter *frame* nil)

(defparameter *process*
  (eikonal.clim.sys:make-process
   (lambda ()
     (setf *frame* (eikonal.editor.api:make-editor-frame))
     (eikonal.clim:run-frame-top-level *frame*))
   :name "eikonal math bs/undo probe"))

(defun on-frame (thunk)
  (eikonal.editor.platform:editor-call-on-frame
   *frame*
   (lambda ()
     (handler-bind ((error (lambda (condition)
                             (format t "~&@@@ 探针内部错误：~a~%" condition)
                             (sb-debug:print-backtrace :count 25))))
       (funcall thunk)))
   :seconds 20))

(defun pane ()
  (eikonal.editor.api:frame-main-surface-pane *frame*))

(unwind-protect
     (handler-case
         (progn
           (check "离屏 frame 起来了"
                  (and (wait-until (lambda () (and *frame*
                                                   (eikonal.editor.api:editor-window *frame*))))
                       (wait-until (lambda () (ignore-errors (eikonal.clim:frame-panes *frame*))))))
           (sleep 0.3)
           (let ((eikonal.clim:*application-frame* *frame*))
             (eikonal.editor.api:open-path
              (namestring (write-probe-document "math-bs-undo.eikon"))))
           (sleep 0.4)
           (let* ((session (on-frame
                            (lambda ()
                              (eikonal.editor.api:document-surface-session (pane)))))
                  (document (and session
                                 (eikonal.editor.api:session-document session)))
                  (formula
                    (on-frame
                     (lambda ()
                       (let ((eikonal.clim:*application-frame* *frame*))
                         (eikonal.math:insert-formula-at-caret
                          :session session :style :inline
                          :expression (eikonal.math:seq #\d #\τ #\= #\d #\t)))))))
             (check "文档页里打开了文档并插入公式"
                    (and session document formula)
                    (format nil "session=~a doc=~a formula=~a"
                            (and session t) (and document t) (and formula t)))
             (when (and session document formula)
               (let ((before (expression-string formula))
                     (depth-before (eikonal.document:document-undo-depth document)))
                 ;; 真实命令路径：命令循环给文档页开事务。
                 (on-frame
                  (lambda ()
                    (eikonal.clim:execute-frame-command
                     *frame*
                     '(eikonal.editor.surface::com-document-editor-insert #\x))))
                 (sleep 0.1)
                 (let ((after (expression-string formula))
                       (depth-after (eikonal.document:document-undo-depth document)))
                   (check "公式键入改了内容"
                          (not (string= before after))
                          (format nil "~a → ~a" before after))
                   (check "公式键入记进了 document 撤销栈"
                          (> depth-after depth-before)
                          (format nil "depth ~d → ~d" depth-before depth-after))
                   (let ((undone (eikonal.base:session-undo session)))
                     (check "session-undo 撤销公式编辑"
                            (and undone (string= (expression-string formula) before))
                            (format nil "undone=~a now=~a"
                                    (and undone t) (expression-string formula)))))))))
       (error (e)
         (incf *failures*)
         (push :error *failed*)
         (format t "~&@@@ ERROR: ~a~%"
                 (substitute #\Space #\Newline (princ-to-string e)))))
  (when (and *frame* (eikonal.clim:frame-state *frame*))
    (ignore-errors (eikonal.clim:frame-exit *frame*)))
  (ignore-errors (eikonal.clim:disown-frame
                  (eikonal.clim:frame-manager *frame*) *frame*))
  (ignore-errors (uiop:delete-directory-tree *dir* :validate t)))

(format t "~&@@@ MATH-BS-UNDO-~a checks=~d failures=~d~@[ failed=~s~]~%"
        (if (zerop *failures*) "OK" "FAILED")
        *checks* *failures* *failed*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
