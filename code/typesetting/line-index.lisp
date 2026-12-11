;;; 版面行索引（EL1 P1 第一片）。
;;;
;;; LAYOUT 现在仍排全部行；这里先把「行号 ↔ y ↔ 节点区间」的查询从线性扫描里
;;; 拆出来，并给视口范围查询一个稳定入口。后续的惰性盒/视口排版会复用这份索引，
;;; 而不是每个消费者各自扫 LAYOUT-LINES。
(cl:in-package #:eikonal.typesetting)

(defstruct (line-index (:conc-name line-index-)
                       (:constructor %make-line-index (&key lines ys heights)))
  "一份布局的行索引：行对象 + y/高数组；Y 已排好序。"
  (lines #() :type vector)
  (ys #() :type vector)
  (heights #() :type vector))

(defun make-line-index (lines)
  "从 LINE-BOX 序列（vector 或 list）建索引；Y 必须按布局顺序排好。"
  (let* ((lines (coerce lines 'vector))
         (count (length lines))
         (ys (make-array count :element-type 'double-float))
         (heights (make-array count :element-type 'double-float)))
    (loop for line across lines
          for i from 0
          do (setf (aref ys i) (coerce (line-box-y line) 'double-float)
                   (aref heights i) (coerce (line-box-height line) 'double-float)))
    (%make-line-index :lines lines :ys ys :heights heights)))

(defun line-index-count (index)
  (length (line-index-lines index)))

(defun line-index-line (index line-number)
  (aref (line-index-lines index) line-number))

(defun line-index-y-at (index line-number)
  (aref (line-index-ys index) line-number))

(defun line-index-height (index)
  (let ((heights (line-index-heights index)))
    (if (zerop (length heights))
        0.0
        (+ (aref (line-index-ys index) (1- (length heights)))
           (aref heights (1- (length heights)))))))

(defun %line-at-y-position (ys y)
  "最后一个 y <= Y 的行下标（Y 在首行之前给 0）。"
  (let ((low 0)
        (high (1- (length ys))))
    (if (or (zerop (length ys)) (<= y (aref ys 0)))
        0
        (loop while (< low high)
              for middle = (ceiling (+ low high) 2)
              do (if (<= (aref ys middle) y)
                     (setf low middle)
                     (setf high (1- middle)))
              finally (return low)))))

(defun line-index-line-number-at-y (index y)
  "Y 所在（或上方最近）的行号；空 layout 给 NIL。"
  (and (plusp (line-index-count index))
       (%line-at-y-position (line-index-ys index) y)))

(defun line-index-line-at-y (index y)
  "Y 所在（或上方最近）的行；空 layout 给 NIL。"
  (let ((line-number (line-index-line-number-at-y index y)))
    (and line-number (line-index-line index line-number))))

(defun line-index-range-in-y (index top bottom)
  "与 [TOP,BOTTOM) 相交的行范围（values START END，END 不含）。"
  (let* ((ys (line-index-ys index))
         (count (length ys)))
    (if (zerop count)
        (values 0 0)
        (let* ((start (%line-at-y-position ys top))
               ;; BOTTOM 之前的最后一行 + 1。
               (end (if (<= bottom (aref ys 0))
                        0
                        (1+ (%line-at-y-position ys (max 0.0 (- bottom 0.001)))))))
          ;; 顶边在行首之上时，从上一行开始（它可能跨进视口）。
          (when (and (plusp start)
                     (> top (aref ys start)))
            (decf start))
          (values (max 0 (min start count))
                  (max 0 (min end count)))))))

(defun ensure-line-boxes (layout line)
  "惰性 layout 里按需恢复 LINE 的盒（LRU 保留已恢复的段落）；非惰性直接返回 LINE。"
  (when (and (layout-%lazy-boxes-p layout)
             line
             (line-box-paragraph-key line)
             (null (line-box-boxes line)))
    (let* ((key (line-box-paragraph-key line))
           (source (gethash key (layout-%lazy-sources layout))))
      (when source
        (let ((fresh (with-metrics-environment
                         (getf source :metrics)
                       (lambda () (funcall (getf source :build)))))
              (targets (getf source :targets)))
          ;; **恢复出来的盒要补上组对齐的位移**。`:BUILD`（`%PARAGRAPH-LINE-CLONES`）
          ;; 只加缩进；右对齐/居中那份 DX 是 FLUSH 里叠到盒上的（`%SHIFT-LINE-X`），
          ;; 不在恢复源里。不补回来，恢复出来的盒就从 x=0 起 —— 正文按 x=0 画、气泡
          ;; 矩形却来自按行几何缓存的旧值，屏幕上就是「用户的话跑到最左边、气泡还在
          ;; 右边」（用户 2026-12-11 报）。`%CLONE-LINE` 现在拷贝盒对象，所以这里移位
          ;; 只动这一份私有副本，不会污染段落缓存。
          (loop for target in targets
                for new-line in fresh
                do (let ((dx (- (box-x target) (box-x new-line))))
                     (unless (zerop dx)
                       (dolist (box (line-box-boxes new-line))
                         (unless (eq (box-source box) :equation-number)
                           (incf (box-x box) dx))))
                     (setf (line-box-boxes target) (line-box-boxes new-line)
                           (line-box-trailing target) (line-box-trailing new-line)))))
        ;; 最久未用的段落丢盒，留行几何/恢复源。
        (let ((cache (layout-%lazy-cache layout))
              (tick (incf (layout-%lazy-tick layout))))
          (setf (gethash key cache) tick)
          (when (> (hash-table-count cache)
                   (layout-%lazy-capacity layout))
            (let ((oldest-key nil)
                  (oldest-tick most-positive-fixnum))
              (maphash (lambda (cache-key cache-tick)
                         (when (< cache-tick oldest-tick)
                           (setf oldest-key cache-key
                                 oldest-tick cache-tick)))
                       cache)
              (when oldest-key
                (let ((old-source (gethash oldest-key
                                           (layout-%lazy-sources layout))))
                  (dolist (target (getf old-source :targets))
                    (setf (line-box-boxes target) nil
                          (line-box-trailing target) nil)))
                (remhash oldest-key cache))))))))
  line)

(defun layout-page-line-index (layout)
  "LAYOUT 的行索引；第一次调用时建好并缓存在 layout 上。"
  (or (layout-%line-index layout)
      (setf (layout-%line-index layout)
            (make-line-index (layout-lines layout)))))
