(load "src/calc.lisp")
(if (= (double 5) 10)
    (format t "PROBE-PASS~%")
    (progn
      (format t "PROBE-FAIL: (double 5) = ~s~%" (double 5))
      (sb-ext:exit :code 1)))
