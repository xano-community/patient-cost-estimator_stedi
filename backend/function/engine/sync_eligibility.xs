// Refresh a patient's coverage snapshot from a live Stedi Real-Time Eligibility
// (270/271) check, then update their accumulators. This is the externally-connected
// path: it requires STEDI_API_KEY (and the provider identity env vars). The core
// estimate engine runs without it — this only refreshes the numbers it reads.
//
// API: POST {STEDI_BASE_URL}/change/medicalnetwork/eligibility/v3
//   Header: Authorization: <STEDI_API_KEY>
// Doc source: https://www.stedi.com/docs/healthcare/api-reference/post-healthcare-eligibility
// Env: STEDI_API_KEY (required), STEDI_BASE_URL (default https://healthcare.us.stedi.com),
//      STEDI_PROVIDER_NPI, STEDI_PROVIDER_ORG (the requesting provider's identity).
function "engine/sync_eligibility" {
  description = "Refresh a patient's coverage snapshot from the Stedi eligibility API (270/271). Requires STEDI_API_KEY."
  input {
    int patient_id
  }
  stack {
    db.get pce_patient {
      field_name = "id"
      field_value = $input.patient_id
    } as $patient
    precondition ($patient != null) {
      error_type = "notfound"
      error = "Patient not found"
    }
    db.get pce_plan {
      field_name = "id"
      field_value = $patient.plan_id
    } as $plan
    precondition ($plan != null) {
      error_type = "notfound"
      error = "Plan not found for patient"
    }

    // Build the 270 eligibility request.
    var $payload {
      value = {
        controlNumber: "123456789",
        tradingPartnerServiceId: $plan.payer_id,
        provider: {
          organizationName: $env.STEDI_PROVIDER_ORG,
          npi: $env.STEDI_PROVIDER_NPI
        },
        subscriber: {
          firstName: $patient.first_name,
          lastName: $patient.last_name,
          dateOfBirth: $patient.date_of_birth,
          memberId: $patient.member_id
        },
        encounter: { serviceTypeCodes: ["30"] }
      }
    }

    api.request {
      url = ($env.STEDI_BASE_URL ?? "https://healthcare.us.stedi.com") ~ "/change/medicalnetwork/eligibility/v3"
      method = "POST"
      headers = ["Authorization: " ~ $env.STEDI_API_KEY, "Content-Type: application/json"]
      params = $payload
      timeout = 30
    } as $res

    precondition ($res.response.status >= 200 && $res.response.status < 300) {
      error_type = "standard"
      error = "Stedi eligibility error: " ~ ($res.response.status|to_text) ~ " " ~ ($res.response.result|json_encode)
    }

    var $benefits { value = $res.response.result|get:"benefitsInformation" }
    function.run "engine/normalize_271" {
      input = { benefits: $benefits }
    } as $norm

    // Derive YTD "met" from annual - remaining when the payer returned both; otherwise
    // keep the existing accumulator rather than overwriting with a guess.
    var $ded_met { value = $patient.deductible_met }
    conditional {
      if (($norm.deductible_annual != null) && ($norm.deductible_remaining != null)) {
        var.update $ded_met { value = $norm.deductible_annual - $norm.deductible_remaining }
      }
    }
    var $oop_met { value = $patient.oop_met }
    conditional {
      if (($norm.oop_annual != null) && ($norm.oop_remaining != null)) {
        var.update $oop_met { value = $norm.oop_annual - $norm.oop_remaining }
      }
    }

    db.patch pce_patient {
      field_name = "id"
      field_value = $patient.id
      data = {
        coverage_active: $norm.coverage_active,
        deductible_met: $ded_met,
        oop_met: $oop_met,
        coverage_source: "stedi",
        coverage_checked_at: now
      }
    } as $updated
  }
  response = { patient: $updated, coverage: $norm }
  guid = "EHaPJg1VuJKi4v6tvXY-rLsirUo"
}
