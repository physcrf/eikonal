(cl:in-package #:eikonal.trucler)

(defgeneric cloning-information (object)
  (:method-combination append :most-specific-last))
