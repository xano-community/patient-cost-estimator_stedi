// Dashboard summary: appointment count + clearance breakdown + estimated dollars.
// Counts are driven by the estimate rows' clearance_status so they are deterministic
// regardless of how appointment statuses were later worked.
function "engine/summary" {
  description = "Aggregate counts + dollar totals for the financial-clearance dashboard"
  input {
  }
  stack {
    db.query pce_appointment { return = { type: "count" } } as $appt_count
    db.query pce_estimate { return = { type: "list" } } as $ests

    var $cleared { value = 0 }
    var $high_cost { value = 0 }
    var $needs_action { value = 0 }
    var $total_patient { value = 0 }
    var $total_payer { value = 0 }

    foreach ($ests) {
      each as $e {
        var.update $total_patient { value = $total_patient + $e.patient_responsibility }
        var.update $total_payer { value = $total_payer + $e.payer_responsibility }
        conditional {
          if ($e.clearance_status == "cleared") {
            var.update $cleared { value = $cleared + 1 }
          }
        }
        conditional {
          if ($e.clearance_status == "high_cost") {
            var.update $high_cost { value = $high_cost + 1 }
          }
        }
        conditional {
          if ($e.clearance_status == "needs_action") {
            var.update $needs_action { value = $needs_action + 1 }
          }
        }
      }
    }
  }
  response = {
    appointments: $appt_count,
    estimates: $ests|count,
    cleared: $cleared,
    high_cost: $high_cost,
    needs_action: $needs_action,
    total_patient_responsibility: $total_patient,
    total_payer_responsibility: $total_payer
  }
  guid = "ouBRMw2GhlFkrIllpOP9D77bNvc"
}
