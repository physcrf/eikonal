;;; 审计：documentation 作为对象槽的覆盖率（Q3-G4 第一片）。
;;;
;;;   sbcl --non-interactive --load check-documentation-coverage.lisp
;;;
;;; 回答什么问题
;;; ------------
;;; 「C-h / 平台自述能点到的东西，是不是都有说明？」G4 的判据是稳定命令/模式/
;;; face/kind 100% 可 C-h。这一版先把三类有文档槽的收齐：
;;;
;;;   * 命令：`help-all-commands` 里每个符号都有 `(documentation sym 'function)`；
;;;   * 模式：每个注册模式都有 `MODE-DOCUMENTATION`（没有就退 `MODE-DESCRIPTION`）；
;;;   * face：每个 `all-faces` 都有 `FACE-DOCUMENTATION`；
;;;   * object kind：每个内置/登记的 kind 都有 `DOCUMENT-OBJECT-KIND-DOCUMENTATION`
;;;     （G4 第二片加槽）；
;;;   * document format：每个登记格式的 `:DESCRIPTION` 非空。
;;;
;;; 哪条断言曾在哪个 bug 上红过
;;; ----------------------------
;;;   * 「模式 100% 有文档」：`platform-modes` 的 :doc 一直取
;;;     `(documentation (mode-name m) 'function)`，而模式文档根本没有槽，于是 8 个
;;;     模式全部是 NIL——agent 自述里模式没有说明，C-h 也点不到。加槽后这里红。
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  ;; 文档格式由 codec 包登记：不加载它们，*DOCUMENT-FORMATS* 是空的（假绿）。
  (ql:quickload "eikonal.markdown" :silent t)
  (ql:quickload "eikonal.eikon" :silent t))

(defun commands-without-doc ()
  (remove-if (lambda (symbol)
               (let ((doc (documentation symbol 'function)))
                 (and doc (plusp (length doc)))))
             (eikonal.editor.base::help-all-commands)))

(defun modes-without-doc ()
  (remove-if (lambda (mode)
               (let ((doc (or (eikonal.base:mode-documentation mode)
                              (eikonal.base:mode-description mode))))
                 (and doc (plusp (length doc)))))
             (eikonal.base:all-registered-modes)))

(defun faces-without-doc ()
  (remove-if (lambda (face)
               (let ((doc (eikonal.theme:face-documentation face)))
                 (and doc (plusp (length doc)))))
             (eikonal.theme:all-faces)))

(defun object-kinds ()
  "所有登记过的 object kind（内置 + 运行时登记）。"
  (remove-duplicates
   (append eikonal.document::*builtin-document-object-kinds*
           (mapcar #'car eikonal.document::*registered-document-object-kinds*))
   :test #'eq))

(defun kinds-without-doc ()
  (remove-if (lambda (kind)
               (let ((doc (eikonal.document:document-object-kind-documentation kind)))
                 (and doc (plusp (length doc)))))
             (object-kinds)))

(defun document-formats ()
  "所有登记过的 document format（按后缀表去重）。"
  (remove-duplicates
   (mapcar #'cdr eikonal.base::*document-formats*)
   :test #'eq))

(defun formats-without-description ()
  (remove-if (lambda (format)
               (let ((doc (eikonal.base::document-format-description format)))
                 (and doc (plusp (length doc)))))
             (document-formats)))

(let* ((commands (eikonal.editor.base::help-all-commands))
       (modes (eikonal.base:all-registered-modes))
       (faces (eikonal.theme:all-faces))
       (commands-missing (commands-without-doc))
       (modes-missing (modes-without-doc))
       (faces-missing (faces-without-doc))
       (kinds-missing (kinds-without-doc))
       (formats (document-formats))
       (formats-missing (formats-without-description)))
  (check "命令 100% 有文档" (null commands-missing)
         (format nil "~d 个命令，缺 ~d 个：~{~a~^, ~}"
                 (length commands) (length commands-missing)
                 (mapcar #'symbol-name commands-missing)))
  (check "模式 100% 有文档" (null modes-missing)
         (format nil "~d 个模式，缺 ~d 个：~{~a~^, ~}"
                 (length modes) (length modes-missing)
                 (mapcar #'eikonal.base:mode-name modes-missing)))
  (check "face 100% 有文档" (null faces-missing)
         (format nil "~d 个 face，缺 ~d 个：~{~a~^, ~}"
                 (length faces) (length faces-missing)
                 (mapcar #'eikonal.theme:face-name faces-missing)))
  (check "object kind 100% 有文档" (null kinds-missing)
         (format nil "~d 个 kind，缺 ~d 个：~{~a~^, ~}"
                 (length (object-kinds)) (length kinds-missing) kinds-missing))
  (check "document format 100% 有说明" (null formats-missing)
         (format nil "~d 个格式，缺 ~d 个：~{~a~^, ~}"
                 (length formats) (length formats-missing)
                 (mapcar #'eikonal.base::document-format-name formats-missing)))
  (check "至少登记了一种文档格式" (plusp (length formats))
         (format nil "登记 ~d 种" (length formats)))
  (check "各类覆盖数字可读"
         (and (plusp (length commands)) (plusp (length modes)) (plusp (length faces)))
         (format nil "命令 ~d / 模式 ~d / face ~d"
                 (length commands) (length modes) (length faces)))
  (format t "~&@@@ 文档覆盖：命令 ~d / 模式 ~d / face ~d / object kind ~d / 文档格式 ~d~%"
          (length commands) (length modes) (length faces)
          (length (object-kinds)) (length formats)))

(unless (report-audit :label "文档覆盖")
  (uiop:quit 1))
(format t "~&@@@ DOCUMENTATION-COVERAGE-OK~%")
(finish-output)
