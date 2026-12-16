;;; check-abstract-title-centered.lisp --- 页头 "Abstract" 一行必须居中
;;;
;;;   sbcl --non-interactive --load dev/probes/check-abstract-title-centered.lisp
;;;
;;; 用户 2026-12-16 报：「Abstract 这个词居中」。
;;; 页面把摘要标题写成页头里独立一行（`(DOCUMENT … :LINE "Abstract" :LINE …)`），
;;; 解析后是单独一段纯文本；排版层必须把这一段居中，正文段保持左对齐。
;;;
;;; 判据（纯类型层，确定性）：
;;;   A. 页头 "Abstract" 单独成段（与后文摘要是两段）。
;;;   B. 该段的默认段落样式带 :align :center 和 :align-width = 版心宽。
;;;   C. 正文段不带 :align（仍左对齐）。
;;;   D. 端到端排版：Abstract 行盒 x ≈ (width - 行宽)/2 > 0；正文行 x = 0。
;;;
;;; 手动探针，不进 make test。
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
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
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defun probe-split-paragraphs (nodes)
  "按 :LINE-BREAK 分段，和排版引擎的 %PARAGRAPHS 同规矩。"
  (let ((paragraphs '())
        (current '()))
    (dolist (node nodes)
      (if (eq (eikonal.document:node-kind node) :line-break)
          (when current
            (push (nreverse current) paragraphs)
            (setf current '()))
          (push node current)))
    (when current (push (nreverse current) paragraphs))
    (nreverse paragraphs)))

(defun probe-paragraph-text (nodes)
  (format nil "~{~a~}"
          (loop for node in nodes
                for text = (ignore-errors (eikonal.document:node-text node))
                when (stringp text) collect text)))

(defun probe-abstract-check ()
  (let* ((mode (eikonal.editor.api:find-mode-for-pathname
                #p"probe-abstract.eikon"))
         (source (format nil "(PREAMBLE :VERSION 1 :TITLE ~s)~%(DOCUMENT \"Author\" :LINE \"Abstract\" :LINE \"Body text\")"
                         "Probe"))
         (document (eikonal.mode:mode-parse-document mode source
                                                     :path #p"probe-abstract.eikon"))
         (nodes (eikonal.document:document-nodes document))
         (paragraphs (probe-split-paragraphs nodes))
         (abstract (find "Abstract" paragraphs :key #'probe-paragraph-text
                                               :test #'string=))
         (body (find "Body text" paragraphs :key #'probe-paragraph-text
                                          :test #'string=)))
    (check "页头 Abstract 单独成段" (and abstract body)
           (format nil "paragraphs=~a" (length paragraphs)))
    (let ((style (eikonal.editor.surface::document-surface-default-paragraph-style
                  abstract 400))
          (body-style (eikonal.editor.surface::document-surface-default-paragraph-style
                       body 400)))
      (check "Abstract 段样式居中"
             (and (eq (getf style :align) :center)
                  (eql (getf style :align-width) 400))
             (format nil "style=~s" style))
      (check "正文段样式不居中"
             (null (getf body-style :align))
             (format nil "body-style=~s" body-style)))
    (let* ((layout (eikonal.typesetting:typeset-document
                    document (eikonal.typesetting::make-fixed-metrics)
                    :width 400
                    :paragraph-style
                    #'eikonal.editor.surface::document-surface-default-paragraph-style))
           (lines (eikonal.typesetting::layout-lines layout))
           (line (find-if (lambda (line)
                            (let ((first (ignore-errors
                                           (eikonal.typesetting::line-box-node-first line)))
                                  (last (ignore-errors
                                          (eikonal.typesetting::line-box-node-last line))))
                              (and (integerp first) (integerp last)
                                   (loop for i from first to last
                                         thereis (eq (nth i nodes)
                                                     (first abstract))))))
                          lines))
           (body-line (find-if (lambda (line)
                                 (let ((first (ignore-errors
                                                (eikonal.typesetting::line-box-node-first line)))
                                       (last (ignore-errors
                                               (eikonal.typesetting::line-box-node-last line))))
                                   (and (integerp first) (integerp last)
                                        (loop for i from first to last
                                              thereis (eq (nth i nodes)
                                                          (first body))))))
                               lines)))
      (let* ((x (and line (eikonal.typesetting::box-x line)))
             (w (and line (eikonal.typesetting::box-width line)))
             (expected (and w (/ (- 400 w) 2)))
             (body-x (and body-line (eikonal.typesetting::box-x body-line))))
        (check "Abstract 行盒水平居中"
               (and (numberp x) (numberp w)
                    (> x 0)
                    (<= (abs (- x expected)) 1))
               (format nil "x=~a width=~a expected=~a" x w expected))
        (check "正文行盒仍左对齐"
               (and (numberp body-x) (<= (abs body-x) 1))
               (format nil "body-x=~a" body-x))))))

(handler-case (probe-abstract-check)
  (error (condition)
    (check "Abstract 居中探针无错误" nil (princ-to-string condition))))

(format t "~&@@@ Abstract 居中断言探针：检查数 = ~d，失败数 = ~d~%"
        *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
