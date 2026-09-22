(cl:in-package #:eikonal.clim.view.fundamental)

(eikonal.clim:define-command-table fundamental-table
  :inherit-from
  (clim-base:global-table
   clim-base:ascii-insert-table
   clim-base:delete-table
   clim-base:motion-table))
