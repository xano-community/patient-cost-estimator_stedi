// The financial-clearance work queue: every appointment joined with its patient,
// plan, and latest estimate — the rows the dashboard renders.
function "engine/list_queue" {
  description = "List appointments with patient, plan, and current estimate for the work queue"
  input {
  }
  stack {
    db.query pce_appointment {
      sort = { service_date: "asc" }
      return = { type: "list" }
    } as $appts
    var $rows { value = [] }
    foreach ($appts) {
      each as $a {
        db.get pce_patient {
          field_name = "id"
          field_value = $a.patient_id
        } as $p
        db.get pce_plan {
          field_name = "id"
          field_value = $p.plan_id
        } as $pl
        db.query pce_estimate {
          where = $db.pce_estimate.appointment_id == $a.id
          return = { type: "single" }
        } as $e
        var $row {
          value = {
            appointment_id: $a.id,
            patient_id: $a.patient_id,
            service_date: $a.service_date,
            cpt_code: $a.cpt_code,
            place_of_service: $a.place_of_service,
            provider_npi: $a.provider_npi,
            provider_name: $a.provider_name,
            status: $a.status,
            patient_name: $p.first_name ~ " " ~ $p.last_name,
            member_id: $p.member_id,
            payer_name: $pl.payer_name,
            plan_name: $pl.plan_name,
            coverage_active: $p.coverage_active,
            deductible_met: $p.deductible_met,
            oop_met: $p.oop_met,
            estimate: $e
          }
        }
        var.update $rows { value = $rows|push:$row }
      }
    }
  }
  response = $rows
  guid = "HrRxxhhDBCHYw9An4Pd7as0T9-Y"
}
