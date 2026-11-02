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

(check "buffer-text 的定义行是 (defun buffer-text"
       (definition-line-has (find-symbol "BUFFER-TEXT" "EIKONAL.BASE")
                            "(defun buffer-text"))
(check "help-open-source 的定义行是 (defun help-open-source"
       (definition-line-has (find-symbol "HELP-OPEN-SOURCE" "EIKONAL.EDITOR.BASE")
                            "(defun help-open-source"))
(check "参数有文档的符号也落在 defun 行"
       (definition-line-has (find-symbol "OPEN-PATH" "EIKONAL.EDITOR.BASE")
                            "(defun open-path"))
(check "没有记录的符号给 NIL"
       (null (eikonal.editor.base::xref-definition
              (find-symbol "NO-SUCH-XREF-SYMBOL" "EIKONAL.BASE"))))

(report-audit :label "xref 定义位置")
(if (zerop *failures*)
    (progn (format t "~&@@@ XREF-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ XREF-FAILED~%") (uiop:quit 1)))
