(load "add.lisp")
(if (= (add 2 3) 5)
    (format t "PASS~%")
    (progn
      (format t "FAIL: (add 2 3) = ~s~%" (add 2 3))
      (sb-ext:exit :code 1)))
