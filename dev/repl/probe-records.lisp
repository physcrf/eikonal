(on-frame-result
 (lambda ()
   (let* ((pane (find-text-pane))
          (view (eikonal.clim:stream-default-view pane))
          (climacs-view (eikonal.clim.base:climacs-view view))
          (buffer (eikonal.base:buffer
                   (eikonal.base:analyzer climacs-view)))
          (history (eikonal.clim.base:output-history view)))
     (list :buffer-lines (eikonal.cluffer:line-count buffer)
           :history-type (type-of history)
           :records (and (typep history 'eikonal.clim:output-record)
                         (length (eikonal.clim:output-record-children history)))
           :stream (type-of (eikonal.clim.base:view-stream view))))))
