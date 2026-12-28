;;; check-eikon-document-persona.lisp --- Eikon document expert identity and standard workflow.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --disable-debugger \
;;;     --load dev/probes/check-eikon-document-persona.lisp
;;;
;;; The identity is an Eikonal document specialist: .eikon page model, nodes/blocks,
;;; page dialect, styles and cross-references; in :standard it gets the
;;; read-doc/source, inspect-page, verify-and-return workflow.
(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

;; research-plot is a personal identity; load the local card file when present.
(let ((personal (merge-pathnames ".eikonal.d/personas.lisp" (user-homedir-pathname))))
  (when (probe-file personal)
    (load personal)))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name (and (not ok) detail))
  (finish-output)
  ok)

(defun prompt-has (needle prompt)
  (and (search needle prompt) t))

;;; --- pure persona selection ---
(let* ((base (eikonal.chat:chat-persona-prefix :eikon-document-expert))
       (standard (eikonal.chat:chat-persona-prefix-for-mode
                  :eikon-document-expert :standard))
       (runtime (eikonal.chat:chat-persona-prefix-for-mode
                 :eikon-document-expert :runtime-dev))
       (plot (eikonal.chat:chat-persona-prefix-for-mode
              :research-plot :standard)))
  (check "Eikon 文档专家身份存在且名字/标签正确"
         (and (eikonal.chat:chat-persona-p :eikon-document-expert)
              (equal "eikon-document-expert"
                     (eikonal.chat:chat-persona-name :eikon-document-expert))
              (equal "Eikon 文档专家"
                     (eikonal.chat:chat-persona-label :eikon-document-expert))))
  (check "身份自述 Eikonal 文档专家并列出关键页面模型"
         (and (prompt-has "Eikonal document expert" base)
              (prompt-has ".eikon" base)
              (prompt-has "documentation/eikon-mode.md" base)
              (prompt-has "documentation/document-model.md" base)
              (prompt-has "whitelisted Lisp page" base)
              (prompt-has "eikonal.page:define-page-operator" base)))
  (check "要求区分页面编辑与模型/provider/codec 改动"
         (and (prompt-has "page form or document node" base)
              (prompt-has "document-model, provider or codec change" base)))
  (check "回复要求简洁，不贴代码/整页 form"
         (and (prompt-has "Output style: concise" base)
              (prompt-has "do not paste source code" base)
              (not (prompt-has "Put the complete edit" base))
              (prompt-has "Do not paste code" standard)))
  (check "标准模式追加读文档/检查页面/落回当前页工作流"
         (and (prompt-has "document practitioner" standard)
              (prompt-has "lisp-eval or bash" standard)
              (prompt-has "load/save/export round-trip" standard)
              (prompt-has "Return to the current page" standard)))
  (check "非标准模式不追加标准模式段"
         (and (string= base runtime)
              (null (search "document practitioner" runtime))))
  (check "其他身份的附加段不受影响"
         (and (prompt-has "scientific illustrator" plot)
              (null (search "document practitioner" plot))))
  (check "中英文别名解析到 Eikon 文档专家"
         (and (eq :eikon-document-expert
                  (eikonal.chat:chat-persona-from-name "eikon文档专家"))
              (eq :eikon-document-expert
                  (eikonal.chat:chat-persona-from-name "eikon 文档专家"))
              (eq :eikon-document-expert
                  (eikonal.chat:chat-persona-from-name "文档专家"))
              (eq :eikon-document-expert
                  (eikonal.chat:chat-persona-from-name "eikon-document-expert"))))
  (check "标准变体首行不变，状态栏标签仍可反查"
         (let ((first (subseq standard 0 (position #\Newline standard))))
           (and (string= first (subseq base 0 (position #\Newline base)))
                (equal "Eikon 文档专家"
                       (eikonal.chat:chat-persona-label-for-prefix standard))))))

;;; --- the identity chooser shows the new option ---
(let* ((session (make-instance 'eikonal.chat:chat-session))
       (items (eikonal.editor.base::chat-persona-choice-items session))
       (item (find :eikon-document-expert items
                   :key (lambda (entry) (getf entry :value))))
       (names (eikonal.chat:chat-persona-names)))
  (check "身份选择卡包含 Eikon 文档专家"
         (and item
              (equal "Eikon 文档专家" (getf item :label))
              (prompt-has ".eikon" (or (getf item :description) ""))))
  (check "选择卡条目数与登记身份数一致"
         (= (length items) (length (rest names))))
  (check "命令行候选包含 eikon-document-expert"
         (and (member "eikon-document-expert" names :test #'string=) t)))

(format t "~&@@@ EIKON-DOCUMENT-PERSONA：检查数 = ~d，失败数 = ~d~%"
        *checks* *failures*)
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ EIKON-DOCUMENT-PERSONA-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ EIKON-DOCUMENT-PERSONA-FAILED~%") (uiop:quit 1)))
