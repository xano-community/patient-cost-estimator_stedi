// Re-estimate every appointment in the queue. Idempotent: estimate_visit replaces
// each appointment's estimate, so counts are stable across runs.
function "engine/estimate_all" {
  description = "Run the estimate engine across all appointments"
  input {
    decimal high_cost_threshold?=400
  }
  stack {
    db.query pce_appointment {
      return = { type: "list" }
    } as $appts
    var $count { value = 0 }
    foreach ($appts) {
      each as $a {
        function.run "engine/estimate_visit" {
          input = { appointment_id: $a.id, high_cost_threshold: $input.high_cost_threshold }
        }
        var.update $count { value = $count + 1 }
      }
    }
  }
  response = { estimated: $count }
  guid = "DHdH6soCALhblF-rV_ViM0SgIXY"
}
