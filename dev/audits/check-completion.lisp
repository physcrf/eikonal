;;; 审计 15：补全的纯逻辑（M1）。
;;;
;;; 这里验的是不开窗、不建 frame 的那一半：
;;;
;;;   * COMPLETION-PREFIX-MATCH-P / COMPLETION-COMMON-PREFIX / COMPLETION-RANK /
;;;     COMPLETION-SORT：前缀匹配、公共前缀、排序（含 CJK 按字符比）；
;;;   * COMPLETION-AT-POINT：provider 的选择（第一个给出合法 spec 的赢）、非法 spec
;;;     跳过、buffer-local 覆盖全局；
;;;   * COMPLETION-BUFFER-WORDS：当前缓冲区单词源（词中间把 END 扫到词尾）；
;;;   * REPLACE-COMPLETION-REGION：替换区间、光标落点、装饰移动、只读拒绝、撤销。
;;;
;;; 真窗口里按 C-M-i / 再按循环那一路在 DEV/REPL/CHECK-LIVE-COMPLETION.LISP。
;;;
;;;   sbcl --non-interactive --load check-completion.lisp
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.base" :silent t))

(defparameter *checks* 0)
(defparameter *failures* 0)

(defun check (label ok &optional detail)
  (incf *checks*)
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok label detail)
  (unless ok (incf *failures*)))

(defun line-text (buffer &optional (line-number 0))
  "BUFFER 第 LINE-NUMBER 行的正文；行里有非字符对象时原样返回那个 vector。"
  (let ((items (eikonal.cluffer:items
                (eikonal.cluffer:find-line buffer line-number))))
    (if (every #'characterp items)
        (coerce items 'string)
        items)))

(defun make-test-buffer (text &optional (point-column (length text)))
  "造一块只有一行 TEXT 的缓冲区，光标放到 POINT-COLUMN。"
  (let* ((buffer (eikonal.base:make-empty-standard-buffer))
         (point (eikonal.text.editing:point buffer)))
    (eikonal.text.editing:insert-items point text)
    (setf (eikonal.cluffer:cursor-position point) point-column)
    (values buffer point)))

;;; ---------------------------------------------------------------------------
;;; 1. 匹配
;;; ---------------------------------------------------------------------------

(check "前缀匹配：al 对 alpha" (eikonal.base:completion-prefix-match-p "al" "alpha"))
(check "前缀匹配：候选比输入短不算"
       (not (eikonal.base:completion-prefix-match-p "alphabet" "alpha")))
(check "大小写敏感：A 对 alpha 不算"
       (not (eikonal.base:completion-prefix-match-p "A" "alpha")))
(check "汉字按字符匹配：文 对 文档一"
       (eikonal.base:completion-prefix-match-p "文" "文档一"))
(check "空前缀匹配一切" (eikonal.base:completion-prefix-match-p "" "alpha"))

(check "公共前缀：alpha/alpine → alp"
       (string= (eikonal.base:completion-common-prefix '("alpha" "alpine")) "alp"))
(check "公共前缀：单候选就是它自己"
       (string= (eikonal.base:completion-common-prefix '("alpha")) "alpha"))
(check "公共前缀：空表是空串"
       (string= (eikonal.base:completion-common-prefix '()) ""))
(check "公共前缀：汉字不砍半个字"
       (string= (eikonal.base:completion-common-prefix '("文档一" "文档二")) "文档"))

(check "排序：完全相等排最前"
       (eql 0 (eikonal.base:completion-rank "alpha" "alpha")))
(check "排序：前缀档" (eql 1 (eikonal.base:completion-rank "al" "alpha")))
(check "排序：子串档" (eql 2 (eikonal.base:completion-rank "ph" "alpha")))

(let ((sorted (eikonal.base:completion-sort
               '("alpine" "alpha" "alphabet" "alpha" "beta") "al")))
  (check "排序去重：alpha 只留一份"
         (= 1 (count "alpha" sorted :test #'string=))
         (format nil "~s" sorted))
  (check "排序：完全相等（没有）时短的在前"
         (string= (first sorted) "alpha")
         (format nil "~s" sorted))
  (check "排序：不负责前缀过滤（过滤是 candidates 的事，这里 beta 仍在）"
         (member "beta" sorted :test #'string=)))

;;; 匹配风格（M4）

(check "风格 :prefix：al 对 alpha"
       (eikonal.base:completion-match-p "al" "alpha" '(:prefix)))
(check "风格 :substring：ph 对 alpha"
       (eikonal.base:completion-match-p "ph" "alpha" '(:substring)))
(check "风格 :flex：hl 对 hello"
       (eikonal.base:completion-match-p "hl" "hello" '(:flex)))
(check "风格 :flex：hle 对 hello 不算"
       (not (eikonal.base:completion-match-p "hle" "hello" '(:flex))))
(check "smart case：Al 对 alpha 不算（有大写就敏感）"
       (not (eikonal.base:completion-match-p "Al" "alpha" '(:prefix))))
(check "没大写时不敏感：al 对 Alpha 算"
       (eikonal.base:completion-match-p "al" "Alpha" '(:prefix)))
(check "多风格：任一命中"
       (eikonal.base:completion-match-p "ph" "alpha" '(:prefix :substring)))

;;; ---------------------------------------------------------------------------
;;; 2. 取候选
;;; ---------------------------------------------------------------------------

(let* ((spec (eikonal.base:make-completion-spec
              :start (eikonal.base:make-completion-position 0 0)
              :end   (eikonal.base:make-completion-position 0 2)
              :collection '("alpha" "alpine" "beta")))
       (candidates (eikonal.base:completion-candidates spec "al")))
  (check "列表型源：只留前缀匹配的"
         (equal candidates '("alpha" "alpine"))
         (format nil "~s" candidates)))

(let* ((seen nil)
       (spec (eikonal.base:make-completion-spec
              :start (eikonal.base:make-completion-position 0 0)
              :end   (eikonal.base:make-completion-position 0 2)
              :collection (lambda (prefix)
                            (setf seen prefix)
                            (list (concatenate 'string prefix "-one")
                                  "zzz"))))
       (candidates (eikonal.base:completion-candidates spec "al")))
  (check "函数型源：拿到当前前缀" (string= seen "al"))
  (check "函数型源：返回的候选照样过前缀过滤"
         (equal candidates '("al-one")) (format nil "~s" candidates)))

(let* ((spec (eikonal.base:make-completion-spec
              :start (eikonal.base:make-completion-position 0 0)
              :end   (eikonal.base:make-completion-position 0 2)
              :collection (lambda (prefix) (declare (ignore prefix)) nil))))
  (check "函数型源给 NIL 不炸"
         (null (eikonal.base:completion-candidates spec "al"))))

(let* ((buffer (eikonal.base:make-empty-standard-buffer))
       (spec (eikonal.base:make-completion-spec
              :start (eikonal.base:make-completion-position 0 0)
              :end   (eikonal.base:make-completion-position 0 2)
              :collection '("alpha" "alpine" "beta"))))
  (check "候选 + :substring：ph → alpha"
         (equal (eikonal.base:completion-candidates
                 spec "ph" :styles '(:substring))
                '("alpha"))
         (format nil "~s" (eikonal.base:completion-candidates
                           spec "ph" :styles '(:substring))))
  (setf (eikonal.base:editor-variable buffer 'eikonal.base:completion-styles)
        '(:substring))
  (check "completion-styles 是编辑器变量"
         (equal (eikonal.base:completion-styles buffer) '(:substring)))
  (setf (eikonal.base:editor-variable buffer 'eikonal.base:completion-styles) nil)
  (check "completion-styles 默认 :prefix"
         (equal (eikonal.base:completion-styles buffer)
                eikonal.base:+completion-styles+)))

;;; 异步请求：同步源立即回，异步源把 THEN 交给 provider。
(let ((received nil))
  (eikonal.base:completion-request-candidates
   (eikonal.base:make-completion-spec
    :start (eikonal.base:make-completion-position 0 0)
    :end (eikonal.base:make-completion-position 0 2)
    :collection '("alpha" "zzz"))
   "al" (lambda (candidates) (setf received candidates)))
  (check "同步 request：立即回调，并且按前缀过滤"
         (equal received '("alpha")) (format nil "~s" received)))

(let ((seen nil) (received nil))
  (eikonal.base:completion-request-candidates
   (eikonal.base:make-completion-spec
    :start (eikonal.base:make-completion-position 0 0)
    :end (eikonal.base:make-completion-position 0 2)
    :async t
    :collection (lambda (prefix then)
                  (setf seen prefix)
                  (funcall then '("alpha" "zzz"))))
   "al" (lambda (candidates) (setf received candidates)))
  (check "异步 request：把 prefix 交给 provider" (string= seen "al"))
  (check "异步 request：结果原样交给 THEN"
         (equal received '("alpha" "zzz")) (format nil "~s" received)))

(check "异步 spec 的 :async 读得出来"
       (eikonal.base:completion-spec-async
        (eikonal.base:make-completion-spec
         :start (eikonal.base:make-completion-position 0 0)
         :end (eikonal.base:make-completion-position 0 2)
         :async t
         :collection (lambda (prefix then)
                       (declare (ignore prefix then))))))

(check "候选上限是个正整数"
       (and (integerp eikonal.base:+completion-candidate-limit+)
            (plusp eikonal.base:+completion-candidate-limit+)))

;;; ---------------------------------------------------------------------------
;;; 3. provider 的选择
;;; ---------------------------------------------------------------------------

(multiple-value-bind (buffer point) (make-test-buffer "al")
  (let ((calls '()))
    (flet ((provider-one (buffer point)
             (declare (ignore buffer point))
             (push :one calls)
             nil)
           (provider-two (buffer point)
             (declare (ignore buffer point))
             (push :two calls)
             (eikonal.base:make-completion-spec
              :start (eikonal.base:make-completion-position 0 0)
              :end   (eikonal.base:make-completion-position 0 2)
              :collection '("alpha"))))
      (setf (eikonal.base:editor-variable buffer 'eikonal.base:completion-functions)
            (list #'provider-one #'provider-two))
      (multiple-value-bind (spec prefix)
          (eikonal.base:completion-at-point buffer point)
        (check "provider：第一个返回 NIL 的跳过，第二个接住"
               (and spec (string= prefix "al")))
        (check "provider：按顺序问过两个"
               (equal (reverse calls) '(:one :two))
               (format nil "~s" calls))))))

(multiple-value-bind (buffer point) (make-test-buffer "al")
  (labels ((bad-provider (buffer point)
             (declare (ignore buffer point))
             (eikonal.base:make-completion-spec
              :start (eikonal.base:make-completion-position 0 0)
              :end   (eikonal.base:make-completion-position 0 1)
              :collection '("x")))
           (good-provider (buffer point)
             (declare (ignore buffer point))
             (eikonal.base:make-completion-spec
              :start (eikonal.base:make-completion-position 0 0)
              :end   (eikonal.base:make-completion-position 0 2)
              :collection '("alpha"))))
    (setf (eikonal.base:editor-variable buffer 'eikonal.base:completion-functions)
          (list #'bad-provider #'good-provider))
    (multiple-value-bind (spec prefix)
        (eikonal.base:completion-at-point buffer point)
      (check "provider：区间不包住光标的坏 spec 被跳过"
             (and spec (string= prefix "al"))))))

(multiple-value-bind (buffer point) (make-test-buffer "hello help" 2)
  (setf (eikonal.base:editor-variable buffer 'eikonal.base:completion-functions)
        (list (lambda (buffer point)
                (declare (ignore buffer point))
                nil)))
  (check "provider：buffer-local 覆盖全局（全局默认是单词源，但这里被换成不补的）"
         (null (eikonal.base:completion-at-point buffer point))))

;;; ---------------------------------------------------------------------------
;;; 4. 单词源
;;; ---------------------------------------------------------------------------

(multiple-value-bind (buffer point)
    (make-test-buffer "alpha beta gamma alpha" 2)
  (multiple-value-bind (spec prefix)
      (eikonal.base:completion-at-point buffer point)
    (check "单词源：前缀是光标前的 al" (string= prefix "al"))
    (check "单词源：区间从词首到词尾（0:0..0:5）"
           (and spec
                (eql 0 (eikonal.base:completion-position-line
                        (eikonal.base:completion-spec-start spec)))
                (eql 0 (eikonal.base:completion-position-column
                        (eikonal.base:completion-spec-start spec)))
                (eql 5 (eikonal.base:completion-position-column
                        (eikonal.base:completion-spec-end spec))))
           (format nil "~s" spec))
    (check "单词源：候选是 alpha（去掉了前缀自己）"
           (equal (eikonal.base:completion-candidates spec prefix) '("alpha")))))

(multiple-value-bind (buffer point)
    (make-test-buffer "alpha beta" 6)
  (check "单词源：光标前没有词（空格后）给 NIL"
         (null (eikonal.base:completion-buffer-words buffer point))))

(multiple-value-bind (buffer point)
    (make-test-buffer "alpha alphabet" 5)
  (multiple-value-bind (spec prefix)
      (eikonal.base:completion-at-point buffer point)
    (check "单词源：光标在词尾（alpha|）也能补到更长的词"
           (and spec (string= prefix "alpha")))))

;;; 文件路径源

(let ((directory #p"/tmp/eikonal-completion-path-test/"))
  (ignore-errors (uiop:delete-directory-tree directory :validate t))
  (ensure-directories-exist directory)
  (ensure-directories-exist (merge-pathnames "sub/" directory))
  (with-open-file (stream (merge-pathnames "alpha.txt" directory)
                          :direction :output :if-exists :supersede)
    (write-string "a" stream))
  (with-open-file (stream (merge-pathnames "alpine.txt" directory)
                          :direction :output :if-exists :supersede)
    (write-string "b" stream))
  (unwind-protect
       (let* ((text (format nil "x ~aal" directory))
              (buffer (eikonal.base:make-empty-standard-buffer))
              (point (eikonal.text.editing:point buffer)))
         (eikonal.text.editing:insert-items point text)
         (setf (eikonal.cluffer:cursor-position point) (length text))
         (multiple-value-bind (spec prefix)
             (eikonal.base:completion-at-point buffer point)
           (check "路径源：有斜杠时出手"
                  (and spec (string= prefix (format nil "~aal" directory)))
                  (format nil "~s" prefix))
           (check "路径源：kind 是 :path"
                  (eq (eikonal.base:completion-spec-kind spec) :path))
           (let ((candidates (eikonal.base:completion-candidates spec prefix)))
             (check "路径源：列到 alpha.txt"
                    (member (format nil "~aalpha.txt" directory)
                            candidates :test #'string=)
                    (format nil "~s" candidates))
             (check "路径源：列到 alpine.txt"
                    (member (format nil "~aalpine.txt" directory)
                            candidates :test #'string=))
             (check "路径源：候选里也有不是前缀的项（由 candidates 过滤）"
                    (not (null candidates)))))
         ;; 目录本身（token 以 / 结尾）也能列，子目录带 /。
         (let* ((text (format nil "~a" directory))
                (buffer (eikonal.base:make-empty-standard-buffer))
                (point (eikonal.text.editing:point buffer)))
           (eikonal.text.editing:insert-items point text)
           (setf (eikonal.cluffer:cursor-position point) (length text))
           (multiple-value-bind (spec prefix)
               (eikonal.base:completion-at-point buffer point)
             (declare (ignore prefix))
             (let ((candidates (eikonal.base:completion-candidates spec text)))
               (check "路径源：目录 token 列出子目录（带 /）"
                      (member (format nil "~asub/" directory)
                              candidates :test #'string=)
                      (format nil "~s" candidates)))))
         ;; 没有斜杠的词不归路径源管（全局默认里它会落到单词源）。
         (let ((buffer (eikonal.base:make-empty-standard-buffer))
               (point (eikonal.text.editing:point buffer)))
           (eikonal.text.editing:insert-items point "al")
           (setf (eikonal.cluffer:cursor-position point) 2)
           (check "路径源：没有斜杠给 NIL"
                  (null (eikonal.base:completion-file-paths buffer point)))))
    (ignore-errors (uiop:delete-directory-tree directory :validate t))))

;;; ---------------------------------------------------------------------------
;;; 5. 替换
;;; ---------------------------------------------------------------------------

(multiple-value-bind (buffer point)
    (make-test-buffer "alpha beta" 2)
  (declare (ignore point))
  (let ((spec (eikonal.base:make-completion-spec
               :start (eikonal.base:make-completion-position 0 0)
               :end   (eikonal.base:make-completion-position 0 5)
               :collection '("alpha"))))
    (eikonal.base:replace-completion-region buffer spec "alpha")
    (check "替换：整词替换，不留下旧后缀"
           (string= (line-text buffer) "alpha beta"))
    (check "替换：光标在新文本末尾"
           (eql 5 (eikonal.cluffer:cursor-position
                   (eikonal.text.editing:point buffer))))))

(multiple-value-bind (buffer point)
    (make-test-buffer "al" 2)
  (declare (ignore point))
  ;; 装饰盖住替换区间**后面**的 beta；替换把它整体推走，长度不变。
  (eikonal.base:add-decoration buffer 0 6 0 10 '(:text-style :bold))
  (let ((spec (eikonal.base:make-completion-spec
               :start (eikonal.base:make-completion-position 0 0)
               :end   (eikonal.base:make-completion-position 0 2))))
    (eikonal.base:replace-completion-region buffer spec "alpha")
    (let ((decorations (eikonal.base:buffer-decorations buffer)))
      (check "替换：装饰跟着文本移动（0:6-0:10 → 0:9-0:13）"
             (and (= 1 (length decorations))
                  (eql 9 (eikonal.base:decoration-start-column (first decorations)))
                  (eql 13 (eikonal.base:decoration-end-column (first decorations))))
             (format nil "~s" decorations)))))

(multiple-value-bind (buffer point)
    (make-test-buffer "al" 2)
  (declare (ignore point))
  (setf (eikonal.base:buffer-read-only-p buffer) t)
  (let ((spec (eikonal.base:make-completion-spec
               :start (eikonal.base:make-completion-position 0 0)
               :end   (eikonal.base:make-completion-position 0 2))))
    (check "只读缓冲区拒绝替换"
           (handler-case
               (progn
                 (eikonal.base:replace-completion-region buffer spec "alpha")
                 nil)
             (error () t)))
    (check "拒绝后正文一个字没动" (string= (line-text buffer) "al"))))

;;; 撤销：替换走 cluffer 原语，应该能整段撤回去。
(multiple-value-bind (buffer point)
    (make-test-buffer "al" 2)
  (declare (ignore point))
  (let ((eikonal.base:*undo-recording* t)
        (spec (eikonal.base:make-completion-spec
               :start (eikonal.base:make-completion-position 0 0)
               :end   (eikonal.base:make-completion-position 0 2))))
    (eikonal.base:replace-completion-region buffer spec "alpha")
    (eikonal.base:seal-undo-group buffer)
    (eikonal.base:undo-once buffer)
    (check "撤销：替换回到 al" (string= (line-text buffer) "al")
           (format nil "~s" (line-text buffer)))))

;;; ---------------------------------------------------------------------------
;;; 汇总
;;; ---------------------------------------------------------------------------

(format t "~&@@@ 检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(sb-ext:exit :code (if (zerop *failures*) 0 1))
