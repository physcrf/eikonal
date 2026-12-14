;;; 审计 17：标点字形 —— cmmi 的槽位号不是 ASCII 码位。
;;;
;;;   sbcl --non-interactive --load check-math-punctuation.lisp
;;;
;;; 这里盯的是一个具体事故（2026-11-27）：行间公式末尾的逗号显示成了分号、句点
;;; 显示成了冒号。原因是 FORMULA-DRAW 的 *GLYPH-UNICODE* 把 cmmi 的每个槽位都
;;; 映射成「槽位号 = 码位」，而 cmmi 的 58/59 是句点/逗号（不是 ASCII 的冒号/分号）。
;;; 于是检查两件事：
;;;   * 真正画出来的码位：cmmi 58→46（.）、59→44（,）、60..63 是 < / > *；
;;;     cmr 的标点仍然按 ASCII（44 是逗号、59 是分号）；
;;;   * 盒的宽深：逗号/分号都有下伸、句点没有，用来挡住「把逗号画成点」这类错。
(cl:in-package #:cl-user)

(defparameter *tests-directory*
  (uiop:pathname-directory-pathname *load-truename*))
(defparameter *root*
  (uiop:pathname-parent-directory-pathname *tests-directory*))

(load (merge-pathnames "load-system.lisp" *tests-directory*))
(asdf:load-asd (merge-pathnames "eikonal.math.asd" *root*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (asdf:load-system "eikonal.math"))

;;; ---------------------------------------------------------------------------
;;; 从公式盒里取出那个字符节点的 (font . code) 与真正要画的码位
;;; ---------------------------------------------------------------------------

(defun box-char-nodes (box)
  "BOX 里所有的字符节点（:TYPE :CHAR），按绘制顺序。

节点的字符藏在哪个槽里不一定是 LIST：PUNCT 的字符在 NUCLEUS 里的 MCHAR 中，
所以这里把节点的**所有**槽都走一遍，而不是只认 LIST。"
  (let ((found '()))
    (labels ((walk (x)
               (cond
                 ((typep x 'eikonal.math.typesetting:node)
                  (when (eq (slot-value x 'eikonal.math.typesetting::type) :char)
                    (push x found))
                  (dolist (slot (mapcar #'closer-mop:slot-definition-name
                                        (closer-mop:class-slots
                                         (class-of x))))
                    (let ((value (slot-value x slot)))
                      (when (or (consp value)
                                (typep value 'eikonal.math.typesetting:node))
                        (walk value)))))
                 ((consp x) (walk (car x)) (walk (cdr x))))))
      (walk box))
    (nreverse found)))

(defun drawn-codepoint (character)
  "把只含 CHARACTER 的公式排出来，返回它真正画出的码位。"
  (let* ((formula (eikonal.math:make-math-formula
                   (eikonal.math:seq character) :style :display))
         (nodes (box-char-nodes (eikonal.math:formula-box formula))))
    (unless nodes (return-from drawn-codepoint nil))
    (let ((node (first nodes)))
      (eikonal.math::glyph-unicode
       (slot-value node 'eikonal.math.typesetting::font)
       (slot-value node 'eikonal.math.typesetting::character)))))

(defun box-of (character)
  (eikonal.math:make-math-formula (eikonal.math:seq character) :style :display))

(check "cmmi 的逗号槽（59）画成 U+002C，不是 ASCII 59 的分号"
       (= 44 (drawn-codepoint #\,))
       (format nil "画成 ~a" (drawn-codepoint #\,)))

(check "cmmi 的句点槽（58）画成 U+002E，不是 ASCII 58 的冒号"
       (= 46 (drawn-codepoint #\.))
       (format nil "画成 ~a" (drawn-codepoint #\.)))

(check "cmr 的标点仍按 ASCII：44 是逗号、59 是分号"
       (and (= 44 (drawn-codepoint #\,))
            (= 59 (drawn-codepoint #\;))
            (= 58 (drawn-codepoint #\:))
            (= 46 (drawn-codepoint #\.))))

(check "cmmi 60..62 是 < / >；63 被符号表的 \star（U+22C6）接管"
       (let ((table (symbol-value (find-symbol "*GLYPH-UNICODE*" "EIKONAL.MATH"))))
         (equal (mapcar (lambda (code) (gethash (cons "cmmi" code) table))
                        '(60 61 62 63))
                '(#x003C #x002F #x003E #x22C6))))

(check "逗号与分号都有下伸，句点与冒点没有"
       (let ((comma (eikonal.math:formula-box (box-of #\,)))
             (semicolon (eikonal.math:formula-box (box-of #\;)))
             (period (eikonal.math:formula-box (box-of #\.)))
             (colon (eikonal.math:formula-box (box-of #\:))))
         (flet ((depth (box) (slot-value box 'eikonal.math.typesetting::depth))
                (height (box) (slot-value box 'eikonal.math.typesetting::height)))
           (and (plusp (depth comma)) (plusp (depth semicolon))
                (zerop (depth period)) (zerop (depth colon))
                ;; 分号/冒号比逗号/句点高：上面那一点。
                (> (height semicolon) (height comma))
                (> (height colon) (height period))))))

(check "行间公式末尾的逗号仍然是逗号（整体序列的最后一个字符节点）"
       (let* ((formula (eikonal.math:make-math-formula
                        (eikonal.math:seq (eikonal.math:var "x") #\,)
                        :style :display))
              (nodes (box-char-nodes (eikonal.math:formula-box formula)))
              (last-node (car (last nodes))))
         (and last-node
              (= 44 (eikonal.math::glyph-unicode
                     (slot-value last-node 'eikonal.math.typesetting::font)
                     (slot-value last-node 'eikonal.math.typesetting::character))))))

(format t "~&@@@ 通过 ~a，失败数 = ~a~%@@@ DONE~%" (- *checks* *failures*) *failures*)
(finish-output)
