;;; check-paragraph-record-indent.lisp --- 段首缩进的段落记录原点不能被首行缩进再移一次。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-paragraph-record-indent.lisp
;;;
;;; 用户 2026-12-17 报「sec 2 和 sec 2.1 之间的内容整体多缩进两个格子，光标到空白处的时候
;;; 还会有字符反白出现」：段落输出记录按 (X + 首行 BOX-X) 定位，而盒坐标（%SHIFT-LINE-X）
;;; 已经是页栏绝对坐标，段首缩进被算两遍 —— 整段右移；光标几何来自版面，落在字左边，
;;; 于是反白字符画在空白处。探针打开一页 numeric 风格（:paragraph-first-indent 2）的
;;; 纯文字段落，要求：有首行缩进的段落，其记录原点 == 正文原点。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t)
  (ql:quickload "eikonal.eikon" :silent t))

(defvar *checks* 0) (defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*) (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  (finish-output)
  ok)

(defvar *frame* nil) (defvar *process* nil) (defvar *error* nil) (defvar *rows* nil)
(defvar *record-count* 0) (defvar *node-count* 0)
(defparameter *document-path*
  (format nil "/tmp/eikonal-paragraph-record-indent-~d.eikon" (random 1000000)))
(with-open-file (out *document-path* :direction :output :if-exists :supersede
                                      :external-format :utf-8)
  (write-string
   (format nil "~{~a~%~}"
           (list
            "(preamble :version 1 :requires (\"eikonal.eikon\") :style :numeric :title \"indent probe\")"
            "(document"
            "(block :heading (list \"Two\") :attributes (quote (:label \"sec:two\" :level 1)))"
            ":line"
            (format nil "\"~{~a ~}\"" (loop repeat 40 collect "word"))
            ":line"
            "(block :heading (list \"Two point one\") :attributes (quote (:label \"sec:two-one\" :level 2)))"
            ")"))
   out))

(cl:in-package #:eikonal.editor.base)
(define-internal-command (com-probe-paragraph-record-indent :command-table global-table) ()
  (setf cl-user::*error* nil cl-user::*rows* nil)
  (handler-case
      (progn
        (eikonal.editor.base::open-path cl-user::*document-path*)
        (let* ((frame eikonal.clim:*application-frame*)
               (main (eikonal.editor.base:frame-main-surface-pane frame))
               (origin (eikonal.editor.surface:document-surface-content-origin-x main))
               (all 0) (rows '()))
          (eikonal.editor.surface:document-surface-refresh frame)
          (labels ((walk (record)
                     (incf all)
                     (when (typep record 'eikonal.editor.surface::document-paragraph-record)
                       (let ((key (eikonal.editor.surface::document-paragraph-record-placement-key record))
                             (pos (multiple-value-list
                                   (eikonal.clim:output-record-position record))))
                         (push (list :origin origin
                                     :record-x (first pos)
                                     :line-keys key
                                     :children
                                     (loop for child in (coerce (eikonal.clim:output-record-children record) 'list)
                                           collect (first (multiple-value-list
                                                           (eikonal.clim:output-record-position child)))))
                               rows)))
                     (handler-case
                         (eikonal.clim:map-over-output-records #'walk record)
                       (error () nil))))
            (when (eikonal.clim:stream-output-history main)
              (walk (eikonal.clim:stream-output-history main))))
          (setf cl-user::*rows* (nreverse rows) cl-user::*record-count* all)))
    (error (c) (setf cl-user::*error* c))))
(cl:in-package #:cl-user)

(defun wait-until (predicate &key (seconds 15))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "paragraph record indent probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame* (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command *frame*
                                          '(eikonal.editor.base::com-probe-paragraph-record-indent))
       (wait-until (lambda () (or *rows* *error*)) :seconds 8)
       (if *error*
           (check "record path 没有报错" nil (princ-to-string *error*))
           (let* ((rows *rows*)
                  (origin (getf (first rows) :origin))
                  (indented (remove-if-not
                             (lambda (row)
                               (let ((k (getf row :line-keys)))
                                 (and (consp k) (consp (first k))
                                      (numberp (first (first k)))
                                      (plusp (first (first k))))))
                             rows)))
             (check "找到段落记录" (not (null rows))
                    (format nil "paragraph-records=~d all-records=~d" (length rows) *record-count*))
             (check "有带首行缩进的段落记录" (not (null indented))
                    (format nil "indented=~d key0=~s" (length indented)
                            (and rows (let ((k (getf (first rows) :line-keys)))
                                        (and (listp k) (subseq k 0 (min 2 (length k))))))))
             (dolist (row rows)
               (let* ((key (getf row :line-keys))
                      (line-x (first (first key)))
                      (record-x (getf row :record-x))
                      (child-x (first (getf row :children))))
                 (check "段落记录原点 == 正文原点（首行缩进不重复计入）"
                        (and (numberp record-x) (numberp origin) (= record-x origin))
                        (format nil "record-x=~s origin=~s line-x=~s" record-x origin line-x))
                 (check "首行首盒绝对 x == 正文原点 + 行 BOX-X"
                        (and (numberp child-x) (numberp origin) (numberp line-x)
                             (= child-x (+ origin line-x)))
                        (format nil "child-x=~s line-x=~s" child-x line-x)))))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.2)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*))
  (ignore-errors (delete-file *document-path*)))

(format t "~&@@@ PARAGRAPH-RECORD-INDENT：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ PARAGRAPH-RECORD-INDENT-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ PARAGRAPH-RECORD-INDENT-FAILED~%") (uiop:quit 1)))
