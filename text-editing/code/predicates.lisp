;;;; predicates.lisp --- Predicates used by the text.editing system.
;;;;
;;;; Copyright (C) 2023, 2024 Jan Moringen
;;;;
;;;; Author: Jan Moringen <jmoringe@techfak.uni-bielefeld.de>

(cl:in-package #:eikonal.text.editing)

;;; Item level

(declaim (inline whitespacep not-whitespace-p
                 sentence-punctuation-p other-punctuation-p punctuationp))
(defun whitespacep (character)
  (member character '(#\Space #\Tab #\Newline #\Page)))

(defun not-whitespace-p (character)
  (not (whitespacep character)))

(defun sentence-punctuation-p (character)
  (member character '(#\. #\? #\! #\: #\, #\;)))

;;; TODO repeated in incrementalist
(defun other-punctuation-p (character)
  (member character '(#\- #\+ #\* #\/ #\% #\^ #\= #\_ #\~
                      #\` #\' #\" #\|
                      #\( #\) #\[ #\] #\< #\> #\{ #\})))

(defun punctuationp (character)
  (or (sentence-punctuation-p character)
      (other-punctuation-p character)))

