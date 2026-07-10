// Estimate one appointment: load the patient's plan + accumulators + the fee-schedule
// row for the CPT, run the pure engine, and persist a single estimate row (replacing
// any prior one). Also advances the appointment's queue status.
function "engine/estimate_visit" {
  description = "Estimate patient responsibility for one appointment and persist the estimate"
  input {
    int appointment_id
    decimal high_cost_threshold?=400
  }
  stack {
    db.get pce_appointment {
      field_name = "id"
      field_value = $input.appointment_id
    } as $appt
    precondition ($appt != null) {
      error_type = "notfound"
      error = "Appointment not found"
    }

    db.get pce_patient {
      field_name = "id"
      field_value = $appt.patient_id
    } as $patient
    precondition ($patient != null) {
      error_type = "notfound"
      error = "Patient not found for appointment"
    }

    db.get pce_plan {
      field_name = "id"
      field_value = $patient.plan_id
    } as $plan
    precondition ($plan != null) {
      error_type = "notfound"
      error = "Plan not found for patient"
    }

    db.get pce_fee_schedule {
      field_name = "cpt_code"
      field_value = $appt.cpt_code
    } as $fee
    precondition ($fee != null) {
      error_type = "notfound"
      error = "No fee-schedule entry for CPT " ~ $appt.cpt_code
    }

    function.run "engine/calc_responsibility" {
      input = {
        allowed_amount: $fee.allowed_amount,
        coverage_active: $patient.coverage_active,
        copay_basis: $fee.copay_basis,
        pcp_copay: $plan.pcp_copay,
        specialist_copay: $plan.specialist_copay,
        coinsurance_rate: $plan.coinsurance_rate,
        deductible_total: $plan.individual_deductible,
        deductible_met: $patient.deductible_met,
        oop_max: $plan.individual_oop_max,
        oop_met: $patient.oop_met,
        high_cost_threshold: $input.high_cost_threshold
      }
    } as $calc

    // One estimate per appointment — drop any prior one before inserting.
    db.query pce_estimate {
      where = $db.pce_estimate.appointment_id == $appt.id
      return = { type: "single" }
    } as $existing
    conditional {
      if ($existing != null) {
        db.del pce_estimate {
          field_name = "id"
          field_value = $existing.id
        }
      }
    }

    db.add pce_estimate {
      data = {
        appointment_id: $appt.id,
        patient_id: $patient.id,
        cpt_code: $appt.cpt_code,
        allowed_amount: $fee.allowed_amount,
        deductible_applied: $calc.deductible_applied,
        coinsurance_applied: $calc.coinsurance_applied,
        copay_applied: $calc.copay_applied,
        patient_responsibility: $calc.patient_responsibility,
        payer_responsibility: $calc.payer_responsibility,
        coverage_active: $patient.coverage_active,
        flags: $calc.flags,
        clearance_status: $calc.clearance_status,
        disclaimer: "Estimate only, based on current benefit information; not a guarantee of coverage or final payment."
      }
    } as $estimate

    var $new_status { value = "estimated" }
    conditional {
      if ($calc.clearance_status == "needs_action") {
        var.update $new_status { value = "needs_action" }
      }
    }
    db.patch pce_appointment {
      field_name = "id"
      field_value = $appt.id
      data = { status: $new_status }
    } as $appt_updated
  }
  response = $estimate
  guid = "9fGqPS86OnROuSbfhO5rsSn-mbU"
}
