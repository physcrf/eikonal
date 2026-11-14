;; dev/audits/groups.sexp --- 分组审计的成员表（Cut 3b）
;;
;; `dev/check-all.sh --full` 默认按这张表分组：一个组一次 bootstrap + quickload，
;; 而不是每个审计一次。`--no-grouped` 退回一审计一进程。
;;
;; 进组条件（人工策展，不自动推断）：
;;   1. 审计只依赖同一个基座系统，且**不**断言「某个系统没有被加载」；
;;   2. 审计不要求 SDL/CLIM 窗口或特殊环境变量（带窗口的 teardown 崩溃会带走整组）；
;;   3. 组成员在同一个镜像里连续跑过一遍、逐项数字与单独跑一致。
;;
;; 2026-11-10：document-core 摘掉 DS1 P4 已删的 2 个成员（现 14 个）；新增
;; typesetting / chat-model / editor-core 三组，逐组用 --no-grouped 对拍过。

(:format 1
 :updated "2026-11-13"
 :groups
 ((:name "document-core"
   :reason "document/annotation/layout 主干；同一个 eikonal.document 基座"
   :audits
   ("check-document-model.lisp"
    "check-document-bypass.lisp"
    "check-annotation-authority.lisp"
    "check-layout-authority.lisp"
    "check-document-format-retire.lisp"
    "check-document-capabilities.lisp"
    "check-document-page.lisp"
    "check-document-paths.lisp"
    "check-document-transaction.lisp"
    "check-document-properties.lisp"
    "check-document-unification.lisp"
    "check-tree-editing.lisp"
    "check-block-edit-fuzz.lisp"
    "check-tree-annotations.lisp"))
  (:name "typesetting"
   :reason "盒/页/块与软换行；同一个 eikonal.typesetting 基座"
   :audits
   ("check-typesetting-parity.lisp"
    "check-typesetting-pages.lisp"
    "check-typesetting-blocks.lisp"
    "check-soft-wrap.lisp"))
  (:name "chat-model"
   :reason "聊天会话/日志/折叠/历史/摘要/渲染缓存；只依赖 eikonal.chat"
   :audits
   ("check-chat.lisp"
    "check-chat-log.lisp"
    "check-chat-fold.lisp"
    "check-chat-history.lisp"
    "check-chat-summary.lisp"
    "check-chat-render-cache.lisp"))
  (:name "eval-core"
   :reason "eval/命令/查询/文档覆盖的 headless 审计；只依赖 eikonal.editor"
   :audits
   ("check-eval-protocol.lisp"
    "check-command-argument-types.lisp"
    "check-query-errors.lisp"
    "check-revision-keys.lisp"
    "check-init-file.lisp"
    "check-foreign-objects.lisp"
    "check-document-editor.lisp"
    "check-document-bypass.lisp"
    "check-documentation-coverage.lisp"
    "check-info.lisp"))
  (:name "editor-core"
   :reason "编辑核心；eikonal.editor 基座（含 math/rich-text 的剪贴板与键表）"
   :audits
   ("check-text-mode.lisp"
    "check-undo.lisp"
    "check-session-undo.lisp"
    "check-file-io.lisp"
    "check-completion.lisp"
    "check-decoration-editing.lisp"
    "check-word-motion.lisp"
    "check-buffer-switch.lisp"
    "check-extended-command.lisp"
    "check-xref.lisp"
    "check-window-position.lisp"
    "check-ai-status-bar.lisp"
    "check-chat-reasoning.lisp"
    "check-keybindings.lisp"
    "check-kill-ring.lisp"
    ;; LM1：只依赖 eikonal.editor，headless；放进 editor-core 省一次 bootstrap。
    "check-lisp-mode.lisp"))))
