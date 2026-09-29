;;; CLIM 那些对象（文本样式、颜色）写进 .eik 的方法。
;;;
;;; 放在这儿而不是某个扩展里：公式的 :INK 与富文本的 :INK / :TEXT-STYLE 都要用它们，
;;; 而那两个扩展都依赖 eikonal.clim.base（见 eikonal.base 的 file-io.lisp 里那套
;;; DOCUMENT-OBJECT-FORM / DOCUMENT-OBJECT-FROM-FORM）。
;;;
;;; 颜色写下来是它的红绿蓝（COLOR-RGB 三个值），读回来是 MAKE-RGB-COLOR 造的普通颜色。
;;; 于是命名的颜色（+RED+ 之类）回来以后不再叫那个名字 —— 颜色一样，名字没了。名字要
;;; 保住得另做一层（把名字本身当数据写下来），眼下不值得。
(cl:in-package #:eikonal.clim.base)

(defmethod base:document-object-form ((object eikonal.clim:text-style))
  "文本样式：字族、字面、字号三个值。MAKE-TEXT-STYLE 拿这三个就能再造一个。"
  (list :object :eikonal.clim.text-style
        (eikonal.clim:text-style-family object)
        (eikonal.clim:text-style-face object)
        (eikonal.clim:text-style-size object)))

(defmethod base:document-object-from-form ((tag (eql :eikonal.clim.text-style))
                                           &rest payload)
  (destructuring-bind (family face size) payload
    (eikonal.clim:make-text-style family face size)))

(defmethod base:document-object-form ((object eikonal.clim:color))
  "颜色：红绿蓝三个分量（0.0–1.0）。"
  (multiple-value-bind (red green blue) (eikonal.clim:color-rgb object)
    (list :object :eikonal.clim.ink red green blue)))

(defmethod base:document-object-from-form ((tag (eql :eikonal.clim.ink)) &rest payload)
  (destructuring-bind (red green blue) payload
    (eikonal.clim:make-rgb-color red green blue)))
