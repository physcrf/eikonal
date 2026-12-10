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
  "PANE 当前滚动量（像素）；没有 session 时给 0。"
  (let* ((session (document-surface-session pane))
         (state (and session (with-noted-errors () (base:session-view-state session)))))
    (or (and state (base:view-state-scroll state)) 0)))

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

(defun document-surface-translate-content (pane scroll)
  "把 retained history 从上次记录的滚动量平移到 SCROLL。

记录坐标就是窗格坐标（录制时用当时的 draw-y）；滚动只改记录位置，不重录。平移
history 根记录会递归移动子记录并刷新各自的 band 索引，所以 CLIM 的点击命中
（`MAP-OUTPUT-RECORDS-CONTAINING-POSITION`）仍按屏幕坐标工作。
"
  (let ((history (with-noted-errors () (eikonal.clim:stream-output-history pane))))
    (when history
      (let ((delta (- scroll (document-surface-content-record-scroll pane))))
        (unless (zerop delta)
          (multiple-value-bind (x y)
              (eikonal.clim:output-record-position history)
            (setf (eikonal.clim:output-record-position history)
                  (values x (+ y delta))))
          (setf (document-surface-content-record-scroll pane) scroll))))
    history))

(defun document-surface-replay-content (pane &optional region)
  "Replay PANE's retained output history at the current scroll offset.

REGION is in pane coordinates.  The history is first translated from the scroll
it was recorded at to the current scroll (position-only move, no re-record), then
replayed.  Answers the history record, or NIL when the pane has no history yet.
"
  (let ((history (document-surface-translate-content
                  pane (document-surface-scroll-value pane))))
    (when history
      (let ((region (or region (document-surface-visible-region pane))))
        (eikonal.clim:with-output-recording-options (pane :record nil :draw t)
          (eikonal.clim:replay-output-record history pane region)))
      history)))


(defvar *document-surface-record-window-start* nil
  "录制 retained content 时的内容起点（版面 y，px）；NIL 表示不是 retained 录制。")

(defvar *document-surface-record-window-height* nil
  "录制 retained content 时覆盖的内容高度（版面 y，px）。")
