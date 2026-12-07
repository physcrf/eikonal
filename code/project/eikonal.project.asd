;;;; eikonal.project --- a live ASDF graph + file metadata query surface.
;;;;
;;;; The build graph stays ASDF's; this system only projects it on demand:
;;;; systems, component files, header purpose, home packages, imports and
;;;; top-level definition names+lines.  Queries return bounded plists, never
;;;; file bodies, so an agent can ask "where / whose / depends on / affects"
;;;; without reading the whole tree or a second index file.
;;;;
;;;; Loaded on demand by the editor's :PROJECT platform query and by
;;;; dev/tools/gen-project-index.lisp.  It is deliberately NOT a dependency of
;;;; eikonal.base / eikonal.editor: the core build must not pay for a dev tool.
(defsystem "eikonal.project"
  :version "0.1.0"
  :license "BSD"
  :description "ASDF 图与文件元数据的按需查询面（开发工具，不参与运行时分层）"
  :serial t
  :depends-on ("eikonal.conditions")
  :in-order-to ((test-op (test-op "eikonal.project/tests")))
  :components ((:file "packages")
               (:file "model")
               (:file "index")
               (:file "render")
               (:file "check")
               (:file "query")))

(defsystem "eikonal.project/tests"
  :version "0.1.0"
  :license "BSD"
  :description "eikonal.project 纯层断言：路径/层/解析/截断（不加载 editor）"
  :depends-on ("eikonal.project" "fiveam")
  :components ((:file "tests"))
  :perform (test-op (operation component)
             (declare (ignore operation component))
             (unless (uiop:symbol-call :eikonal.project.tests :run-project-tests)
               (error "project tests failed"))))
