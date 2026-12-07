;;; user-error.lisp --- T4: the user-visible error contract.
;;;
;;; Every user-facing failure has the same shape:
;;;   1. a Chinese summary (no raw Lisp/OS text),
;;;   2. a detail line that may contain the raw condition for copying,
;;;   3. one action (retry / dismiss / copy / open inbox),
;;;   4. a stable id (the help/error catalog can look it up).
;;;
;;; The six known faces are wired here; the contract is deliberately in
;;; eikonal.base so chat/store, package loading, themes, autosave, eval and the
;;; image fallback can all use it without depending on the GUI.  Showing it is
;;; dynamic (DISPLAY-MESSAGE lookup): a headless image still records the error.
(in-package #:eikonal.base)

(defstruct (user-error (:constructor %make-user-error))
  (id :unknown :type (or keyword string))
  (summary "" :type string)
  (detail "" :type string)
  (action nil :type (or null string))
  (category :unknown :type keyword)
  (time 0 :type integer))

(defparameter +user-error-catalog+
  '((:chat/save . ("聊天记录没能保存"
                   "聊天照常；可以重试保存，或清空这条错误。" :optional))
    (:autosave . ("自动保存失败"
                  "原文件没有改动；可以重试，或检查状态目录权限。" :optional))
    (:package/load . ("扩展包没能加载"
                      "其它功能照常；可以重试，或跳过这个包。" :optional))
    (:theme/load . ("主题没能加载"
                    "已用默认主题；可以重试，或换一个主题。" :optional))
    (:eval . ("这段代码没有跑完"
              "可以看条件/重启重试，或复制 debug-report。" :bug))
    (:image/load . ("图片资源没能加载"
                    "已退回占位绘制；可以重试，或检查资源文件。" :optional)))
  "ID -> (SUMMARY ACTION); the catalog is the stable UI contract.")

(defparameter *user-error-inbox-limit* 50)
(defvar *user-error-inbox* '()
  "Newest-first USER-ERROR structs; bounded.")
(defvar *user-error-lock* (sb-thread:make-mutex :name "eikonal user errors"))

(defun user-error-definition (id)
  (cdr (assoc id +user-error-catalog+)))

(defun user-error-text (error)
  "First line summary; then the detail; then the single action."
  (with-output-to-string (out)
    (format out "~a" (user-error-summary error))
    (when (plusp (length (user-error-detail error)))
      (format out "~%~a" (user-error-detail error)))
    (when (user-error-action error)
      (format out "~%动作：~a" (user-error-action error)))))

(defun user-error-plist (error)
  "Stable wire shape for tools/help; no prose parsing."
  (list :id (user-error-id error)
        :summary (user-error-summary error)
        :detail (user-error-detail error)
        :action (user-error-action error)
        :category (user-error-category error)
        :time (user-error-time error)))

(defun user-error-inbox ()
  (sb-thread:with-mutex (*user-error-lock*)
    (copy-list *user-error-inbox*)))

(defun clear-user-error-inbox ()
  (sb-thread:with-mutex (*user-error-lock*)
    (prog1 (length *user-error-inbox*)
      (setf *user-error-inbox* '()))))

(defun %show-user-error (error)
  (let* ((package (find-package "EIKONAL.ESCLADOS.MINIBUFFER"))
         (symbol (and package (find-symbol "DISPLAY-MESSAGE" package))))
    (when (and symbol (fboundp symbol))
      ;; swallow-ok: minibuffer display is best-effort; the inbox entry is already recorded.
      (ignore-errors (funcall symbol "~a" (user-error-text error))))))

(defun present-user-error (id &key detail action (summary nil) (show t))
  "Record and show one user-visible error; answers the USER-ERROR struct.

DETAIL may be a condition or a string; its printed form is kept for copying.
The summary comes from +USER-ERROR-CATALOG+ unless SUMMARY overrides it."
  (let* ((definition (user-error-definition id))
         (error (%make-user-error
                 :id id
                 :summary (or summary (first definition) "发生了一个错误")
                 :detail (if detail (princ-to-string detail) "")
                 :action (or action (second definition))
                 :category (or (third definition) :unknown)
                 :time (get-universal-time))))
    (sb-thread:with-mutex (*user-error-lock*)
      (push error *user-error-inbox*)
      (when (> (length *user-error-inbox*) *user-error-inbox-limit*)
        (setf *user-error-inbox*
              (subseq *user-error-inbox* 0 *user-error-inbox-limit*))))
    (when show (%show-user-error error))
    error))
