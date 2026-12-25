;;; check-document-position-gap.lisp --- ME1：document position 的 gap/owner 统一入口。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-document-position-gap.lisp
;;;
;;; DOCUMENT-POSITION-NODE / DOCUMENT-POSITION-OWNER 是 gap-aware 的两个唯一入口：
;;; 节点位置取节点；容器尾隙无节点但其 owner 是容器；文档根尾隙无 owner。
;;; TREE-DOCUMENT-FLAT-OFFSET 按同一 owner 规则把块内/尾隙折算成纯文本偏移。
(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.file-io" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  (finish-output)
  ok)

(defun pos (path offset)
  (eikonal.document:make-document-position-path
   (coerce path 'vector)
   offset))

(let* ((block (eikonal.document:make-block
               :quote
               (list (eikonal.document:make-text-run "ab")
                     (eikonal.document:make-line-break)
                     (eikonal.document:make-text-run "cd"))))
       (document (eikonal.file-io:make-tree-document
                  :nodes (list (eikonal.document:make-text-run "pre ")
                               block
                               (eikonal.document:make-text-run "tail"))))
       (total (eikonal.file-io:tree-document-text-length document))
       (inside (pos '(1 0) 1))
       (block-tail (pos '(1 3) 0))
       (end (pos '(3) 0)))
  (let ((node (eikonal.document:document-position-node document inside))
        (owner (eikonal.document:document-position-owner document inside)))
    (check "块内节点位置：document-position-node 取到文字节点"
           (and node (eq (eikonal.document:node-kind node) :text))
           (format nil "node=~s" node))
    (check "块内节点位置：owner 就是该文字节点"
           (eq node owner)
           (format nil "node=~s owner=~s" node owner)))
  (check "容器尾隙：document-position-node 是 NIL（不是节点 path）"
         (null (eikonal.document:document-position-node document block-tail)))
  (check "容器尾隙：owner 是容器块"
         (eq (eikonal.document:document-position-owner document block-tail)
             block))
  (check "文档根尾隙：没有 owner"
         (null (eikonal.document:document-position-owner document end)))
  (check "块内位置的 flat offset = 前缀 + 块内 offset"
         (eql (eikonal.file-io:tree-document-flat-offset document inside) 5)
         (format nil "flat=~s"
                 (eikonal.file-io:tree-document-flat-offset document inside)))
  (check "块尾 gap 的 flat offset = 块内容末尾（后面还有 tail，不是全篇长度）"
         (and (< (eikonal.file-io:tree-document-flat-offset document block-tail)
                 total)
              (> (eikonal.file-io:tree-document-flat-offset document block-tail)
                 4))
         (format nil "block-tail=~s total=~s"
                 (eikonal.file-io:tree-document-flat-offset document block-tail)
                 total))
  (check "文档根尾隙的 flat offset = 全篇长度"
         (eql (eikonal.file-io:tree-document-flat-offset document end) total))
  ;; run 末尾折到下一个缝隙的 canonical 写法仍保持同一 flat offset。
  (let* ((run-end (pos '(0) 4))
         (canonical (eikonal.document:document-position-canonical
                     document run-end)))
    (check "run 末尾 canonical 折到下一格 offset 0"
           (and (= (length (eikonal.document:document-position-path canonical)) 1)
                (= (eikonal.document:document-position-index canonical) 1)
                (zerop (eikonal.document:document-position-offset canonical)))
           (format nil "~s" canonical))
    (check "canonical 折叠前后 flat offset 一致"
           (eql (eikonal.file-io:tree-document-flat-offset document run-end)
                (eikonal.file-io:tree-document-flat-offset document canonical)))))

(format t "~&@@@ DOCUMENT-GAP：检查数 = ~d，失败数 = ~d~%"
        *checks* *failures*)
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ DOCUMENT-GAP-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ DOCUMENT-GAP-FAILED~%") (uiop:quit 1)))
