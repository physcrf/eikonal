;;; DOCUMENT-RECORD.LISP --- retained content replay for the document surface (CG4.1).
;;;
;;; The document surface keeps its output history across frames.  A frame that only
;;; scrolls (or exposes a region) must not clear the history and re-record the
;;; visible content: it moves the retained history by the scroll delta and replays
;;; it clipped to the visible region.  Moving the compound history recursively
;;; moves the children (and refreshes their band indexes), so CLIM's click hit
;;; testing still sees screen coordinates.
;;;
;;; The retained window is one page of content (viewport + margins), not the whole
;;; document: a 735KB page would be too expensive to record and keep.  Scrolling
;;; inside the page is pure translation/replay; crossing the page boundary rebuilds
;;; once.  `DOCUMENT-SURFACE-CONTENT-WINDOW` and
;;; `DOCUMENT-SURFACE-CONTENT-CACHE-KEY` own that policy.
(cl:in-package #:eikonal.editor.surface)

(defvar *document-surface-record-at-content-origin* nil
  "True while recording the retained content page.

`DOCUMENT-SURFACE-DISPLAY` still clips to the page band; the name is kept because
the rest of the paint path uses it to exclude per-viewport layers such as the
choice-card overlay from the retained tree.")

(defun document-surface-scroll-value (pane)
  "PANE 当前滚动量（像素，取整）；没有 session 时给 0。

**取整在这里收口**：`DOCUMENT-SURFACE-SCROLL-TO` 早就取整（「浮点滚动量会让文字落在
半像素上（发虚）」），但翻页、跟底、恢复视图那几条路直接 SETF `VIEW-STATE-SCROLL`，
绕过了它 —— 实测翻页之后滚动量是 4837.81，每行字落在非整数像素上，滚起来就是残影
（用户 2026-12-13 报「鼠标滚动的时候残影严重」）。绘制侧唯一的读口就是这里。"
  (let* ((session (document-surface-session pane))
         (state (and session (with-noted-errors () (base:session-view-state session))))
         (scroll (and state (base:view-state-scroll state))))
    (cond ((null scroll) 0)
          ((integerp scroll) scroll)
          (t (round scroll)))))

(defun document-surface-visible-region (pane)
  "PANE 的视口矩形（窗格坐标），replay 的裁剪/筛选区。"
  (multiple-value-bind (x1 y1 x2 y2)
      (eikonal.clim:bounding-rectangle* pane)
    (eikonal.clim:make-rectangle* x1 y1 x2 y2)))

(defun document-surface-pane-background-ink (pane)
  (or (with-noted-errors () (eikonal.clim:pane-background pane))
      eikonal.clim:+white+))

(defun document-surface-erase-region (pane &optional region)
  "只擦介质，不动 output history。REGION 为 NIL 时擦整个窗格。"
  (eikonal.clim:with-output-recording-options (pane :record nil :draw t)
    (multiple-value-bind (x1 y1 x2 y2)
        (if region
            (eikonal.clim:bounding-rectangle* region)
            (eikonal.clim:bounding-rectangle* pane))
      (eikonal.clim:draw-rectangle* pane x1 y1 x2 y2
                                    :filled t
                                    :ink (document-surface-pane-background-ink pane)))))

(defun %document-surface-move-content-history (pane history scroll)
  "Move HISTORY once to SCROLL and record the new committed scroll."
  (let ((delta (- (document-surface-content-record-scroll pane) scroll)))
    (unless (zerop delta)
      ;; 一次移动 history 根：compound position setter 在 in-moving-p 内递归
      ;; 移动 wrapper、presentation 兄弟及子记录，band 索引只在最后重建一次。
      ;; 块记录必须有真 ink（见 typeset-block-record 的 default initargs），
      ;; 否则 gs-ink-mixin 会拿 NIL region 调 TRANSFORM-REGION。
      (multiple-value-bind (x y)
          (eikonal.clim:output-record-position history)
        (setf (eikonal.clim:output-record-position history)
              (values x (+ y delta))))
      (setf (document-surface-content-record-scroll pane) scroll)))
  history)

(defun document-surface-content-effective-scroll (pane)
  "The scroll the retained history *would* be at: pending target, else committed."
  (let ((pending (document-surface-content-pending-scroll pane)))
    (if pending
        pending
        (document-surface-content-record-scroll pane))))

(defun document-surface-translate-content (pane scroll)
  "Record SCROLL as the retained history's target without moving it yet.

RD6.2: a scroll step only moves pixels on the medium; recursively moving the
retained output history belongs to the sync point.  Store the target here and
let DOCUMENT-SURFACE-SYNC-RETAINED-HISTORY do the expensive move before any
consumer that needs screen coordinates (replay, pointer/presentation hit-test,
page rebuild)."
  (let ((history (with-noted-errors () (eikonal.clim:stream-output-history pane))))
    (setf (document-surface-content-pending-scroll pane)
          (when (and history
                     (not (eql scroll
                               (document-surface-content-record-scroll pane))))
            scroll))
    history))

(defun document-surface-sync-retained-history (pane)
  "Apply a pending retained-history translation; idempotent and cheap when none."
  (let ((history (with-noted-errors () (eikonal.clim:stream-output-history pane)))
        (pending (document-surface-content-pending-scroll pane)))
    (cond
      ((or (null history) (null pending))
       (unless history
         (setf (document-surface-content-pending-scroll pane) nil))
       history)
      (t
       (prog1 (%document-surface-move-content-history pane history pending)
         (setf (document-surface-content-pending-scroll pane) nil))))))

(defun document-surface-replay-content (pane &optional region)
  "Replay PANE's retained output history at the current scroll offset.

REGION is in pane coordinates.  The history is first translated from the scroll
it was recorded at to the current scroll (position-only move, no re-record), then
replayed.  Answers the history record, or NIL when the pane has no history yet.
"
  (let ((history (document-surface-translate-content
                  pane (document-surface-scroll-value pane))))
    (document-surface-sync-retained-history pane)
    (when history
      (let ((region (or region (document-surface-visible-region pane)
                        eikonal.clim:+everywhere+)))
        ;; replay 也要把可见带交给块遍历：块记录是一个叶子，区域只和整块相交时
        ;; 仍会调用 painter 画整块（main_v2 底部几千像素高的参考文献块仅这一项
        ;; 就要 70ms+）。介质裁剪只丢像素，不省 CPU；绑定流坐标可见带后，块内
        ;; 行/子块会在 paint-box 里按实际可见区间跳过。
        (let ((eikonal.typesetting.clim:*paint-clip-band*
                (unless (eq region eikonal.clim:+everywhere+)
                  (multiple-value-bind (x1 y1 x2 y2)
                      (eikonal.clim:bounding-rectangle* region)
                    (declare (ignore x1 x2))
                    (cons y1 y2)))))
          (eikonal.clim:with-output-recording-options (pane :record nil :draw t)
            (eikonal.clim:replay-output-record history pane region))))
      history)))


(defvar *document-surface-record-window-start* nil
  "录制 retained content 时的内容起点（版面 y，px）；NIL 表示不是 retained 录制。")

(defvar *document-surface-record-window-height* nil
  "录制 retained content 时覆盖的内容高度（版面 y，px）。")

;;; ---------------------------------------------------------------------------
;;; Paragraph records (CG5.1)
;;; ---------------------------------------------------------------------------
;;;
;;; 普通段落以前没有记录：display 把每一行、每个盒直接画进 history。于是 revision
;;; 一变，整页的 text/graphics record 都要重录。这里给**每个段落**一条 compound
;;; record，键是 `(内容键 放置键)`：内容键是排版层的 `LINE-BOX-PARAGRAPH-KEY`（内容 +
;;; 段首下标 + 宽度/样式），放置键是每行 box 的 x 快照（RK1，组对齐/缩进/编号都会
;;; 改它）。下一次重排时两部分都没变的段落直接复用旧记录，只平移位置，不再重录。
;;;
;;; 段落记录里保存 presentation segment（相对记录原点的 y），复用时按新位置平移，
;;; 这样 `PANE-PRESENTATION-SEGMENTS` 的缓存不会因为复用而丢。

(defclass document-paragraph-record (eikonal.clim:standard-sequence-output-record)
  ((paragraph-content-key
    :initarg :paragraph-content-key
    :reader document-paragraph-record-content-key
    :documentation "排版层的 LINE-BOX-PARAGRAPH-KEY：内容 + 段首下标 + 宽度/样式。")
   (paragraph-placement-key
    :initarg :paragraph-placement-key
    :reader document-paragraph-record-placement-key
    :documentation "每行 box 的 x 快照；组对齐/缩进/编号变化时内容键不变，靠它失效。")
   (segments :initarg :segments :initform nil
             :accessor document-paragraph-record-segments))
  (:documentation "One typeset paragraph as a CLIM compound output record.

The two halves of the cache key are stored separately so `editor {op:\"records\"}'
can report content identity and placement identity without guessing which half
changed.  Content alone was the CG5.1 key; placement is RK1."))

(defun document-paragraph-record-key (record)
  "The reuse key: (CONTENT-KEY PLACEMENT-KEY).

The record cache is an EQUAL hash table, and PLACEMENT-KEY is a list of copied
x numbers, so the same layout produces the same key and a moved group misses."
  (list (document-paragraph-record-content-key record)
        (document-paragraph-record-placement-key record)))

(defvar *document-surface-reused-paragraphs* nil
  "Hash KEY -> old DOCUMENT-PARAGRAPH-RECORD, bound while a retained page rebuilds.")

(defvar *document-surface-recorded-paragraph-count* 0
  "How many paragraphs were newly recorded in the current display (CG5 probe).")

(defvar *document-surface-reused-paragraph-count* 0
  "How many paragraphs were reused from the previous page (CG5 probe).")

(defun document-surface-collect-paragraph-records (history)
  "Collect HISTORY's direct DOCUMENT-PARAGRAPH-RECORD children into a KEY->record hash.

Called before WINDOW-CLEAR, so the old records stay alive while the new page is
recorded; the display loop re-adds the ones whose key still matches.
"
  (let ((table (make-hash-table :test #'equal)))
    (when history
      (flet ((collect (record)
               (when (typep record 'document-paragraph-record)
                 (setf (gethash (document-paragraph-record-key record) table) record))))
        (dolist (child (coerce (eikonal.clim:output-record-children history) 'list))
          (if (typep child 'document-content-record)
              (dolist (inner (coerce (eikonal.clim:output-record-children child) 'list))
                (collect inner))
              (collect child)))))
    table))

(defclass document-content-record (eikonal.clim:standard-sequence-output-record)
  ()
  (:documentation "Paragraph/block records of one page, without presentations.

Presentations stay direct children of the history: mapping them through this
wrapper made them unreachable to CLIM's presentation hit-testing."))

(defun document-surface-wrap-content (pane)
  "Move non-presentation history children under one DOCUMENT-CONTENT-RECORD."
  (let* ((history (with-noted-errors () (eikonal.clim:stream-output-history pane)))
         (children (and history
                        (coerce (eikonal.clim:output-record-children history) 'list)))
         (existing (and children
                        (find-if (lambda (child)
                                   (typep child 'document-content-record))
                                 children))))
    (if existing
        (setf (document-surface-content-wrapper pane) existing)
        (when history
          (let ((wrapper (make-instance 'document-content-record)))
            (dolist (child children)
              (when child
                (unless (typep child 'eikonal.clim:presentation)
                  (eikonal.clim:delete-output-record child history)
                  (eikonal.clim:add-output-record child wrapper))))
            (eikonal.clim:add-output-record wrapper history)
            (setf (document-surface-content-wrapper pane) wrapper
                  (document-surface-content-record-scroll pane)
                  (document-surface-scroll-value pane)
                  (document-surface-content-pending-scroll pane) nil)
            wrapper)))))

;;; ---------------------------------------------------------------------------
;;; Cross-page paragraph cache (CG5.2b)
;;; ---------------------------------------------------------------------------

(defparameter +document-surface-paragraph-cache-limit+ 1024
  "最多留住多少条段落记录；超了整表清空（每页 ~26 段，远达不到）。")

(defun document-surface-merge-paragraph-cache (pane history)
  "Merge HISTORY's paragraph records into PANE's cross-page cache; return the cache."
  (let ((cache (document-surface-paragraph-record-cache pane))
        (records (document-surface-collect-paragraph-records history)))
    (maphash (lambda (key record)
               (setf (gethash key cache) record))
             records)
    (when (> (hash-table-count cache) +document-surface-paragraph-cache-limit+)
      (clrhash cache))
    cache))
