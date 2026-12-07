;;; Pure-layer assertions for EIKONAL.PROJECT.
;;;
;;; No editor, no CLIM: the parser takes strings, the path/layer helpers take
;;; names.  The last group is a small integration smoke test against this
;;; checkout (transaction.lisp is the fixture the task named).  Run with
;;;   asdf:test-system "eikonal.project"   or   make project-test
(cl:defpackage #:eikonal.project.tests
  (:use #:common-lisp #:fiveam)
  (:export #:run-project-tests))

(in-package #:eikonal.project.tests)

(def-suite :project
  :description "eikonal.project：路径/层/文件头/defpackage/定义/快照")

(in-suite :project)

(defun run-project-tests ()
  (let ((results (5am:run :project)))
    (5am:explain! results)
    (5am:results-status results)))

(defun parse (text &optional file-name)
  (eikonal.project::%parse-source text :file-name file-name))

(defun lines (&rest lines)
  "Join LINES with newlines; keeps format-string line numbers unambiguous."
  (format nil "~{~a~%~}" lines))

(defun definition (text name)
  (find name (getf (parse text) :definitions)
        :key (lambda (row) (getf row :name))
        :test #'string=))

;;; ---------------------------------------------------------------------------
;;; Paths, layers, names
;;; ---------------------------------------------------------------------------

(test path-normalization
  (let ((root #P"/tmp/project-root/"))
    (is (equal "code/base/x.lisp"
               (eikonal.project::project-relative-path "code/base/x.lisp"
                                                       :root root)))
    (is (equal "code/base/x.lisp"
               (eikonal.project::project-relative-path
                #P"/tmp/project-root/code/base/x.lisp" :root root)))
    (is (null (eikonal.project::project-relative-path
               #P"/tmp/other/x.lisp" :root root)))))

(test layer-table
  (is (equal "条件"
             (eikonal.project::project-layer-for-path "code/conditions/x.lisp")))
  (is (equal "存储与编辑协议"
             (eikonal.project::project-layer-for-path
              "code/buffer/storage/x.lisp")))
  (is (equal "工具"
             (eikonal.project::project-layer-for-path "code/project/x.lisp")))
  (is (eq :external
          (eikonal.project::project-layer-for-path "esclados/frame/x.lisp")))
  (is (equal "其他"
             (eikonal.project::project-layer-for-path "elsewhere/x.lisp"))))

(test system-and-package-names
  (is (equal "eikonal.base"
             (eikonal.project::project-system-key "EIKONAL.BASE")))
  (is (equal "eikonal.base"
             (eikonal.project::project-system-key 'eikonal.base)))
  (is (equal "FOO" (eikonal.project::project-symbol-name "#:foo")))
  (is (equal "DEFUN" (eikonal.project::project-symbol-name "cl:defun")))
  (is (equal "USE" (eikonal.project::project-keyword-name ":use"))))

(test dependency-designators
  (is (equal "eikonal.document"
             (eikonal.project::project-dependency-name "eikonal.document")))
  (is (equal "eikonal.document"
             (eikonal.project::project-dependency-name 'eikonal.document)))
  (is (equal "eikonal.document"
             (eikonal.project::project-dependency-name
              '(:version "eikonal.document" "1.0"))))
  (is (equal "eikonal.document"
             (eikonal.project::project-dependency-name
              '(:feature :sbcl "eikonal.document"))))
  (is (null (eikonal.project::project-dependency-name '(:require "sb-posix")))))

;;; ---------------------------------------------------------------------------
;;; File head and DEFPACKAGE
;;; ---------------------------------------------------------------------------

(test purpose-from-header
  (is (equal "Document transactions: the unit of change."
             (getf (parse (lines ";;; Document transactions: the unit of change."
                                ";;; more"
                                "(in-package #:x)"))
                   :purpose)))
  (is (equal "Purpose" (getf (parse (lines "" ";;; Purpose")) :purpose)))
  (is (null (getf (parse (lines "(in-package #:x)" ";;; Late")) :purpose))))

(test purpose-strips-filename-prefix
  (is (equal "host runtime queries"
             (getf (parse (format nil ";;; platform-runtime.lisp --- host runtime queries~%")
                          "platform-runtime.lisp")
                   :purpose)))
  (is (equal "runtime queries"
             (getf (parse (format nil ";;; platform-runtime.lisp -- runtime queries~%")
                          "platform-runtime.lisp")
                   :purpose))))

(test defpackage-clauses
  (let ((parsed
          (parse
           (format nil "(cl:defpackage #:demo~%~
  (:use #:common-lisp)~%~
  (:import-from #:eikonal.document #:node #:position)~%~
  (:import-from #:eikonal.base #:buffer)~%~
  (:export #:run #:stop #:again))~%"))))
    (is (equal '("DEMO") (getf parsed :packages)))
    (is (equal '("EIKONAL.BASE" "EIKONAL.DOCUMENT") (getf parsed :imports)))
    (is (= 3 (getf parsed :exports)))
    (is (= 1 (getf parsed :package-line)))))

(test defpackage-inside-source
  (let ((parsed
          (parse
           (lines ";;; Demo."
                  ""
                  "(cl:in-package #:demo)"
                  "(cl:defpackage #:demo.extra"
                  "  (:use #:common-lisp)"
                  "  (:import-from #:eikonal.conditions #:eikonal.error))"
                  ""
                  "(defun demo () 1)"))))
    (is (equal '("DEMO.EXTRA") (getf parsed :packages)))
    (is (equal '("EIKONAL.CONDITIONS") (getf parsed :imports)))
    (is (= 4 (getf parsed :package-line)))))

;;; ---------------------------------------------------------------------------
;;; Definitions and the character scanner
;;; ---------------------------------------------------------------------------

(test definition-kinds-and-lines
  (let* ((text (lines ";;; Demo."
                      "(defun one (x) x)"
                      "(defmacro two (x) `(one ,x))"
                      "(defgeneric three (x))"
                      "(defmethod three ((x string)) x)"
                      "(defclass four () ())"
                      "(define-user-command (five :name \"Five\") () 5)"))
         (definitions (getf (parse text) :definitions)))
    (is (= 6 (length definitions)))
    (is (eq :function (getf (definition text "ONE") :kind)))
    (is (eq :macro (getf (definition text "TWO") :kind)))
    (is (eq :generic (getf (definition text "THREE") :kind)))
    (is (eq :class (getf (definition text "FOUR") :kind)))
    (is (eq :command (getf (definition text "FIVE") :kind)))
    (is (= 2 (getf (definition text "ONE") :line)))
    (is (equal "(x)" (getf (definition text "ONE") :signature)))
    (is (equal "(x)" (getf (definition text "TWO") :signature)))
    (is (null (getf (definition text "FOUR") :signature)))))

(test defmethod-qualifier-and-specializers
  (let* ((text (format nil "(defmethod three :around ((x string)) x)~%"))
         (row (definition text "THREE")))
    (is (eq :method (getf row :kind)))
    (is (equal "((x string))" (getf row :signature)))))

(test scanner-skips-strings-comments-and-char-literals
  ;; Every unbalanced paren below is inside a string, a line/block comment or
  ;; a character literal; the parser must still close at the defun.
  (let* ((text (lines ";;; Demo."
                      "(defun safe ()"
                      "  ;; ) not a close"
                      "  #| ( also not an open |#"
                      "  (list \"(\" #\\) \")\" '|a (b|))"
                      "(defun after () 2)"))
         (definitions (getf (parse text) :definitions)))
    (is (= 2 (length definitions)))
    (is (equal '("SAFE" "AFTER")
               (mapcar (lambda (row) (getf row :name)) definitions)))
    (is (= 6 (getf (definition text "AFTER") :line)))))

(test escaped-symbol-definition-name
  (let ((row (definition (format nil "(defun |weird name| () 1)~%") "WEIRD NAME")))
    (is (not (null row)))
    (is (equal "()" (getf row :signature)))))

(test line-count
  (is (= 3 (eikonal.project::%line-count (format nil "a~%b~%c~%"))))
  (is (= 3 (eikonal.project::%line-count (format nil "a~%b~%c"))))
  (is (= 0 (eikonal.project::%line-count ""))))

;;; ---------------------------------------------------------------------------
;;; Bounded results and search
;;; ---------------------------------------------------------------------------

(test bounded-results
  (multiple-value-bind (kept total truncated)
      (eikonal.project::project-take '(1 2 3 4 5) 2)
    (is (equal '(1 2) kept))
    (is (= 5 total))
    (is (not (null truncated))))
  (multiple-value-bind (kept total truncated)
      (eikonal.project::project-take '(1 2) 10)
    (is (equal '(1 2) kept))
    (is (= 2 total))
    (is (not truncated)))
  (multiple-value-bind (kept total truncated)
      (eikonal.project::project-take '(1 2 3) nil)
    (is (equal '(1 2 3) kept))
    (is (= 3 total))
    (is (not truncated))))

(test wildcard-search
  (is (eikonal.project::%wildcard-match-p "with-*transaction" "WITH-DOCUMENT-TRANSACTION"))
  (is (eikonal.project::%wildcard-match-p "code/document/*.lisp" "code/document/transaction.lisp"))
  (is (eikonal.project::%wildcard-match-p "transaction" "code/document/transaction.lisp"))
  (is (not (eikonal.project::%wildcard-match-p "with-*buffer" "WITH-DOCUMENT-TRANSACTION"))))

;;; ---------------------------------------------------------------------------
;;; Integration smoke tests against this checkout
;;; ---------------------------------------------------------------------------

(test transaction-fixture
  ;; 行数/行号从源文件现算，不再手抄 473/449：文件一改，手抄值就变成漂移。
  (let* ((path "code/document/transaction.lisp")
         (source (uiop:read-file-lines
                  (merge-pathnames path (eikonal.project:project-root))))
         (expected-lines (length source))
         (expected-macro-line
           (loop for line in source
                 for number from 1
                 when (search "(defmacro with-document-transaction" line)
                   return number))
         (row (eikonal.project:project-file path)))
    (is (equal "eikonal.document" (getf row :system)))
    (is (equal "document" (getf row :layer)))
    (is (= expected-lines (getf row :lines)))
    (is (search "Document transactions" (getf row :purpose)))
    (let ((macro (eikonal.project:project-find-definition
                  "with-document-transaction")))
      (is (eq :macro (getf macro :kind)))
      (is (equal path (getf macro :path)))
      (is (= expected-macro-line (getf macro :line)))
      (is (search "document" (getf macro :signature))))))

(test project-check-clean
  (let ((rows (eikonal.project:project-check)))
    (is (getf rows :ok-p))
    (is (null (getf rows :undeclared-imports)))
    (is (null (getf rows :missing-header)))))

(test system-enumeration
  (let ((systems (eikonal.project:project-systems :limit 100)))
    (is (>= (getf systems :total) 33))
    (is (not (getf systems :truncated)))
    (is (find "eikonal.project"
              (getf systems :systems) :key (lambda (row) (getf row :name))
              :test #'string=))
    (is (null (find-if (lambda (row) (getf row :external-p))
                       (getf systems :systems))))))

(test snapshot-shape-and-determinism
  (let ((first (eikonal.project:project-snapshot))
        (second (eikonal.project:project-snapshot)))
    (is (= 1 (getf first :format)))
    (is (equal (getf first :systems) (getf second :systems)))
    (is (equal (getf first :files) (getf second :files)))
    (is (null (getf first :signature)))
    (is (null (getf (first (getf first :files)) :definitions)))))
