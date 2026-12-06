(:name "dired-cursor"
 :setup (:kind :dired :files ("a.txt" "b.txt" "c.txt" "d.txt" "e.txt"))
 :steps
 ((:command "com-dired-next")
  (:command "com-dired-next")
  (:assert-entry "b.txt")
  (:command "com-dired-previous")
  (:assert-entry "a.txt")
  (:command "com-dired-next-row")
  (:assert-entry-not "a.txt")))
