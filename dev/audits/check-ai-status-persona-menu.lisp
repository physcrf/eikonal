;;; 审计：顶栏身份菜单（2026-11-27）。
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (asdf:load-system "eikonal.editor"))

(let* ((items (eikonal.editor.base::ai-status-persona-menu-items))
       (values (loop for item in items collect (getf (rest item) :value)))
       (labels (mapcar #'first items)))
  (check "身份菜单第一项是 auto"
         (and (string= (first labels) "auto（按页面）")
              (eq (first values) :auto)))
  (check "身份菜单覆盖全部登记身份"
         (and (= (length items) (length (eikonal.chat:chat-persona-names)))
              (loop for name in (rest (eikonal.chat:chat-persona-names))
                    for key = (eikonal.chat:chat-persona-from-name name)
                    always (member key values))))
  (check "身份菜单标签不重复"
         (= (length labels) (length (remove-duplicates labels :test #'string=))))
  (check "身份 piece 可携带 presentation"
         (let ((piece (eikonal.editor.base::make-ai-status-piece
                       "Lisp master" eikonal.clim:+gray20+
                       :presentation 'ai-status-identity)))
           (eq (eikonal.editor.base::ai-status-piece-presentation piece)
               'ai-status-identity))))

;;; 2026-11-30：数学/物理身份不只是标签，prompt 必须要求逐步推导、文字连接与
;;; final answer 完整；否则模型会按 coding agent 的简洁风格只给结论。
(let ((phys (eikonal.chat:chat-persona-prefix :theoretical-physicist))
      (math (eikonal.chat:chat-persona-prefix :mathematician)))
  (check "理论物理学家 prompt 要求逐步推导并解释每步"
         (and (search "each nontrivial step" phys)
              (search "explain in prose" phys)
              (search "derivation, not a list of results" phys))
         phys)
  (check "理论物理学家 prompt 要求完整推导写进 final answer"
         (and (search "final answer" phys)
              (search "not only in hidden reasoning" phys))
         phys)
  (check "数学家 prompt 也要求证明式论证"
         (and (search "each nontrivial implication" math)
              (search "proof, not a list of results" math)
              (search "final answer" math))
         math)
  (check "多行 persona 的第一行仍能映射回状态栏短标签"
         (and (string= (eikonal.chat:chat-persona-label-for-prefix
                        "You are a theoretical physicist.")
                       "theoretical physicist")
              (string= (eikonal.chat:chat-persona-label-for-prefix
                        "You are a mathematician.")
                       "mathematician"))
         nil)
  (check "所有身份前缀非空"
         (loop for name in (eikonal.chat:chat-persona-names)
               for key = (eikonal.chat:chat-persona-from-name name)
               always (or (null key)
                          (plusp (length (eikonal.chat:chat-persona-prefix key)))))
         nil))

  (check "所有身份都带行为约定、final answer 与用户语言要求"
         (loop for name in (eikonal.chat:chat-persona-names)
               for key = (eikonal.chat:chat-persona-from-name name)
               always (or (null key)
                          (let ((prefix (eikonal.chat:chat-persona-prefix key)))
                            (and (search "final answer" prefix)
                                 (search "hidden reasoning" prefix)
                                 (search "user's language" prefix)
                                 (> (length prefix) 160)))))
         nil)
  (check "各身份的专门要求都在"
         (and (search "code answers"
                      (eikonal.chat:chat-persona-prefix :lisp-master))
              (search "preserve the author's voice"
                      (eikonal.chat:chat-persona-prefix :writing))
              (search "typesetting-ready LaTeX"
                      (eikonal.chat:chat-persona-prefix :math))
              (search "cite sources"
                      (eikonal.chat:chat-persona-prefix :research))
              (search "concrete next step"
                      (eikonal.chat:chat-persona-prefix :general)))
         nil)
  (check "每个身份的第一行都能映射回状态栏短标签"
         (loop for entry in eikonal.chat::+chat-personas+
               always (string= (eikonal.chat:chat-persona-label-for-prefix
                                (eikonal.chat::%persona-first-line (third entry)))
                               (fourth entry)))
         nil)

(report-audit :label "身份菜单检查")
