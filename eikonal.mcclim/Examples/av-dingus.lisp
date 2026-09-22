(defpackage "eikonal.clim.demo.dingus" (:nicknames "CLIM-DEMO.DINGUS")
  (:use "CLIM-LISP")
  (:export "DINGUS"))
(in-package "CLIM-DEMO.DINGUS")

;;; Dingus example originates in Genera documentation that was later
;;; incorporated in LW CLIM documentation here:
;;; https://www.lispworks.com/documentation/lw80/clim/clim-ch9-7.htm

(clim:define-application-frame dingus () 
  ((pathname :initform #p"foo") 
   (integer :initform 10) 
   (member :initform :one)) 
  (:geometry :width 400 :height 400)
  (:pointer-documentation t)
  (:panes 
   (avv :accept-values 
        :display-function '(clime:accept-values-pane-displayer 
                            :displayer display-avv)) 
   (display :application :display-function 'draw-display 
            :display-after-commands :no-clear))
  (:command-table (dingus :inherit-from (clime:accept-values-pane))))

(defmethod draw-display ((frame dingus) stream) 
  (with-slots (pathname integer member) frame 
    (fresh-line stream) 
    (clim:present pathname 'pathname :stream stream) 
    (write-string ", " stream) 
    (clim:present integer 'integer :stream stream) 
    (write-string ", " stream)
    (clim:present member '(member :one :two :three) 
                  :stream stream)
    (write-string "." stream)))

(defmethod display-avv ((frame dingus) stream) 
  (with-slots (pathname integer member) frame
    (fresh-line stream) 
    (setq pathname
          (clim:accept 'pathname :prompt "A pathname" 
                                 :default pathname :stream stream)) 
    (fresh-line stream) 
    (setq integer
          (clim:accept 'integer :prompt "An integer" 
                                :default integer :stream stream)) 
    (fresh-line stream) 
    (setq member 
          (clim:accept '(member :one :two :three) 
                       :prompt "One, Two, or Three" 
                       :default member :stream stream)) 
    (fresh-line stream) 
    (clim:accept-values-command-button 
        (stream :documentation "You wolf" :resynchronize t)
        "Wolf whistle"
      (format *debug-io* "Woof~%"))))

(defun run-dingus () 
  (let ((dingus (clim:make-application-frame 'dingus :width 400 :height 400))) 
    (clim:run-frame-top-level dingus)))

;; (run-dingus)


