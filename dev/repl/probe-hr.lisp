(format t "~&@@@ 本文件的方法 = ~s~%"
        (ignore-errors
          (find-method #'clim:handle-repaint '(:after)
                       (list (find-class 'second-climacs-clim-base:text-pane)) nil)))
(format t "~&@@@ 针对 text-pane 的所有方法 = ~s~%"
        (loop for m in (sb-mop:generic-function-methods #'clim:handle-repaint)
              for specs = (sb-mop:method-specializers m)
              when (some (lambda (s) (and (typep s 'class)
                                          (subtypep 'second-climacs-clim-base:text-pane
                                                    (class-name s))))
                         specs)
                collect (cons (sb-mop:method-qualifiers m)
                              (mapcar (lambda (s) (if (typep s 'class) (class-name s) s))
                                      specs))))
