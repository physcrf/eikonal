;;; 视口与光标的位置换算：算出窗格可视区的行列范围，据此滚动，并把视口移到光标处
;;; 或把光标拉回视口内；几何一律经 EIKONAL.CLIM.VIEW 的布局协议取得。
(cl:in-package #:eikonal.editor.base)

;;; Where the cursor is on the pane, and what part of the buffer is visible.
;;; Both questions used to be answered with a fixed grid - the pane's text style
;;; width and height.  They now go through the layout protocol (see
;;; EIKONAL.CLIM.VIEW.LISP), so a view whose lines have different fonts or
;;; heights is handled where it actually puts them.

;;; Return the pane's grid as two values.  Only for callers that cannot ask the
;;; view; anything that has a view should use the protocol.
;;; Return the area of the viewport of PANE in units of line and
;;; column number.  Four values are returned: The column and the line
;;; of the upper-left corner and the column and the line of the
;;; lower-right corner.
(defun viewport-area (pane)
  (let ((view (eikonal.clim:stream-default-view pane)))
    (eikonal.clim:with-bounding-rectangle* (left top right bottom)
        (eikonal.clim:pane-viewport-region pane)
      ;; Which item is at a corner needs both coordinates: a line may be wrapped
      ;; into several rows, so Y decides the row and X the item in it.
      (multiple-value-bind (top-line top-column)
          (view-position-at-pixel view left top)
        (multiple-value-bind (bottom-line bottom-column)
            (view-position-at-pixel view right (max 0 (1- bottom)))
          (values top-column top-line bottom-column bottom-line))))))

(defun scroll-to (pane line column)
  (let ((view (eikonal.clim:stream-default-view pane)))
    (multiple-value-bind (x y)
        (view-position-pixels view line column)
      (eikonal.clim:scroll-extent (eikonal.clim:sheet-parent pane)
                          x (+ (view-line-top view line) y)))))

(defun scroll (pane line-amount column-amount)
  (multiple-value-bind (column line) (viewport-area pane)
    (scroll-to pane (+ line line-amount) (+ column column-amount))))

(defun move-viewport-to-cursor (pane)
  (when (typep pane 'document-surface-pane)
    (return-from move-viewport-to-cursor nil))
  (let* ((clim-view (eikonal.clim:stream-default-view pane))
         (eikonal.view (eikonal.view clim-view))
         (site (base:site eikonal.view))
         (cursor (edit:point site))
         (cursor-line-number (eikonal.cluffer:line-number cursor))
         (cursor-column-number (eikonal.cluffer:cursor-position cursor)))
    (multiple-value-bind (left top right bottom)
        (viewport-area pane)
      (unless (and (<= (1+ top) cursor-line-number (- bottom 2))
                   (<= left cursor-column-number right))
        (scroll-to pane
                   (max 0 (- cursor-line-number
                             (floor (- bottom top) 2)))
                   (max 0 (- cursor-column-number
                             (floor (- right left) 2))))))))

(defun move-cursor-to-viewport (pane)
  ;; document surface 自己维护光标可见性（DOCUMENT-SURFACE-ENSURE-CARET-VISIBLE）；
  ;; 它没有 eikonal 视图，照老路走会报 no applicable method。
  (when (typep pane 'document-surface-pane)
    (return-from move-cursor-to-viewport nil))
  (let* ((clim-view (eikonal.clim:stream-default-view pane))
         (eikonal.view (eikonal.view clim-view))
         (site (base:site eikonal.view))
         (cursor (edit:point site))
         (cursor-line-number (eikonal.cluffer:line-number cursor))
         (cursor-column-number (eikonal.cluffer:cursor-position cursor))
         (buffer (eikonal.cluffer:buffer cursor))
         (line-count (eikonal.cluffer:line-count buffer)))
    (multiple-value-bind (left top right bottom)
        (viewport-area pane)
      (unless (and (<= top cursor-line-number bottom)
                   (<= left cursor-column-number right))
        (let ((new-top (min top (1- line-count)))
              (new-bottom (max top bottom)))
          (cond ((> cursor-line-number new-bottom)
                 (let* ((buffer (eikonal.cluffer:buffer cursor))
                        (line (eikonal.cluffer:find-line buffer new-bottom)))
                   (eikonal.cluffer:detach-cursor cursor)
                   (eikonal.cluffer:attach-cursor cursor line)))
                ((< cursor-line-number new-top)
                 (let* ((buffer (eikonal.cluffer:buffer cursor))
                        (line (eikonal.cluffer:find-line buffer new-top)))
                   (eikonal.cluffer:detach-cursor cursor)
                   (eikonal.cluffer:attach-cursor cursor line)))
                ((< cursor-column-number left)
                 (setf (eikonal.cluffer:cursor-position cursor) left))
                ((> cursor-column-number right)
                 (setf (eikonal.cluffer:cursor-position cursor) right))
                (t
                 nil)))))))
