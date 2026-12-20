(setq prt-result (let* ((b (prt-spawn "*local*" "/bin/bash --norc"))
       (_ (prt-pump 1.0))
       (rtt (prt-echo-rtt b 10))
       (k (prt-key-rtt b 15)))
  (format "local echo-line: %s\nlocal key: %s\nfeatures: vterm=%s corral=%s\n"
          (prt-stats rtt) (prt-stats k) (featurep 'vterm) (featurep 'corral))))
