(format t "~&@@@ 状态 = ~a~%" (eikonal.clim:frame-state *frame*))
(format t "~&@@@ 快照 = ~a~%"
        (on-frame-result
         (lambda ()
           (snapshot-frame #p"/home/crf/.quicklisp/local-projects/eikonal/dev/rich-text-demo.ppm"))))
