(format t "~&@@@ frame 状态 = ~a~%" (eikonal.clim:frame-state *frame*))
(format t "~&@@@ 最终快照 = ~s~%"
        (on-frame-result
         (lambda ()
           (snapshot-frame #p"/home/crf/.quicklisp/local-projects/eikonal/dev/rich-text-demo.ppm"))))
