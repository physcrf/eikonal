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

(report-audit :label "xref 定义/引用")
(if (zerop *failures*)
    (progn (format t "~&@@@ XREF-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ XREF-FAILED~%") (uiop:quit 1)))
