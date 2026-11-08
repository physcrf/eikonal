;;; 审计：xref 的定义位置数据（M-. 的底层）。
;;;
;;;   sbcl --non-interactive --load check-xref.lisp
;;;
;;; 只验数据：符号 → (路径 行号) 的行号要落在**真正的顶层形式**上（按行内容断言，
;;; 不认「偏移能算出来」）；不建 frame、不打开文件——跳转本身由 HELP-OPEN-SOURCE 负责。
;;; 也钉住行号换算的两个坑：SBCL 的偏移是 UTF-8 字节（不是字符），落点常在前一个
;;; 顶层形式的末尾/注释块上。
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defun line-text (path line)
  (with-open-file (in path :external-format :utf-8)
    (loop for text = (read-line in nil nil)
          for number from 1
          while text
          when (= number line)
            return text)))

(defun definition-line-has (symbol expected)
  (multiple-value-bind (path offset line)
      (eikonal.editor.base::xref-definition symbol)
    (declare (ignore offset))
    (and path line
         (let ((text (line-text path line)))
           (and text (search expected text))))))

(check "buffer-text 的定义行是 (defgeneric buffer-text"
       ;; P3 起 buffer-text 是 generic：Cluffer 方法与 document 方法各一份。
       (definition-line-has (find-symbol "BUFFER-TEXT" "EIKONAL.BASE")
                            "(defgeneric buffer-text"))
(check "help-open-source 的定义行是 (defun help-open-source"
       (definition-line-has (find-symbol "HELP-OPEN-SOURCE" "EIKONAL.EDITOR.BASE")
                            "(defun help-open-source"))
(check "参数有文档的符号也落在 defun 行"
       (definition-line-has (find-symbol "OPEN-PATH" "EIKONAL.EDITOR.BASE")
                            "(defun open-path"))
(check "没有记录的符号给 NIL"
       (null (eikonal.editor.base::xref-definition
              (make-symbol "NO-SUCH-XREF-SYMBOL-ZZZ"))))

;;; ---------------------------------------------------------------------------
;;; 引用（M-?）：只扫已加载系统的源文件
;;; ---------------------------------------------------------------------------

(defun help-output-text (out)
  "把 HELP-OUTPUT 的块按顺序摊平成一段字（块是 (:text/:title 字) 或 (:link 标签 目标)）。"
  (with-output-to-string (stream)
    (dolist (chunk (reverse (eikonal.editor.base::help-output-chunks out)))
      (format stream "~a" (second chunk)))))

(let* ((symbol (find-symbol "BUFFER-TEXT" "EIKONAL.BASE"))
       (hits (eikonal.editor.base::help-xref-references symbol)))
  (check "buffer-text 有引用，且有一条落在 file-io.lisp"
         (and hits
              (some (lambda (hit)
                      (search "file-io.lisp" (namestring (first hit))))
                    hits)))
  (check "每条引用行都含符号名（大小写不敏感）"
         (every (lambda (hit)
                  (search "buffer-text" (string-downcase (third hit))))
                hits)))

(let* ((symbol (find-symbol "BUFFER-TEXT" "EIKONAL.BASE"))
       (out (eikonal.editor.base::help-render-topic (list :xref symbol)))
       (text (help-output-text out)))
  (check "xref 主题页有标题与文件:行 链接"
         (and (search "xref" text)
              (search "file-io.lisp:" text))))

(check "没有引用的符号返回空表"
       (null (eikonal.editor.base::help-xref-references
              (make-symbol "NO-SUCH-XREF-SYMBOL-ZZZ"))))

;;; 工作区级：同级 checkout 没加载时也能查到（含 `api:editor-window` 这种限定名）。
(let* ((symbol (find-symbol "EDITOR-WINDOW" "EIKONAL.EDITOR.BASE"))
       (hits (eikonal.editor.base::help-xref-references
              symbol :include-packages t)))
  (check "包源码里查到 eikonal.pdf 的 editor-window 引用"
         (some (lambda (hit)
                 (and (search "eikonal.pdf" (namestring (first hit)))
                      (search "editor-window" (third hit))))
               hits))
  (check "同级 checkout 的源文件表非空"
         (plusp (length (eikonal.editor.base::help-xref-package-files)))))

;;; CLIM 后端与 harness 不在编辑器的依赖闭包里，但同属这份代码库，M-? 要能查到。
(let ((dirs (mapcar (lambda (dir) (car (last (pathname-directory dir))))
                    (eikonal.editor.base::help-xref-package-directories))))
  (check "同级 checkout 含 eikonal.clim 与 eikonal.harness"
         (and (member "eikonal.clim" dirs :test #'string=)
              (member "eikonal.harness" dirs :test #'string=))))

(let ((hits (eikonal.editor.base::help-xref-references
             (make-symbol "DISPATCH-REPAINT") :include-packages t)))
  (check "clim 源码里查到 dispatch-repaint（只在该仓出现）"
         (some (lambda (hit)
                 (search "eikonal.clim" (namestring (first hit))))
               hits)))

(let ((hits (eikonal.editor.base::help-xref-references
             (make-symbol "REGISTER-SCHEDULE-GUIDANCE") :include-packages t)))
  (check "harness 源码里查到 register-schedule-guidance（只在该仓出现）"
         (some (lambda (hit)
                 (search "eikonal.harness" (namestring (first hit))))
               hits)))

;;; ---------------------------------------------------------------------------
;;; 回跳栈（M-,）
;;; ---------------------------------------------------------------------------

(let ((eikonal.editor.base::*help-xref-position-stack* '()))
  (check "空栈回跳给 NIL"
         (multiple-value-bind (buffer line column)
             (eikonal.editor.base::help-xref-pop-position)
           (and (null buffer) (null line) (null column))))
  (let* ((buffer (eikonal.base:make-empty-standard-buffer))
         (point (eikonal.text.editing:point buffer)))
    (eikonal.editor.base::help-xref-push-position buffer point)
    (multiple-value-bind (back line column)
        (eikonal.editor.base::help-xref-pop-position)
      (check "回跳栈 push/pop 往返（行/列 0 起）"
             (and (eq back buffer) (= line 0) (= column 0)))))
  (check "没有 buffer/point 时不压栈"
         (and (null (eikonal.editor.base::help-xref-push-position nil nil))
              (null eikonal.editor.base::*help-xref-position-stack*))))

(report-audit :label "xref 定义/引用/回跳")
(if (zerop *failures*)
    (progn (format t "~&@@@ XREF-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ XREF-FAILED~%") (uiop:quit 1)))
