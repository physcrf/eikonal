;;; SE1 sample development extension.  Small on purpose: the probe copies this
;;; directory into a temporary dev-packages root, loads it, checks the
;;; capability catalog and unloads it again.
(:name "se1-sample"
 :version "1.0.0"
 :api-version 15
 :description "SE1 self-extension sample"
 :systems ("eikonal.se1.sample")
 :entry-system "eikonal.se1.sample"
 :requires ()
 :commands ("se1-sample-command")
 :permissions (:read-source)
 :agent-tools ("se1-sample-tool")
 :capabilities ((:id :se1-sample-command
                  :type :command
                  :description "SE1 sample command capability"
                  :function "EIKONAL.SE1.SAMPLE:SE1-SAMPLE-COMMAND"
                  :permissions (:read-source)
                  :agent-tools ("se1-sample-tool"))))
