;;; check-math-glyph-unicode-node.lisp --- 字形节点只存 Unicode 字符，命令名只是查表键。
;;;
;;; 设计（2026-12-27）：节点存 Unicode 字符 + 字体/字母表属性，符号名（alpha、varepsilon…）
;;; 不作为节点数据存在，只在补全、Tab 变体、LaTeX 导出时当查表键反查。这样「按一次
;;; Backspace 删成 varepsilo」这类名字层双轨问题从根上消失。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-math-glyph-unicode-node.lisp

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-case
    (handler-bind ((warning #'muffle-warning))
      (ql:quickload "eikonal.editor" :silent t)
      (ql:quickload "eikonal.math" :silent t))
  (error (e)
    (format t "~&@@@ ERROR-LOAD: ~a~%"
            (substitute #\Space #\Newline (princ-to-string e)))
    (uiop:quit 1)))

(in-package :eikonal.math)

(defvar *checks* 0)
(defvar *failures* 0)
(defvar *failed* nil)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok
    (incf *failures*)
    (push name *failed*))
  (format t "~&@@@ ~:[FAIL~;通过~] ~a~@[  ~a~]~%" ok name (and (not ok) detail))
  (finish-output)
  ok)

(defun slot-arg (value)
  (first (node-arguments value)))

(handler-case
    (progn
      ;; 1. 字母符号名收成字符：同一个字形只有一种节点。
      (check "var \"alpha\" 的节点参数是单字符 α"
             (equal (slot-arg (var "alpha")) (string #\α))
             (prin1-to-string (slot-arg (var "alpha"))))
      (check "var \"alpha\" 与 var #\\α 是同一个节点"
             (node-equal (var "alpha") (var #\α))
             (prin1-to-string (node-arguments (var "alpha"))))
      (check "大写 Gamma 也收成字符"
             (equal (slot-arg (var "Gamma")) (string (code-char #x0393)))
             (prin1-to-string (slot-arg (var "Gamma"))))
      (let ((expected (symbol-char "varepsilon")))
        (check "varepsilon 节点参数就是符号表那个码点的字符"
               (and expected
                    (equal (slot-arg (var "varepsilon")) (string expected)))
               (prin1-to-string (slot-arg (var "varepsilon"))))
        ;; 2. 页面形式就是那个字符，读回是同一种形状。
        (check "页面形式写那个字符，读回节点相等"
               (let ((node (var "varepsilon")))
                 (and (eql (node->form node) expected)
                      (node-equal node (var (node->form node)))))
               (prin1-to-string (node->form (var "varepsilon"))))
        ;; 3. LaTeX 导出照样有命令：默认 XeLaTeX 写字符，:ASCII 走命令表。
        (check "LaTeX 导出：默认写字符、:ASCII 写命令"
               (and (equal (node->latex (var "varepsilon")) (string expected))
                    (let ((command
                            (let ((*latex-symbol-style* :ascii))
                              (node->latex (var "varepsilon")))))
                      (and (stringp command) (> (length command) 1)
                           (char= (char command 0) #\\))))
               (prin1-to-string
                (list (node->latex (var "varepsilon"))
                      (let ((*latex-symbol-style* :ascii))
                        (node->latex (var "varepsilon")))))))
      ;; 4. Tab 装出的变体也是字符节点（安装侧与节点同一张表），名字视图仍给 VAREPSILON。
      (let* ((state (ensure-formula-edit-state (eikonal.editor.api:make-view-state)))
             (formula (make-math-formula
                       (seq (upright "d") #\t #\= (empty)))))
        (formula-editor-focus state formula (list 3))
        (formula-editor-type-character state #\e)
        (formula-editor-complete-variant state)
        (let ((value (formula-path-value (formula-node (formula-edit-state-formula state))
                                         (list 3))))
          (check "e + Tab 装出的变体是 Unicode 字符节点"
                 (and (typep value 'math-variable)
                      (let ((arg (slot-arg value)))
                        (and (stringp arg) (= 1 (length arg))
                             (> (char-code (char arg 0)) 127))))
                 (prin1-to-string (node-arguments value)))
          (check "旧符号视图仍按名字反查（VAREPSILON）"
                 (let ((symbol (variable-view-symbol value)))
                   (and symbol (string-equal (symbol-name symbol) "VAREPSILON")))
                 (prin1-to-string (variable-view-symbol value)))))
      ;; 5. ASCII 同形的直立字体名（mathd、mathD、mathcatalan）不是斜体变量：节点是 (uprt "d")。
      ;;    留在变量里页面会写成 #\d（丢直立）、LaTeX 会写成 \mathit{mathd}。
      (check "mathd 是 (uprt \"d\")，不折叠成斜体 #\\d"
             (let ((node (var "mathd")))
               (and (typep node 'math-upright)
                    (equal (slot-arg node) "d")
                    (equal (node->latex node) "\\mathrm{d}")
                    (equal (node->form node) '(eikonal.math::uprt "d"))))
             (prin1-to-string
              (list (type-of (var "mathd"))
                    (node->latex (var "mathd")))))
      ;; 6. Tab 环本身按字形走：d 的变体是 δ、∂、(uprt "d")，装进去的都是节点而不是名字。
      (let* ((state (ensure-formula-edit-state (eikonal.editor.api:make-view-state)))
             (formula (make-math-formula (seq (empty))))
             (seen '()))
        (formula-editor-focus state formula (list 0))
        (formula-editor-type-character state #\d)
        (loop repeat 6 do
          (formula-editor-complete-variant state)
          (let ((value (formula-path-value
                        (formula-node (formula-edit-state-formula state))
                        (list 0))))
            (push (list (type-of value) (node-arguments value)) seen)))
        (setf seen (nreverse seen))
        (check "d 的 Tab 环按字形安装（δ、∂、(uprt \"d\")）"
               (and (some (lambda (entry)
                            (and (eq (first entry) 'math-upright)
                                 (equal (second entry) '("d"))))
                          seen)
                    (some (lambda (entry)
                            (and (eq (first entry) 'math-variable)
                                 (equal (second entry) (list (string #\δ)))))
                          seen))
               (prin1-to-string seen)))
      ;; 7. 非字母字形同样只存字符：`infty' → ∞ 是 MATH-SYMBOL，跟页面写 #\\∞ 同一个节点；
      ;;    不在表里的标识符（`eff'）仍是多字符变量，可逐字符编辑。
      (check "非字母字形名落成单个字符符号节点"
             (and (eq (type-of (var "infty")) 'math-symbol)
                  (equal (node-arguments (var "infty"))
                         (list (string (symbol-char "infty"))))
                  (equal (node->form (var "infty"))
                         (node->form (ensure-formula-node (symbol-char "infty"))))
                  (eq (type-of (var "times")) 'math-symbol))
             (prin1-to-string (list (node->form (var "infty"))
                                    (node->form (var "times")))))
      ;; 8. LaTeX 导出也只看节点里的字符：ASCII 风格按码点反查命令，不看名字。
      (check "LaTeX ASCII 按码点反查命令"
             (flet ((ascii (node)
                      (let ((eikonal.math::*latex-symbol-style* :ascii))
                        (node->latex node))))
               (let ((ok (every (lambda (pair)
                                  (string= (funcall #'ascii (car pair)) (cdr pair)))
                                (list (cons (var "alpha") "\\alpha")
                                      (cons (var "partial") "\\partial")
                                      (cons (var "times") "\\times")
                                      (cons (var "infty") "\\infty")
                                      (cons (ensure-formula-node #\β) "\\beta")))))
                 ok))
             (prin1-to-string
              (mapcar (lambda (node)
                        (let ((eikonal.math::*latex-symbol-style* :ascii))
                          (node->latex node)))
                      (list (var "alpha") (var "partial") (var "times")
                            (var "infty") (ensure-formula-node #\β)))))
      (check "不在符号表里的名字仍是多字符变量"
             (let ((legacy (make-instance 'math-variable :arguments (list "infty"))))
               (and (eq (type-of (var "eff")) 'math-variable)
                    (equal (node-arguments (var "eff")) '("eff"))
                    (not (formula-named-symbol-leaf-p nil (var "eff")))
                    ;; 旧页面里写成名字的字形仍整颗删
                    (formula-named-symbol-leaf-p nil legacy)
                    (not (formula-named-symbol-leaf-p nil (var "infty")))))
             (prin1-to-string (list (node->form (var "eff"))
                                    (formula-named-symbol-leaf-p
                                     nil (make-instance 'math-variable
                                                        :arguments (list "infty"))))))
      (check "mathD 与 mathcatalan 同样直立"
             (and (typep (var "mathD") 'math-upright)
                  (equal (slot-arg (var "mathD")) "D")
                  (typep (var "mathcatalan") 'math-upright)
                  (equal (slot-arg (var "mathcatalan")) "C"))
             (prin1-to-string
              (list (node-arguments (var "mathD"))
                    (node-arguments (var "mathcatalan")))))
      ;; 9. 字体变体的节点与页面形式都是变体字符（#\ℝ），不是名字 "bbb-R"。
      (check "字体变体节点与页面形式都是变体字符"
             (let* ((node (mathbb #\R))
                    (expected (symbol-char "bbb-R")))
               (and expected
                    (equal (node-arguments node) (list (string expected)))
                    (eql (node->form node) expected)
                    (node-equal node (ensure-formula-node expected))))
             (prin1-to-string
              (list (node->form (mathbb #\R))
                    (node-arguments (mathbb #\R)))))
      ;; 10. 状态行提示也按字形说话：候选有码点时写「α alpha」，不只是 ASCII 名字。
      (let* ((state (ensure-formula-edit-state (eikonal.editor.api:make-view-state)))
             (formula (make-math-formula (seq (empty)))))
        (formula-editor-focus state formula (list 0))
        (formula-editor-type-character state #\a)
        (formula-editor-type-character state #\l)
        (let ((hint (formula-completion-hint state)))
          (check "补全提示按字形显示候选（α alpha）"
                 (and (stringp hint)
                      (search "α alpha" hint))
                 (prin1-to-string hint)))))
      ;; 11. 删掉前一格再输入字母：新字母另起一格，不吞掉后面的 t（用户 2026-12-27）。
      (let* ((state (ensure-formula-edit-state (eikonal.editor.api:make-view-state)))
             (formula (make-math-formula (seq (upright "d") #\t #\= #\δ #\t))))
        (formula-editor-focus state formula (list 0) 1)
        (formula-editor-delete-key state :backward)
        (let ((after-delete (ensure-formula-node
                             (formula-node (formula-edit-state-formula state)))))
          (formula-editor-type-character state #\d)
          (let ((after-type (ensure-formula-node
                             (formula-node (formula-edit-state-formula state)))))
            (formula-editor-complete-variant state)
            (let ((after-variant (ensure-formula-node
                                  (formula-node (formula-edit-state-formula state)))))
              (check "删格后输入字母保留下一格（删直立 d，输入 d + Tab → δ t）"
                     (and (equal (node->form after-delete)
                                 (node->form (ensure-formula-node
                                              (seq #\t #\= #\δ #\t))))
                          (equal (node->form after-type)
                                 (node->form (ensure-formula-node
                                              (seq #\d #\t #\= #\δ #\t))))
                          (equal (node->form after-variant)
                                 (node->form (ensure-formula-node
                                              (seq #\δ #\t #\= #\δ #\t)))))
                     (prin1-to-string
                      (list (node->form after-delete)
                            (node->form after-type)
                            (node->form after-variant))))))))
  (error (e)
    (incf *failures*)
    (push :error *failed*)
    (format t "~&@@@ ERROR: ~a~%"
            (substitute #\Space #\Newline (princ-to-string e)))))

(format t "~&@@@ MATH-GLYPH-UNICODE-NODE-~a checks=~d failures=~d~@[ failed=~s~]~%"
        (if (zerop *failures*) "OK" "FAILED") *checks* *failures* *failed*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
