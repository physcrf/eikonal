;;; check-expval-star-delimiter.lisp --- expval* 的尖括号：定界符字形、尺寸固定。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-expval-star-delimiter.lisp
;;;
;;; 用户 2026-12-16：「感觉 expval* 的两边方括号离里面内容间隔大了一点，另外尖括号高度矮了一点」。
;;;
;;; 契约：expval* 的 ⟨ ⟩ 用定界符小字形（\langle/\rangle）：高+深 10pt（655360）、
;;; 横向占位 3.89pt（254863）左右，而不是正文字符的 6.94pt 高、5pt 宽；括号尺寸
;;; 不随内容长高（内容里有分式时仍固定），非星号 expval 仍自适应。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.math" :silent t)
  (ql:quickload "eikonal.math.quantum" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name (and (not ok) detail))
  (finish-output)
  ok)

(defun ts (name) (symbol-function (intern name '#:eikonal.math.typesetting)))

(defun formula-box-of (expr)
  (eikonal.math:formula-box (eikonal.math:make-math-formula expr)))

(defun children (box)
  (loop for c = (funcall (ts "N-LIST") box)
          then (funcall (ts "N-LINK") c)
        while c collect c))

(defun extent (box)
  (+ (funcall (ts "N-HEIGHT") box) (funcall (ts "N-DEPTH") box)))

(defun width (box) (funcall (ts "N-WIDTH") box))

(defun report-box (label expr)
  (let* ((box (formula-box-of expr))
         (kids (children box))
         (left (first kids))
         (right (car (last kids))))
    (format t "~&@@@ ~a：总 w=~d 高+深=~d 左括号 w=~d 高+深=~d 右括号 w=~d 高+深=~d~%"
            label (width box) (extent box)
            (width left) (extent left)
            (width right) (extent right))
    (finish-output)
    (list box left right)))

(let* ((simple (report-box "expval*(x)"
                        (eikonal.math.quantum:expval* (eikonal.math:var "x"))))
       (box (first simple)) (left (second simple)) (right (third simple)))
  (check "expval* 尖括号高+深 = 10pt（655360），不再矮到 6.94pt"
         (>= (extent box) 600000)
         (format nil "高+深=~d" (extent box)))
  (check "左尖括号用定界符字形：高+深 ≥ 10pt"
         (and (>= (extent left) 600000) (= (extent left) (extent right)))
         (format nil "左=~d 右=~d" (extent left) (extent right)))
  (check "尖括号横向占位 3.89pt 左右（< 280000），不再空到 5pt"
         (and (<= (width left) 280000) (<= (width right) 280000))
         (format nil "左 w=~d 右 w=~d" (width left) (width right))))

(let* ((with-state (report-box "expval*(x, psi)"
                            (eikonal.math.quantum:expval* (eikonal.math:var "x")
                                                          (eikonal.math:var "psi"))))
       (box (first with-state)))
  (check "带 state 的三段式（⟨psi|x|psi⟩）也用定尺寸定界符"
         (>= (extent box) 600000)
         (format nil "高+深=~d" (extent box))))

(let* ((table (report-box "expval*(a/b)"
                       (eikonal.math.quantum:expval* (eikonal.math:frac
                                                      (eikonal.math:var "a")
                                                      (eikonal.math:var "b")))))
       (box (first table)) (left (second table)) (kids (children box)))
  (check "内容含分式时尖括号高度不跟着长高（固定尺寸）"
         (and (<= (extent left) 680000) (> (extent (second kids)) (extent left)))
         (format nil "左括号=~d 内容=~d" (extent left) (extent (second kids))))
  (check "含分式时公式总高度仍由内容决定"
         (> (extent box) (extent left))
         (format nil "总=~d 括号=~d" (extent box) (extent left))))

(let* ((adaptive (report-box "expval(a/b)（非星号）"
                          (eikonal.math.quantum:expval (eikonal.math:frac
                                                        (eikonal.math:var "a")
                                                        (eikonal.math:var "b")))))
       (left (second adaptive)))
  (check "非星号 expval 仍按内容长高（自适应定界符）"
         (> (extent left) 680000)
         (format nil "左括号=~d" (extent left))))

(format t "~&@@@ EXPVAL-STAR-DELIMITER：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ EXPVAL-STAR-DELIMITER-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ EXPVAL-STAR-DELIMITER-FAILED~%") (uiop:quit 1)))
