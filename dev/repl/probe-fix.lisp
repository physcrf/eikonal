(format t "~&@@@ method = ~s~%"
        (ignore-errors
          (find-method #'clim:handle-repaint '(:after)
                       (list (find-class 'second-climacs-clim-base:text-pane)) nil)))
(format t "~&@@@ pane class = ~s~%" (on-frame-result (lambda () (class-name (class-of (find-text-pane))))))
(format t "~&@@@ 手动修 = ~s~%"
        (on-frame-result
         (lambda ()
           (let* ((pane (find-text-pane))
                  (history (clim:stream-output-history pane)))
             (second-climacs-clim-view-fundamental::forget-painted-state history)
             (clim:replay history pane)
             :replayed))))
(sleep 2)
(format t "~&@@@ 手动修后 = ~s~%"
        (on-frame-result
         (lambda ()
           (snapshot-frame #p"/home/crf/.quicklisp/local-projects/eikonal/dev/repro-manual.ppm"))))
