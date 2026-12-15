;;; check-open-caret-start.lisp --- 新打开文档时光标默认停在最前面（章节 1 的 1）。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-open-caret-start.lisp
;;;
;;; 用户 2026-12-15：「新打开 mnd.eikon 的时候，光标默认在最前面位置，也就是章节 1 的 1。」
;;;
;;; 契约：走真实打开路径（离屏 editor frame → open-path → open-tree-main-surface），
;;; 打开一个第一行是编号标题的 .eikon 页面后，主编辑区光标停在该行最左的编号字符
;;; （前缀停靠位 0，文档位置仍是起点 #(0 0)/0）；右键离开前缀回到文字开头，再右
;;; 进一个字符；左键从文字开头又回到编号字符。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_RUN") "0")
(defparameter *probe-state*
  (merge-pathnames "eikonal-open-caret-probe-state/" (uiop:temporary-directory)))
(setf (uiop:getenv "EIKONAL_STATE_DIR") (namestring *probe-state*))
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t)
  (ql:quickload "eikonal.eikon" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name (and (not ok) detail))
  (finish-output)
  ok)

(defvar *frame* nil)
(defvar *process* nil)

(cl:in-package #:eikonal.editor.base)
(define-internal-command (com-probe-open :command-table global-table)
    ((path 'string))
  (handler-case (open-path path)
    (error (e)
      (format t "~&@@@ OPEN-ERR: ~s: ~a form=~s~%" (type-of e)
              (substitute #\Space #\Newline (princ-to-string e))
              (ignore-errors (eikonal.page:page-form-error-form e))))))
(cl:in-package #:cl-user)

(defun probe-page-content ()
  (format nil
          "(preamble :version 1 :requires () :title \"Open caret\")~%~
           (eikonal.base:document~%~
           ~2@T(eikonal.base:block-page :heading (list \"The Model\") :attributes (list :heading-level 1))~%~
           ~2@T(eikonal.base:block-page :heading (list \"Body\") :attributes (list :heading-level 1))~%~
           ~2@T\"Body text.\")~%"))

(defun probe-caret (pane)
  (let ((caret (eikonal.editor.surface:document-surface-caret pane)))
    (multiple-value-bind (x)
        (eikonal.editor.surface::document-surface-caret-metrics pane)
      (list :path (and caret (eikonal.document:document-position-path caret))
            :offset (and caret (eikonal.document:document-position-offset caret))
            :prefix (eikonal.editor.surface:document-surface-caret-prefix pane)
            :x x))))

(defun brief (caret)
  (format nil "path=~s off=~s prefix=~s x=~,2f"
          (getf caret :path) (getf caret :offset) (getf caret :prefix)
          (or (getf caret :x) -1)))

(defun on-frame (fn)
  (eikonal.editor.platform::editor-call-on-frame *frame* fn))

(defun pane-caret ()
  (on-frame
   (lambda ()
     (let ((pane (eikonal.editor.base:frame-main-surface-pane *frame*)))
       (probe-caret pane)))))

(defun press-key (direction)
  (on-frame
   (lambda ()
     (let ((pane (eikonal.editor.base:frame-main-surface-pane *frame*)))
       (eikonal.editor.surface:document-surface-move-caret pane direction)
       (probe-caret pane)))))

(defun first-line-info ()
  (on-frame
   (lambda ()
     (let* ((pane (eikonal.editor.base:frame-main-surface-pane *frame*))
            (layout (eikonal.editor.surface:document-surface-layout pane))
            (lines (eikonal.typesetting:layout-content-lines layout))
            (line (and (plusp (length lines)) (elt lines 0)))
            (prefix (and line (eikonal.typesetting:content-line-prefix line)))
            (boxes (and line (eikonal.typesetting:content-line-boxes line))))
       (list :prefix-string (and prefix (eikonal.typesetting:text-box-string prefix))
             :prefix-x (and prefix (eikonal.typesetting:box-x prefix))
             :first-box-x (and boxes (plusp (length boxes))
                                (eikonal.typesetting:box-x (first boxes)))
             :line-start (and line
                              (eikonal.typesetting:line-box-start-position
                               (eikonal.typesetting:content-line-line line)))
             :stops (and prefix
                         (eikonal.typesetting:layout-line-prefix-stops
                          layout
                          (eikonal.typesetting:line-box-start-position
                           (eikonal.typesetting:content-line-line line)))))))))

(unwind-protect
     (let* ((page (merge-pathnames "open-caret.eikon" *probe-state*))
            (dir (make-pathname :name nil :type nil :defaults page)))
       (ensure-directories-exist page)
       (with-open-file (out page :direction :output :if-exists :supersede
                                 :if-does-not-exist :create :external-format :utf-8)
         (write-string (probe-page-content) out))
       (ignore-errors
         (delete-file (merge-pathnames "open-caret.eikon.autosave" dir)))
       ;; 用户真实起见：`eikonal mnd.eikon` 是启动就带文件（MAKE-STARTUP-MAIN-SESSION），
       ;; 不走 open-path；探针也走这条路（修前 open-path 探针绿、启动路仍红）。
       (setf (uiop:getenv "EIKONAL_OPEN_FILE") (namestring page))
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "open caret start probe"))
       (check "离屏 editor frame 起来"
              (loop repeat 9000
                    until (and *frame* (eikonal.editor.api:editor-window *frame*))
                    do (sleep 0.01)
                    finally (return (and *frame*
                                         (eikonal.editor.api:editor-window *frame*)))))
       (let ((opened
               (loop repeat 600
                     until (let ((description
                                   (ignore-errors
                                     (eikonal.editor.chat:editor-page-description *frame*))))
                             (and description
                                  (string= (namestring (getf description :path))
                                           (namestring page))))
                     do (sleep 0.02)
                     finally (return (let ((description
                                             (ignore-errors
                                               (eikonal.editor.chat:editor-page-description *frame*))))
                                       (and description
                                            (string= (namestring (getf description :path))
                                                     (namestring page))))))))
         (format t "~&@@@ 参考：page=~s~%"
                 (ignore-errors (eikonal.editor.chat:editor-page-description *frame*)))
         (check "页面以 tree 文档打开（主编辑区是 document surface）" opened
                (format nil "~s"
                        (ignore-errors
                          (eikonal.editor.chat:editor-page-description *frame*))))
         (when opened
           ;; 等第一次 display 兑现起始前缀（启动路：版面排好后才设置）。
           (sleep 0.4)
           ;; OLD 路径：修前打开后只把光标落在文字开头（前缀停靠位为空），
           ;; 用来演示探针在这条旧行为上确实会红。
           (when (uiop:getenv "OLD_OPEN_CARET")
             (on-frame
              (lambda ()
                (let ((pane (eikonal.editor.base:frame-main-surface-pane *frame*)))
                  (eikonal.editor.surface:document-surface-apply-caret
                   pane (eikonal.editor.surface:document-surface-caret pane)
                   :prefix nil :refresh :full)))))
           (let* ((info (first-line-info))
                  (at-open (pane-caret)))
             (format t "~&@@@ 参考：首行前缀=~s boxes=~s stops=~s~%"
                     (getf info :prefix-string) (getf info :first-box-x)
                     (length (getf info :stops)))
             (check "第一行是带生成编号的标题（\"1 \"）"
                    (equal (getf info :prefix-string) "1 ")
                    (format nil "~s" (getf info :prefix-string)))
             (check "文档起点：位置 #(0 0)/0"
                    (and (equalp (getf at-open :path) #(0 0))
                         (eql 0 (getf at-open :offset)))
                    (brief at-open))
             (check "新打开时光标停在前缀最左字符「1」（停靠位 0）"
                    (eql 0 (getf at-open :prefix))
                    (brief at-open))
             (let ((text-start-x (getf at-open :x)))
               ;; 先离开前缀回到文字开头，量一次「不在前缀」的 x。
               (let* ((text-start (press-key :right))
                      (at-text-x (getf text-start :x)))
                 (check "按右离开前缀回到文字开头（前缀清空、文档位置不变）"
                        (and (null (getf text-start :prefix))
                             (equalp (getf text-start :path) #(0 0))
                             (eql 0 (getf text-start :offset)))
                        (brief text-start))
                 (check "前缀停靠位的 x 在文字开头左边（盖住「1」）"
                        (and (numberp text-start-x) (numberp at-text-x)
                             (<= (+ text-start-x 8) at-text-x))
                        (format nil "prefix x=~,2f text x=~,2f"
                                (or text-start-x -1) (or at-text-x -1)))
                 (let ((next (press-key :right)))
                   (check "再按右进到文字第一个字符之后（offset 1）"
                          (and (eql 1 (getf next :offset))
                               (null (getf next :prefix)))
                          (brief next)))
                 (let* ((back (on-frame
                               (lambda ()
                                 (let ((pane (eikonal.editor.base:frame-main-surface-pane *frame*)))
                                   (eikonal.editor.surface:document-surface-apply-caret
                                    pane (eikonal.document:make-document-position 0 0))
                                   (probe-caret pane)))))
                        (cover (press-key :left)))
                   (check "回到文字开头后按左，光标又盖住「1」"
                          (and (eql 0 (getf cover :prefix))
                               (equalp (getf cover :path) #(0 0))
                               (eql 0 (getf cover :offset)))
                          (brief cover))
                   (check "从文字开头按左盖住的 x 与打开时的 x 相同"
                          (and (numberp (getf cover :x)) (numberp text-start-x)
                               (< (abs (- (getf cover :x) text-start-x)) 0.5))
                          (format nil "open x=~,2f left x=~,2f back=~s"
                                  (or text-start-x -1) (or (getf cover :x) -1)
                                  (getf back :prefix))))))))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*))
  (ignore-errors (uiop:delete-directory-tree *probe-state* :validate t)))

(format t "~&@@@ 探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ OPEN-CARET-START-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ OPEN-CARET-START-FAILED~%") (uiop:quit 1)))
