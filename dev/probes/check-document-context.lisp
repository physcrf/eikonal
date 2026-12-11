;;; check-document-context.lisp --- EM2 P0: current-document context section.
;;;
;;;   sbcl --non-interactive --disable-debugger \
;;;     --load dev/probes/check-document-context.lisp
;;;
;;; 产品文档页的上下文段：模式（source/document）、revision、未保存、选区、光标
;;; 所在块。只有 `.md`/`.eikon`/tree document 才出现，其他 buffer 不增加 token。
;;; 这个探针测纯格式化与文档页判定，不建窗口、不连模型；live 查询在真窗里另验。
(cl:in-package #:cl-user)

(setf (uiop:getenv "EIKONAL_RUN") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.chat.harness" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defun format-row (doc &optional selection node)
  (eikonal.chat.harness::%document-context-format doc selection node))

(let* ((page (list :name "notes.md" :path "/tmp/notes.md" :kind :document
                   :format "markdown" :modified t :revision 12))
       (selection (list :selection '((3 4) (5 2))))
       (node (list :kind :paragraph :text "Hello
world"))
       (text (format-row page selection node)))
  (format t "~&tree page: ~s~%" text)
  (check "tree document 标 [document] 并带 revision"
         (search "Document: notes.md [document] rev 12" text))
  (check "未保存标记"
         (search "(unsaved)" text))
  (check "选区两端"
         (and (search "Selection: (3:4)-(5:2)" text) t))
  (check "光标块与正文（换行压成一行）"
         (and (search "Caret block: PARAGRAPH" text)
              (search "Hello" text)
              (search "world" text)
              t)))

(let* ((buffer (list :name "draft.md" :path "/tmp/draft.md"
                     :revision 7 :modified nil :format "markdown"))
       (text (format-row buffer nil nil)))
  (format t "~&source buffer: ~s~%" text)
  (check "source buffer 标 [source] 并带 revision"
         (and (search "Document: draft.md [source] rev 7" text)
              (not (search "(unsaved)" text))
              t)))

(let ((lisp (list :name "x.lisp" :path "/tmp/x.lisp" :revision 1 :modified nil)))
  (check "非文档 buffer 不认作文档页"
         (not (eikonal.chat.harness::%document-row-p lisp)))
  (check "文档 buffer 认作文档页"
         (eikonal.chat.harness::%document-row-p
          (list :name "y.md" :path "/tmp/y.md"))))

(let* ((page (list :name "x.eikon" :path "/tmp/x.eikon" :kind :document))
       (long (make-string 500 :initial-element #\x))
       (text (format-row page nil (list :kind :paragraph :text long))))
  (check "块正文截断到 80 字符 + 省略号"
         (let ((line (find-if (lambda (line) (search "Caret block" line))
                              (uiop:split-string text :separator '(#\Newline)))))
           (and line (search "…" line) t)))
  (check "上下文段有长度上限"
         (let ((bounded (eikonal.chat.harness::%document-context-bounded
                         (with-output-to-string (out)
                           (dotimes (i 100)
                             (format out "Document: line ~d ~a~%" i long))))))
           (and (<= (length bounded) 620)
                (search "[truncated]" bounded)
                t))))

(check "无 context/无 agent 时返回空串"
       (string= "" (eikonal.chat.harness::document-context-text '())))

(format t "~&@@@ DOCUMENT-CONTEXT：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(uiop:quit (if (zerop *failures*) 0 1))
