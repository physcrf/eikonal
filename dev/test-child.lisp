;;; test-child.lisp --- one-shot FiveAM runner for RUN-TEST.
;;;
;;; The parent writes EIKONAL_TEST_REQUEST and waits for EIKONAL_TEST_RESPONSE.
;;; FiveAM is loaded only after the requested system; the script uses
;;; FIND-SYMBOL for FiveAM internals so reading the file never needs the package.
(cl:in-package #:cl-user)

(defun env (name)
  (let ((value (sb-ext:posix-getenv name)))
    (and value (plusp (length value)) value)))

(defun read-request (path)
  (with-open-file (in path :direction :input :external-format :utf-8)
    (let ((*read-eval* nil))
      (read in nil nil))))

(defun write-response (path plist)
  (when path
    (with-open-file (out path :direction :output :if-exists :supersede
                              :external-format :utf-8)
      (let ((*print-circle* t) (*print-readably* t) (*print-pretty* nil))
        (write plist :stream out)
        (terpri out)))))

(defun condition-plist (condition)
  (list :class (string-downcase
                (symbol-name (class-name (class-of condition))))
        :message (princ-to-string condition)
        :code "TEST_RUNNER_ERROR"))

(defun fiveam-slot (name)
  (find-symbol name :fiveam))

(defun result-test-name (result)
  (let ((case (ignore-errors
                (slot-value result (fiveam-slot "TEST-CASE")))))
    (if case
        (let ((name (ignore-errors
                      (slot-value case (fiveam-slot "NAME")))))
          (if name (string-downcase (symbol-name name)) "unknown"))
        "unknown")))

(defun result-passed-p (result)
  (let ((class (fiveam-slot "TEST-PASSED")))
    (and class (typep result class))))

(defun run-suite (system suite-name package-name)
  ;; A core already carries eikonal.editor and the source registry; only a
  ;; source launch needs the lean bootstrap.
  (unless (find-package '#:eikonal.editor.base)
    (load (merge-pathnames "child-bootstrap.lisp" *load-truename*)))
  (handler-bind ((warning #'muffle-warning))
    (ql:quickload system :silent t))
  (let* ((suite (and suite-name
                     (intern (string-upcase suite-name) :keyword))))
    (unless (and suite (fboundp (fiveam-slot "RUN")))
      (unless (null suite-name)
        (error "TEST_SUITE_NOT_FOUND: ~s" suite-name)))
    (let* ((suites
             (cond
               (suite (list suite))
               (t
                (let ((get-test (find-symbol "GET-TEST" :fiveam))
                      (suite-class (find-symbol "TEST-SUITE" :fiveam))
                      (package (or (and package-name (find-package package-name))
                                   *package*)))
                  (when (and get-test (fboundp get-test) suite-class)
                    (let ((found '()))
                      (dolist (scan (remove-duplicates
                                     (if package-name
                                         (list (find-package :keyword) package)
                                         (cons (find-package :keyword)
                                               (list-all-packages)))))
                        (do-symbols (symbol scan)
                          (when (eq (symbol-package symbol) scan)
                            (let ((test (ignore-errors
                                          (funcall (symbol-function get-test)
                                                   symbol))))
                              (when (and test (typep test suite-class))
                                (pushnew symbol found))))))
                      (nreverse found))))))))
      (unless suites
        (error "TEST_SUITE_NOT_FOUND: no suites in ~s" package-name))
      (let* ((start (get-internal-real-time))
             (results (loop for candidate in suites
                            append (funcall (symbol-function (fiveam-slot "RUN"))
                                            candidate)))
             (failures (remove-if #'result-passed-p results))
             (label (if suite
                        (string-downcase (symbol-name suite))
                        (format nil "auto:~d" (length suites)))))
        (list :system system
              :suite label
              :suites (mapcar (lambda (suite-name)
                                (string-downcase (symbol-name suite-name)))
                              suites)
              :status (if failures :failed :ok)
              :tests (length results)
              :failures (length failures)
              :failed-names (remove-duplicates
                             (mapcar #'result-test-name failures)
                             :test #'string=)
              ;; Only failures need their reason; a passing run stays small.
              :results (loop for result in failures
                             collect (list :name (result-test-name result)
                                           :reason (ignore-errors
                                                     (slot-value result
                                                                 (fiveam-slot "REASON")))))
              :duration-ms (round (* 1000 (/ (- (get-internal-real-time) start)
                                             internal-time-units-per-second))))))))

(let* ((request-path (env "EIKONAL_TEST_REQUEST"))
       (response-path (env "EIKONAL_TEST_RESPONSE")))
  (handler-case
      (let* ((request (and request-path (read-request request-path)))
             (system (getf request :system))
             (suite (getf request :suite))
             (package (getf request :package)))
        (write-response response-path
                        (run-suite system suite package)))
    (error (condition)
      (write-response
       response-path
       (list :status :failed
             :tests 0
             :failures 0
             :failed-names nil
             :results nil
             :duration-ms 0
             :condition (condition-plist condition))))))
(sb-ext:quit :unix-status 0)
