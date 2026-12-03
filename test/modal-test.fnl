(local is (require :lib.testing.assert))
(local {: filter : find} (require :lib.functional))

(fn fake-timer
  [timers sec f]
  "Record an hs.timer.doAfter call; tests fire and inspect it by hand."
  (let [timer {: sec : f :stopped false}]
    (fn timer.stop [self] (set self.stopped true))
    (table.insert timers timer)
    timer))

(fn with-modal
  [f]
  "
  Call F with a log of what a fresh lib.modal bound, unbound and scheduled after
  opening a menu with one repeatable :repeat item. Key binding, app lookup,
  alerts and timers are fakes; the live modules and hs functions come back after.
  "
  (let [log {:bound [] :unbound 0 :timers []}
        names [:lib.bind :lib.apps :lib.modal :lib.statemachine]
        saved-modules (icollect [_ name (ipairs names)]
                        (or (. package.loaded name) false))
        saved-show hs.alert.show
        saved-close hs.alert.closeSpecific
        saved-do-after hs.timer.doAfter
        action->fn (. (require :lib.bind) :action->fn)]
    (tset package.loaded :lib.bind
          {: action->fn
           :bind-keys (fn [items]
                        (table.insert log.bound items)
                        (fn [] (set log.unbound (+ log.unbound 1))))})
    (tset package.loaded :lib.apps {:subscribe (fn [] (fn []))
                                    :get-app (fn [] nil)})
    (tset package.loaded :lib.modal nil)
    (tset package.loaded :lib.statemachine nil)
    (set hs.alert.show (fn [] :alert))
    (set hs.alert.closeSpecific (fn []))
    (set hs.timer.doAfter (fn [sec cb] (fake-timer log.timers sec cb)))
    (let [(ok err) (pcall (fn []
                            (let [modal (require :lib.modal)]
                              (modal.init {:items [{:key "]"
                                                    :title "Resize"
                                                    :action (fn [])
                                                    :repeatable true
                                                    :repeat true}]})
                              (modal.activate-modal)
                              (f log))))]
      (each [i name (ipairs names)]
        (tset package.loaded name (or (. saved-modules i) nil)))
      (set hs.alert.show saved-show)
      (set hs.alert.closeSpecific saved-close)
      (set hs.timer.doAfter saved-do-after)
      (when (not ok)
        (error err 0)))))

(fn timeouts
  [log]
  (filter #(= $1.sec 2) log.timers))

(describe
 "Modal"
 (fn []

   (it "Repeatable actions keep the menu keys bound and restart the timeout"
       (fn []
         (with-modal
          (fn [log]
            (let [item (find #(= $1.key "]") (. log.bound 1))]
              (is.eq? item.repeat true "bind-item should pass :repeat to bind-keys")
              (item.action)
              (item.action)
              (is.eq? (length log.bound) 1 "Repeatable actions should not bind the menu keys again")
              (is.eq? log.unbound 0 "Repeatable actions should not unbind the menu keys")
              (let [[first-timeout second-timeout] (timeouts log)]
                (is.eq? first-timeout.stopped true "A repeat should stop the previous timeout")
                (is.eq? second-timeout.stopped false "A repeat should start a new timeout")
                (second-timeout.f)
                (is.eq? log.unbound 1 "The timeout should still close the menu")))))))

   (it "Closing the menu stops the latest timeout"
       (fn []
         (with-modal
          (fn [log]
            (let [items (. log.bound 1)
                  item (find #(= $1.key "]") items)
                  escape (find #(= $1.key :ESCAPE) items)]
              (item.action)
              (item.action)
              (escape.action)
              (is.eq? log.unbound 1 "Escape should close the menu")
              (is.eq? (. (timeouts log) 2 :stopped) true
                      "Closing the menu should stop the restarted timeout"))))))))
