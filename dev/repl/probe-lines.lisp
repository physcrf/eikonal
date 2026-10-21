;;; 取证：每行的文本、顶边、高度，以及光标在哪一行。
(cl:in-package #:cl-user)

(defun lines-geometry (&optional frame)
  (let ((frame (or frame *frame*)))
    (on-frame-result
     (lambda ()
       (let* ((pane (find-text-pane frame))
              (view (eikonal.clim:stream-default-view pane))
              (v (eikonal.editor.base:eikonal.view view))
              (site (eikonal.base:site v))
              (cursor (eikonal.text.editing:point site))
              (buffer (eikonal.base:buffer (eikonal.base:analyzer v))))
         (list
          :cursor (list (eikonal.cluffer:line-number cursor)
                        (eikonal.cluffer:cursor-position cursor))
          :lines
          (loop for n from 0 below (eikonal.cluffer:line-count buffer)
                for line = (eikonal.cluffer:find-line buffer n)
                collect (list :n n
                              :top (round (eikonal.editor.base:view-line-top
                                           view n))
                              :h (round (eikonal.editor.base:view-line-height
                                         view n))
                              :text (subseq (with-output-to-string (s)
                                              (loop for item across
                                                    (eikonal.cluffer:items line)
                                                    do (format s "~a" item)))
                                            0
                                            (min 24 (eikonal.cluffer:item-count
                                                     line))))))))
     frame)))

(format t "~&@@@ 几何 ~s~%" (lines-geometry))
