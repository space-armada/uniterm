(import uniterm)

(def spec
  ``{"title": "T", "items": [{"id": "ok", "text": "Sure?", "type": "boolean"}]}``)

(defn fails-with [kind f]
  (def [ok failure] (protect (f)))
  (assert (not ok) (string kind " was accepted"))
  (assert (struct? failure) (string "the error is not a struct: " failure))
  (assert (= (failure :kind) kind) (string "the kind was " (failure :kind)))
  (assert (string? (failure :message)) "the error has no message"))

(def opened (uniterm/open-form spec))
(def form (opened :form))

(assert (string? form) "the handle is not a string")
(assert (= (opened :pane-id) "p:30@7") "the form's pane is named")
(assert (= (opened :tab-id) "t:31") "the form's tab is named")

# One form at a time, so a second is busy and the script goes on.
(fails-with :busy (fn [] (uniterm/open-form spec)))
(fails-with :bad-argument (fn [] (uniterm/open-form `{"items": [], "extra": 1}`)))
(fails-with :not-found (fn [] (uniterm/wait-form "h1000")))

# A handle has one spelling, so another way to write its number names no form.
(fails-with :not-found (fn [] (uniterm/wait-form (string "h0" (string/slice form 1)))))
(fails-with :not-found (fn [] (uniterm/discard-form "one")))

# Discarding an open form ends it, and the handle is gone.
(assert (nil? (uniterm/discard-form form)) "the discard returned something")
(fails-with :not-found (fn [] (uniterm/wait-form form)))
(fails-with :not-found (fn [] (uniterm/discard-form form)))

# The next form opens, and a wait on a form nobody answered would block, so it is left open.
(assert (string? ((uniterm/open-form spec) :form)) "the next form did not open")

# Arguments are checked before the app hears of the call.
(assert (not (first (protect (uniterm/open-form 5)))) "a number was a spec")
(assert (not (first (protect (uniterm/open-form)))) "no spec was accepted")

(defn number-refused [f]
  (def [ok failure] (protect (f)))
  (assert (not ok) "a number was a handle")
  (assert (= failure "the handle must be a string") (string "the failure was " failure)))

(number-refused (fn [] (uniterm/wait-form 1)))
(number-refused (fn [] (uniterm/discard-form 1)))
