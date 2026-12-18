;;; Appendix numbering: the first `:appendix t` heading switches top-level
;;; numbers to letters and deeper levels to A.1/A.2, without touching the
;;; ordinary section sequence before it.
(in-package #:eikonal.typesetting.tests)

(in-suite :typesetting)

(defun numbering-test-heading (text level &key appendix)
  (eikonal.document:make-block
   :heading
   (list (eikonal.document:make-text-run text))
   :attributes (append (list :level level)
                       (when appendix (list :appendix t)))))

(defun numbering-test-number (numbering node)
  (gethash node (document-numbering-headings numbering)))

(test appendix-switches-heading-numbers-to-letters
  (let* ((nodes (list (numbering-test-heading "One" 1)
                      (numbering-test-heading "One.One" 2)
                      (numbering-test-heading "One.Two" 2)
                      (numbering-test-heading "Two" 1)
                      (numbering-test-heading "Appendix A" 1 :appendix t)
                      (numbering-test-heading "Appendix A.One" 2)
                      (numbering-test-heading "Appendix A.Two" 2)
                      (numbering-test-heading "Appendix B" 1)
                      (numbering-test-heading "Appendix B.One" 2)))
         (document (eikonal.document:make-simple-document :nodes nodes))
         (numbering (document-numbering document)))
    (is (equal '("1" "1.1" "1.2" "2" "A" "A.1" "A.2" "B" "B.1")
               (mapcar (lambda (node)
                         (numbering-test-number numbering node))
                       nodes)))))

(test appendix-letter-sequence-continues-past-z
  (let* ((nodes (loop for index from 1 to 27
                      collect (numbering-test-heading
                               (format nil "Appendix ~d" index) 1
                               :appendix (eql index 1))))
         (document (eikonal.document:make-simple-document :nodes nodes))
         (numbering (document-numbering document)))
    (is (equal "A" (numbering-test-number numbering (first nodes))))
    (is (equal "Z" (numbering-test-number numbering (nth 25 nodes))))
    (is (equal "AA" (numbering-test-number numbering (nth 26 nodes))))))

(test appendix-later-markers-do-not-restart
  (let* ((nodes (list (numbering-test-heading "Appendix A" 1 :appendix t)
                      (numbering-test-heading "Appendix B" 1 :appendix t)))
         (document (eikonal.document:make-simple-document :nodes nodes))
         (numbering (document-numbering document)))
    (is (equal '("A" "B")
               (mapcar (lambda (node)
                         (numbering-test-number numbering node))
                       nodes)))))
