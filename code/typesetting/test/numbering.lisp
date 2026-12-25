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

(test numbering-cache-reuses-across-text-edit
  "A top-level text-run edit keeps the structure epoch and reuses the numbering object."
  (let* ((heading (numbering-test-heading "One" 1))
         (text (eikonal.document:make-text-run "abcd"))
         (document (eikonal.document:make-simple-document
                    :nodes (list heading text)))
         (metrics (make-fixed-metrics))
         (layout1 (typeset-document document metrics :width 400))
         (numbering1 (eikonal.typesetting::layout-numbering layout1))
         (epoch (eikonal.document:document-structure-epoch document)))
    (eikonal.document:document-replace
     document
     (eikonal.document:make-document-range
      (eikonal.document:make-document-position 1 1)
      (eikonal.document:make-document-position 1 2))
     (list (eikonal.document:make-text-run "X")))
    (is (= epoch (eikonal.document:document-structure-epoch document)))
    (let* ((layout2 (typeset-document document metrics :width 400))
           (numbering2 (eikonal.typesetting::layout-numbering layout2)))
      (is (not (eq layout1 layout2)) "the layout itself is rebuilt")
      (is (eq numbering1 numbering2))
      (is (equal "1" (numbering-test-number numbering2 heading))))))

(test numbering-cache-invalidates-on-heading-insert
  "Inserting a heading advances the structure epoch and renumbers following headings."
  (let* ((one (numbering-test-heading "One" 1))
         (two (numbering-test-heading "Two" 1))
         (document (eikonal.document:make-simple-document
                    :nodes (list one two)))
         (metrics (make-fixed-metrics))
         (layout1 (typeset-document document metrics :width 400))
         (numbering1 (eikonal.typesetting::layout-numbering layout1))
         (middle (numbering-test-heading "Middle" 1))
         (epoch (eikonal.document:document-structure-epoch document)))
    (eikonal.document:document-insert
     document (eikonal.document:make-document-position 1 0)
     (list middle))
    (is (> (eikonal.document:document-structure-epoch document) epoch))
    (let* ((layout2 (typeset-document document metrics :width 400))
           (numbering2 (eikonal.typesetting::layout-numbering layout2)))
      (is (not (eq numbering1 numbering2)))
      (is (equal "1" (numbering-test-number numbering2 one)))
      (is (equal "2" (numbering-test-number numbering2 middle)))
      (is (equal "3" (numbering-test-number numbering2 two))))))

(test numbering-cache-invalidates-on-heading-replace
  "Replacing a heading block (level change) invalidates the cached numbering."
  (let* ((one (numbering-test-heading "One" 1))
         (two (numbering-test-heading "Two" 2))
         (document (eikonal.document:make-simple-document
                    :nodes (list one two)))
         (metrics (make-fixed-metrics))
         (layout1 (typeset-document document metrics :width 400))
         (numbering1 (eikonal.typesetting::layout-numbering layout1)))
    (is (equal "1.1" (numbering-test-number numbering1 two)))
    (let ((new-two (numbering-test-heading "Two" 1)))
      (eikonal.document:document-replace
       document
       (eikonal.document:make-document-range
        (eikonal.document:make-document-position 1 0)
        (eikonal.document:make-document-position 2 0))
       (list new-two))
      (let* ((layout2 (typeset-document document metrics :width 400))
             (numbering2 (eikonal.typesetting::layout-numbering layout2)))
        (is (not (eq numbering1 numbering2)))
        (is (equal "2" (numbering-test-number numbering2 new-two)))))))

(test numbering-include-documents-are-not-cached
  "An include block can change its children without a top-level structure splice."
  (let* ((heading (numbering-test-heading "Included" 1))
         (include (eikonal.document:make-block :include (list heading)))
         (document (eikonal.document:make-simple-document
                    :nodes (list include)))
         (first (document-numbering document))
         (second (document-numbering document)))
    (is (eikonal.typesetting::document-numbering-includes-p first))
    (is (not (eq first second)))
    (is (equal "1" (numbering-test-number first heading)))))
