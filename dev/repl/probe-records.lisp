(on-frame-result
 (lambda ()
   (let* ((pane (find-text-pane))
          (view (clim:stream-default-view pane))
          (climacs-view (second-climacs-clim-base:climacs-view view))
          (buffer (second-climacs-base:buffer
                   (second-climacs-base:analyzer climacs-view)))
          (history (second-climacs-clim-base:output-history view)))
     (list :buffer-lines (cluffer:line-count buffer)
           :history-type (type-of history)
           :records (and (typep history 'clim:output-record)
                         (length (clim:output-record-children history)))
           :stream (type-of (second-climacs-clim-base:view-stream view))))))
