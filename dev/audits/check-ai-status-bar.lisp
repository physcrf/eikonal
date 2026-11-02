;;; 审计：AI 顶栏的纯数据/标签函数（ai-status-bar.lisp）。
;;;
;;;   sbcl --non-interactive --load check-ai-status-bar.lisp
;;;
;;; 不建窗口：只验标签、权限项、右侧计数的取舍；绘制和事件循环由离屏 GUI 审计覆盖。
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(check "AI 顶栏：标准模式标签"
       (equal (eikonal.editor.base::ai-status-mode-label :standard) "标准模式"))
(check "AI 顶栏：极简模式标签"
       (equal (eikonal.editor.base::ai-status-mode-label :minimal) "极简模式"))
(check "AI 顶栏：未知模式退回标准"
       (equal (eikonal.editor.base::ai-status-mode-label nil) "标准模式"))

(check "AI 顶栏：三种权限标签"
       (and (equal (eikonal.editor.base::ai-status-permission-label :read-only)
                   "仅可查看")
            (equal (eikonal.editor.base::ai-status-permission-label
                    :workspace-write)
                   "工作区内修改")
            (equal (eikonal.editor.base::ai-status-permission-label
                    :danger-full-access)
                   "完全权限")))
(check "AI 顶栏：未知权限不画"
       (null (eikonal.editor.base::ai-status-permission-label :unknown)))
(check "AI 顶栏：权限项带对应图标"
       (let ((piece (eikonal.editor.base::ai-status-permission-piece
                     '(:permission :read-only))))
         (and piece
              (eq (eikonal.editor.base::ai-status-piece-icon piece) :read-only)
              (equal (eikonal.editor.base::ai-status-piece-text piece)
                     "仅可查看"))))
(check "AI 顶栏：没有权限模式时没有权限项"
       (null (eikonal.editor.base::ai-status-permission-piece '())))
(check "AI 顶栏：动作空间短标签照后端给的原样画"
       (let ((piece (eikonal.editor.base::ai-status-action-space-piece
                     '(:action-space "act"))))
         (and piece
              (equal (eikonal.editor.base::ai-status-piece-text piece) "act"))))
(check "AI 顶栏：没有动作空间时不画"
       (null (eikonal.editor.base::ai-status-action-space-piece '())))
(check "AI 顶栏：右侧只画非零子代理/后台"
       (let ((pieces (eikonal.editor.base::ai-status-right-pieces
                      '(:subagents 2 :jobs 1))))
         (and (= (length pieces) 2)
              (equal (eikonal.editor.base::ai-status-piece-text (first pieces))
                     "子代理 2")
              (equal (eikonal.editor.base::ai-status-piece-text (second pieces))
                     "后台 1"))))
(check "AI 顶栏：零计数不画右侧"
       (null (eikonal.editor.base::ai-status-right-pieces
              '(:subagents 0 :jobs 0))))

(report-audit :label "AI 顶栏")
(if (zerop *failures*)
    (progn (format t "~&@@@ AI-STATUS-BAR-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ AI-STATUS-BAR-FAILED~%") (uiop:quit 1)))
