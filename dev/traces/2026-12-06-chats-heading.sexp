(:name "chats-heading"
 :setup (:kind :chats
         :lines ("H1" "child" "H2" "child" "H3")
         :headings (0 2 4))
 :steps
 ((:goto #(0) 0)
  (:call "document-surface-move" :heading :next)
  (:assert-line 2)
  (:call "document-surface-move" :heading :next)
  (:assert-line 4)
  (:call "document-surface-move" :heading :previous)
  (:assert-line 2)))
