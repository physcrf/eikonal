;;; check-research-plot-persona.lisp --- 科研画图高手 identity and eikonal.image workflow.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --disable-debugger \
;;;     --load dev/probes/check-research-plot-persona.lisp
;;;
;;; The identity is a plotting specialist that knows eikonal.image; in :standard
;;; it gets the read-render-verify-return workflow.  Other modes keep the base.
(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

;; This identity is personal, not part of the default registry.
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
(let* ((base (eikonal.chat:chat-persona-prefix :research-plot))
       (standard (eikonal.chat:chat-persona-prefix-for-mode
                  :research-plot :standard))
       (runtime (eikonal.chat:chat-persona-prefix-for-mode
                 :research-plot :runtime-dev))
       (gtempo (eikonal.chat:chat-persona-prefix-for-mode
                :gtempo-expert :standard)))
  (check "科研画图高手身份存在且指名字段正确"
         (and (eikonal.chat:chat-persona-p :research-plot)
              (equal "research-plot"
                     (eikonal.chat:chat-persona-name :research-plot))
              (equal "科研画图高手"
                     (eikonal.chat:chat-persona-label :research-plot))))
  (check "身份自述熟悉 eikonal.image 并列出关键子系统"
         (and (prompt-has "scientific plotting expert" base)
              (prompt-has "eikonal.image" base)
              (prompt-has "code/eikon/image/" base)
              (prompt-has "image/dsl.lisp" base)
              (prompt-has "eikonal.sketch" base)
              (prompt-has "image/figure.lisp" base)))
  (check "要求可复现与验证产物"
         (and (prompt-has "honest, legible figures" base)
              (prompt-has "Verify what you produce" base)
              (prompt-has "Output style: concise" base)
              (not (prompt-has "Put the complete" base))))
  (check "图上的数由脚本从所选数据算出并跟随数据/图注同步"
         (and (prompt-has "Derive numbers in the script" base)
              (prompt-has "floor = error at the largest bond cap" base)
              (prompt-has "never hard-code" base)))
  (check "核对文档实际包含的 PDF 与旧构建"
         (and (prompt-has "Check the artifact the document actually includes" base)
              (prompt-has "regenerate and sync every included copy" base)
              (prompt-has "built paper page" base)))
  (check "沿斜率线的标注旋转与清障"
         (and (prompt-has "rotate a label along the slope or guide line" base)
              (prompt-has "instead of shrinking text" base)
              (prompt-has "single-series panel" base)))
  (check "标准模式追加读源码/渲染检查/落回当前页工作流"
         (and (prompt-has "scientific illustrator" standard)
              (prompt-has "lisp-eval or bash" standard)
              (prompt-has "code/eikon/image/" standard)
              (prompt-has "Return to the current page" standard)))
  (check "非标准模式不追加标准模式段"
         (and (string= base runtime)
              (null (search "scientific illustrator" runtime))))
  (check "其他身份的附加段不受影响"
         (and (prompt-has "GTEMPO practitioner" gtempo)
              (null (search "scientific illustrator" gtempo))))
  (check "中文/英文别名解析到科研画图高手"
         (and (eq :research-plot (eikonal.chat:chat-persona-from-name "科研画图高手"))
              (eq :research-plot (eikonal.chat:chat-persona-from-name "画图"))
              (eq :research-plot (eikonal.chat:chat-persona-from-name "research-plot"))))
  (check "标准变体首行不变，状态栏标签仍可反查"
         (let ((first (subseq standard 0 (position #\Newline standard))))
           (and (string= first (subseq base 0 (position #\Newline base)))
                (equal "科研画图高手"
                       (eikonal.chat:chat-persona-label-for-prefix standard))))))

;;; --- the identity chooser shows the new option ---
(let* ((session (make-instance 'eikonal.chat:chat-session))
       (items (eikonal.editor.base::chat-persona-choice-items session))
       (item (find :research-plot items
                   :key (lambda (entry) (getf entry :value))))
       (names (eikonal.chat:chat-persona-names)))
  (check "身份选择卡包含科研画图高手"
         (and item
              (equal "科研画图高手" (getf item :label))
              (prompt-has "eikonal.image" (or (getf item :description) ""))))
  (check "选择卡条目数与登记身份数一致"
         (= (length items) (length (rest names))))
  (check "命令行候选包含 research-plot"
         (and (member "research-plot" names :test #'string=) t)))

(format t "~&@@@ RESEARCH-PLOT-PERSONA：检查数 = ~d，失败数 = ~d~%"
        *checks* *failures*)
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ RESEARCH-PLOT-PERSONA-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ RESEARCH-PLOT-PERSONA-FAILED~%") (uiop:quit 1)))
