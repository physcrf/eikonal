;;; 审计：EL1 P3 的 tree document 纯文本索引（flat offset / text range / 词窗口）。
;;;
;;;   sbcl --non-interactive --load check-document-text-index.lisp
;;;
;;; 不进门禁：它对照新旧两条路径，并量一次 4MB 页的词移动成本。
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.eikon" :silent t)
  (ql:quickload "eikonal.eikon.generic" :silent t)
  (ql:quickload "eikonal.link" :silent t))

(defun test-document (&rest nodes)
  (eikonal.eikon:make-eikon-document :nodes nodes))

(defun flat-of (document position)
  (eikonal.editor.base:document-surface-flat-position document position))

(defun position-of (document offset)
  (eikonal.editor.base:document-surface-position-from-flat document offset))

(defun word-range-flats (document start direction)
  (let* ((caret (position-of document start))
         (range (eikonal.editor.base::%tree-document-word-range
                 document caret direction :prose nil)))
    (when range
      (list (flat-of document (eikonal.document:document-range-start range))
            (flat-of document (eikonal.document:document-range-end range))))))

(defparameter *document*
  (test-document
   (eikonal.editor.api:make-text-run "hello world")
   (eikonal.editor.api:make-line-break)
   (eikonal.editor.api:make-block
    :paragraph
    (list (eikonal.editor.api:make-text-run "foo bar")
          (eikonal.editor.api:make-line-break)
          (eikonal.editor.api:make-text-run "baz")))
   (eikonal.editor.api:make-inline-object
    (eikonal.link:make-link "L" "https://example.com"))
   (eikonal.editor.api:make-block
    :quote
    (list (eikonal.editor.api:make-text-run "quoted")))))

;;; 同一批节点放在 SIMPLE-DOCUMENT 里：GUI 的旧算法只对 tree document 走新索引，
;;; 于是这里拿到的是 EL1 P3 之前的 flat↔position 行为，可直接对照。
(defparameter *reference*
  (eikonal.document:make-simple-document
   :nodes (eikonal.document:document-nodes *document*)))

(defun current-total ()
  (eikonal.base:tree-document-text-length *document*))

;;; ---------------------------------------------------------------------------
;;; 1. 索引与整篇纯文本一致
;;; ---------------------------------------------------------------------------

(let ((plain (eikonal.document:document-plain-text *document*)))
  (check "索引长度与整篇纯文本一致"
         (= (current-total) (length plain))
         (format nil "index=~d plain=~d" (current-total) (length plain)))
  (check "整段 range 等于整篇纯文本"
         (string= plain
                  (eikonal.base:tree-document-text-range
                   *document* 0 (current-total)))))

(check "缓存按 revision 失效"
       (let ((before (current-total)))
         (eikonal.document:document-insert
          *document*
          (eikonal.editor.api:make-document-position
           (eikonal.document:document-node-count *document*) 0)
          (list (eikonal.editor.api:make-text-run " tail")))
         (and (> (current-total) before)
              (string= (eikonal.document:document-plain-text *document*)
                       (eikonal.base:tree-document-text-range
                        *document* 0 (current-total))))))

;;; ---------------------------------------------------------------------------
;;; 1.1 逻辑行映射（跳行用）
;;; ---------------------------------------------------------------------------

(let* ((plain (eikonal.document:document-plain-text *document*))
       (starts (list 0))
       (cursor 0))
  (loop for newline = (position #\Newline plain :start cursor)
        while newline
        do (push (1+ newline) starts)
           (setf cursor (1+ newline)))
  (setf starts (nreverse starts))
  (check "行数与 plain 的换行数一致"
         (= (eikonal.base:tree-document-line-count *document*)
            (length starts))
         (format nil "index=~d plain=~d"
                 (eikonal.base:tree-document-line-count *document*)
                 (length starts)))
  (check "每行行首偏移与 plain 一致"
         (loop for line from 0 below (length starts)
               always (= (eikonal.base:tree-document-line-start-offset
                          *document* line)
                         (nth line starts))))
  (check "偏移 → 行号与 plain 一致"
         (loop for offset from 0 to (length plain)
               always (= (eikonal.base:tree-document-line-at-offset
                          *document* offset)
                         (count #\Newline plain :end offset)))))

;;; ---------------------------------------------------------------------------
;;; 2. flat ↔ position 与旧算法一致；range 任意子段
;;; ---------------------------------------------------------------------------

(defun position-mismatches ()
  (let ((total (current-total))
        ;; 文档可能在上面的缓存测试里被改过；参考文档按**当前**节点重建。
        (reference (eikonal.document:make-simple-document
                    :nodes (eikonal.document:document-nodes *document*)))
        (bad '()))
    (loop for offset from 0 to total
          do (let* ((old (eikonal.editor.base:document-surface-position-from-flat
                          reference offset))
                    (new (position-of *document* offset))
                    (old-path (and old (eikonal.document:document-position-path old)))
                    (new-path (and new (eikonal.document:document-position-path new)))
                    (old-flat (and old (flat-of reference old)))
                    (new-flat (and new (flat-of *document* new))))
               (unless (and old new (= old-flat new-flat)
                            ;; 路径向量可能因元素类型不同（SBCL 特化 #(0)）而 EQUAL
                            ;; 为假；比内容用 EQUALP。
                            (equalp old-path new-path))
                 (push (list offset old-path new-path old-flat new-flat) bad))))
    (nreverse bad)))

(let ((mismatches (position-mismatches)))
  (check "flat → position 与旧算法一致" (null mismatches)
         (format nil "~d 个不一致，首个 ~s" (length mismatches)
                 (first mismatches))))

(check "range 任意子段等于 plain 的 subseq"
       (let ((plain (eikonal.document:document-plain-text *document*))
             (total (current-total)))
         (loop for start from 0 to total by 3
               always (let ((end (min total (+ start 17))))
                        (string= (subseq plain start end)
                                 (eikonal.base:tree-document-text-range
                                  *document* start end))))))

;;; ---------------------------------------------------------------------------
;;; 3. 词窗口与整篇边界一致
;;; ---------------------------------------------------------------------------

(let* ((plain (eikonal.document:document-plain-text *document*))
       (total (length plain))
       (mismatches
         (loop for offset from 0 to total
               append (loop for direction in '(:forward :backward)
                            for old = (eikonal.editor.base::word-boundary-offset
                                       plain offset direction)
                            for range = (word-range-flats *document* offset direction)
                            for new = (cond ((null range) offset)
                                            ((eq direction :forward) (second range))
                                            (t (first range)))
                            unless (= old new)
                              collect (list offset direction old new)))))
  (check "词边界窗口与整篇 provider 一致" (null mismatches)
         (format nil "~d 个不一致，首个 ~s" (length mismatches) (first mismatches))))

;;; ---------------------------------------------------------------------------
;;; 4. 4MB 页：建索引 + 词窗口成本
;;; ---------------------------------------------------------------------------

(defun sentence-text (bytes)
  "约 BYTES 字节、每 5 个字符一个词的普通段落文本。"
  (with-output-to-string (out)
    (loop for written = 0 then (+ written 5)
          while (< written bytes)
          do (write-string "aaaa " out))))

(let* ((text (sentence-text (* 4 1024 1024)))
       (document (test-document (eikonal.editor.api:make-text-run text))))
  (let ((start (get-internal-real-time)))
    (eikonal.base:tree-document-text-length document)
    (let ((elapsed (/ (* 1000.0 (- (get-internal-real-time) start))
                      internal-time-units-per-second)))
      (check "4MB 页建索引 <500ms" (< elapsed 500.0)
             (format nil "~,1fms" elapsed))))
  (let* ((offset (* 2 1024 1024))
         (caret (position-of document offset))
         (iterations 500)
         (start (get-internal-real-time)))
    (dotimes (i iterations)
      (eikonal.editor.base::%tree-document-word-range
       document caret :forward :prose nil))
    (let ((per-call (/ (* 1000.0 (- (get-internal-real-time) start))
                       (* iterations internal-time-units-per-second))))
      (check "4MB 普通段落词窗口每次 <5ms" (< per-call 5.0)
             (format nil "~,3fms/次" per-call))))
  (let* ((iterations 5)
         (offset (* 2 1024 1024))
         (start (get-internal-real-time)))
    (dotimes (i iterations)
      (let ((plain (eikonal.document:document-plain-text document)))
        (eikonal.editor.base::word-boundary-offset plain offset :forward)))
    (let ((per-call (/ (* 1000.0 (- (get-internal-real-time) start))
                       (* iterations internal-time-units-per-second))))
      (check "整篇路径仍然更慢（作为对照）" (> per-call 5.0)
             (format nil "~,1fms/次" per-call)))))

;; 最坏形状：4MB 一个「词」（没有边界）。窗口会一路翻倍到整篇，成本与旧路径同阶；
;; EL1 P3 的 30ms 预算按普通段落算，单段无边界留给 P4/P5 评估。
(let* ((text (make-string (* 4 1024 1024) :initial-element #\a))
       (document (test-document (eikonal.editor.api:make-text-run text)))
       (offset (* 2 1024 1024))
       (caret (position-of document offset))
       (start (get-internal-real-time)))
  (eikonal.editor.base::%tree-document-word-range
   document caret :forward :prose nil)
  (let ((elapsed (/ (* 1000.0 (- (get-internal-real-time) start))
                    internal-time-units-per-second)))
    (check "4MB 无边界单段词移动 <1s（降级但可用）" (< elapsed 1000.0)
           (format nil "~,1fms" elapsed))))

;;; ---------------------------------------------------------------------------
;;; 5. 分块 isearch 与整篇搜索一致
;;; ---------------------------------------------------------------------------

(defun isearch-parity-mismatches (document)
  (let* ((plain (eikonal.document:document-plain-text document))
         (total (length plain))
         (bad '()))
    (dolist (query '("hello" "world" "o w" "quoted" "zzz" "L" "A"))
      (loop for start from 0 to total by 5
            do (let ((old-forward (eikonal.editor.base::isearch-search-forward
                                   plain query start))
                     (new-forward (eikonal.editor.base::isearch-tree-search-forward
                                   document query start))
                     (old-backward (eikonal.editor.base::isearch-search-backward
                                    plain query start))
                     (new-backward (eikonal.editor.base::isearch-tree-search-backward
                                    document query start)))
                 (unless (equal old-forward new-forward)
                   (push (list :forward query start old-forward new-forward) bad))
                 (unless (equal old-backward new-backward)
                   (push (list :backward query start old-backward new-backward) bad)))))
    (nreverse bad)))

(let ((mismatches (isearch-parity-mismatches *document*)))
  (check "分块 isearch 前进/后退与整篇搜索一致" (null mismatches)
         (format nil "~d 个不一致，首个 ~s" (length mismatches) (first mismatches))))

(let* ((text (sentence-text (* 4 1024 1024)))
       (document (test-document (eikonal.editor.api:make-text-run text))))
  (let ((start (get-internal-real-time)))
    (eikonal.editor.base::isearch-tree-search-forward document "aaaa" 0)
    (let ((elapsed (/ (* 1000.0 (- (get-internal-real-time) start))
                      internal-time-units-per-second)))
      (check "4MB 页首个命中不拼整篇、<100ms" (< elapsed 100.0)
             (format nil "~,1fms" elapsed)))))

;;; ---------------------------------------------------------------------------
;;; 6. 查询替换（tree document）走窗口搜索，结果与预期一致
;;; ---------------------------------------------------------------------------

(let* ((document (test-document (eikonal.editor.api:make-text-run "foo bar foo")))
       (session (eikonal.editor.api:make-document-session
                 document :backend :tree
                 :mode (eikonal.editor.api:find-mode 'eikonal.eikon:eikon-mode)))
       (count (eikonal.editor.base::query-replace-session
               session "foo" "XX" (lambda (match) (declare (ignore match)) :all))))
  (check "tree 查询替换：:all 替换全部"
         (and (= count 2)
              (string= "XX bar XX"
                       (eikonal.document:document-plain-text document)))
         (format nil "count=~d text=~a" count
                 (eikonal.document:document-plain-text document))))

(let* ((document (test-document (eikonal.editor.api:make-text-run "no match here")))
       (session (eikonal.editor.api:make-document-session
                 document :backend :tree
                 :mode (eikonal.editor.api:find-mode 'eikonal.eikon:eikon-mode)))
       (count (eikonal.editor.base::query-replace-session
               session "zzz" "Y" (lambda (match) (declare (ignore match)) :all))))
  (check "tree 查询替换：无命中不改动"
         (and (zerop count)
              (string= "no match here"
                       (eikonal.document:document-plain-text document)))))

;;; ---------------------------------------------------------------------------
;;; 6.1 正则查询替换：:all 单快照反向替换
;;; ---------------------------------------------------------------------------

(let* ((document (test-document (eikonal.editor.api:make-text-run "a1 a2 a3")))
       (session (eikonal.editor.api:make-document-session
                 document :backend :tree
                 :mode (eikonal.editor.api:find-mode 'eikonal.eikon:eikon-mode)))
       (count (eikonal.editor.base::regexp-query-replace-session
               session "a(\\d)" "X\\1Y"
               (lambda (match) (declare (ignore match)) :all))))
  (check "正正则 :all 全部替换且长度变化不串位"
         (and (= count 3)
              (string= "X1Y X2Y X3Y"
                       (eikonal.document:document-plain-text document)))
         (format nil "count=~d text=~a" count
                 (eikonal.document:document-plain-text document))))

(let* ((document (test-document (eikonal.editor.api:make-text-run "no match")))
       (session (eikonal.editor.api:make-document-session
                 document :backend :tree
                 :mode (eikonal.editor.api:find-mode 'eikonal.eikon:eikon-mode)))
       (count (eikonal.editor.base::regexp-query-replace-session
               session "z(\\d)" "Y"
               (lambda (match) (declare (ignore match)) :all))))
  (check "正正则 :all 无命中不改动"
         (and (zerop count)
              (string= "no match"
                       (eikonal.document:document-plain-text document)))))

;;; ---------------------------------------------------------------------------
;;; 7. 保存摘要：不在保存时构造整份页面形式
;;; ---------------------------------------------------------------------------

(let ((document (test-document (eikonal.editor.api:make-text-run "saved summary"))))
  (eikonal.file-io:tree-document-note-saved document)
  (let ((summary (eikonal.base:tree-document-saved-summary document)))
    (check "保存后 saved-form 不再构造（兼容入口为 NIL）"
           (null (eikonal.base:tree-document-saved-form document)))
    (check "保存摘要的节点数/字符数/revision 与文档一致"
           (and (= (getf summary :nodes)
                   (eikonal.document:document-node-count document))
                (= (getf summary :characters)
                   (eikonal.base:tree-document-text-length document))
                (= (getf summary :revision)
                   (eikonal.document:document-revision document)))
           (format nil "~s" summary))
    (check "摘要后 modified-p 仍答 NIL"
           (not (eikonal.base:tree-document-modified-p document)))))

(unless (report-audit :label "文本索引检查")
  (uiop:quit 1))
