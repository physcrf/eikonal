;; dev/audits/groups.sexp --- 分组审计的成员表（Cut 3b）
;;
;; `dev/check-all.sh --grouped` 用 dev/grouped-audits.lisp 在一个镜像里顺序跑
;; 组内审计：一次 bootstrap + quickload，而不是每个审计一次。
;;
;; 进组条件（人工策展，不自动推断）：
;;   1. 审计只依赖同一个基座系统（这里是 eikonal.document / eikonal.editor），
;;      且**不**断言「某个系统没有被加载」；
;;   2. 审计不要求 SDL/CLIM 窗口或特殊环境变量（带窗口的 teardown 崩溃会带走整组）；
;;   3. 组成员在同一个镜像里连续跑过一遍、逐项数字与单独跑一致。
;;
;; 2026-11-10 复核：成员里有 2 个脚本已在 DS1 P4 删除，已摘掉；现在 14 个。

(:format 1
 :updated "2026-11-10"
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
    "check-document-eik.lisp"
    "check-document-paths.lisp"
    "check-document-transaction.lisp"
    "check-document-properties.lisp"
    "check-document-unification.lisp"
    "check-tree-editing.lisp"
    "check-block-edit-fuzz.lisp"
    "check-tree-annotations.lisp"))))
