workspace "Patient Cost Estimator" {
  acceptance = {ai_terms: false}
  preferences = {
    internal_docs    : false
    track_performance: true
    sql_names        : false
    sql_columns      : true
  }
}
---
// An upcoming visit to be financially cleared: a patient, a scheduled service (CPT),
// and a rendering provider. status tracks it through the queue.
table pce_appointment {
  auth = false
  schema {
    int id
    timestamp created_at?=now
    int patient_id {
      table = "pce_patient"
    }
    text provider_npi? {
      description = "Rendering provider NPI (validated against NPPES)"
    }
    text provider_name?
    text cpt_code
    text service_date {
      description = "Scheduled date of service (YYYY-MM-DD)"
    }
    enum place_of_service?="office" {
      values = ["office", "outpatient", "telehealth"]
    }
    enum status?="scheduled" {
      values = ["scheduled", "estimated", "cleared", "needs_action"]
    }
  }
  index = [
    {type: "primary", field: [{name: "id"}]}
    {type: "btree", field: [{name: "patient_id"}]}
    {type: "btree", field: [{name: "status"}]}
  ]
  guid = "scrpAdwqwiA-7xleQxfpAVQNqaQ"
}
---
// A generated cost estimate for one appointment — the output of the engine and the
// row the dashboard work queue renders. One estimate per appointment (replaced on
// re-estimate).
table pce_estimate {
  auth = false
  schema {
    int id
    timestamp created_at?=now
    int appointment_id {
      table = "pce_appointment"
    }
    int patient_id {
      table = "pce_patient"
    }
    text cpt_code
    decimal allowed_amount
    decimal deductible_applied
    decimal coinsurance_applied
    decimal copay_applied
    decimal patient_responsibility
    decimal payer_responsibility
    bool coverage_active
    json flags {
      description = "Advisory flags e.g. coverage_inactive, deductible_applied, oop_max_reached, high_patient_cost"
    }
    enum clearance_status {
      values = ["cleared", "high_cost", "needs_action"]
    }
    text disclaimer?
  }
  index = [
    {type: "primary", field: [{name: "id"}]}
    {type: "btree", field: [{name: "appointment_id"}]}
    {type: "btree", field: [{name: "patient_id"}]}
  ]
  guid = "fHXYFmAMdaDm_iqv2RXkDG6DDag"
}
---
// CPT/HCPCS code -> plan-allowed (contracted) amount, plus whether a flat copay
// applies to that service instead of deductible+coinsurance.
table pce_fee_schedule {
  auth = false
  schema {
    int id
    timestamp created_at?=now
    text cpt_code {
      description = "CPT/HCPCS procedure code"
    }
    text description
    enum category {
      values = ["office_visit", "specialist_visit", "procedure", "imaging", "lab", "preventive"]
    }
    decimal allowed_amount filters=min:0 {
      description = "Plan-allowed (contracted) amount for this code"
    }
    enum copay_basis?="none" {
      values = ["none", "pcp", "specialist"]
      description = "If set, a flat copay applies instead of deductible+coinsurance"
    }
  }
  index = [
    {type: "primary", field: [{name: "id"}]}
    {type: "btree|unique", field: [{name: "cpt_code"}]}
  ]
  guid = "AIicoWDwizdbrj5dOrFAvePbyqY"
}
---
// Patient + current coverage snapshot. The coverage fields (coverage_active,
// deductible_met, oop_met) are the accumulators the engine reads; sync_eligibility
// refreshes them from a live Stedi 271, and the seed loads them for the demo.
table pce_patient {
  auth = false
  schema {
    int id
    timestamp created_at?=now
    text first_name
    text last_name
    text member_id {
      description = "Insurance member / subscriber ID"
    }
    int plan_id {
      table = "pce_plan"
    }
    text date_of_birth? {
      description = "YYYY-MM-DD, used for the eligibility request"
    }
    bool coverage_active?=true
    decimal deductible_met?=0 filters=min:0 {
      description = "YTD deductible satisfied (from the 271 accumulators)"
    }
    decimal oop_met?=0 filters=min:0 {
      description = "YTD out-of-pocket satisfied (from the 271 accumulators)"
    }
    text coverage_source?="seed" {
      description = "Origin of the current snapshot: seed | stedi"
    }
    timestamp coverage_checked_at?
  }
  index = [
    {type: "primary", field: [{name: "id"}]}
    {type: "btree", field: [{name: "plan_id"}]}
    {type: "btree|unique", field: [{name: "member_id"}]}
  ]
  guid = "MxRws_D4b5tyjVQEMLzHYLDaqNc"
}
---
// Insurance plan / benefit design. The engine reads deductible, OOP max, coinsurance,
// and copays from here. payer_id is the Stedi tradingPartnerServiceId used by the
// eligibility sync.
table pce_plan {
  auth = false
  schema {
    int id
    timestamp created_at?=now
    text payer_name
    text plan_name
    text payer_id? {
      description = "Stedi tradingPartnerServiceId (payer id) for eligibility checks"
    }
    decimal individual_deductible filters=min:0 {
      description = "Annual individual deductible"
    }
    decimal individual_oop_max filters=min:0 {
      description = "Annual individual out-of-pocket maximum"
    }
    decimal coinsurance_rate filters=min:0 {
      description = "Patient coinsurance share after deductible, 0..1 (e.g. 0.2 = 20%)"
    }
    decimal pcp_copay?=0 filters=min:0
    decimal specialist_copay?=0 filters=min:0
    bool in_network?=true
    text notes?
  }
  index = [
    {type: "primary", field: [{name: "id"}]}
    {type: "btree", field: [{name: "payer_name"}]}
  ]
  guid = "cRkqB6ntmD00jcrtg87XUa00Uv0"
}
---
// Pure benefit-application engine: split an allowed amount into patient vs payer
// responsibility given the plan's benefit design and the patient's YTD accumulators.
// No DB access and no third-party calls — this is the deterministic core that runs
// credential-free and is fully unit-testable. sync_eligibility (Stedi) only refreshes
// the accumulators this function reads; it never changes the math here.
function "engine/calc_responsibility" {
  description = "Deterministic patient-vs-payer cost split from plan benefits + accumulators (pure, unit-tested)"
  input {
    decimal allowed_amount { description = "Plan-allowed (contracted) amount for the service" }
    bool coverage_active { description = "Whether the member's coverage is active" }
    text copay_basis { description = "none | pcp | specialist — if a copay applies instead of deductible+coinsurance" }
    decimal pcp_copay?=0
    decimal specialist_copay?=0
    decimal coinsurance_rate { description = "Patient coinsurance share after deductible, 0..1" }
    decimal deductible_total
    decimal deductible_met
    decimal oop_max
    decimal oop_met
    decimal high_cost_threshold?=400 { description = "Patient responsibility above this flags the visit for review" }
  }
  stack {
    var $flags { value = [] }
    var $deductible_applied { value = 0 }
    var $coinsurance_applied { value = 0 }
    var $copay_applied { value = 0 }
    var $patient { value = 0 }
    var $clearance { value = "cleared" }

    // Path selection (mutually exclusive, no else needed).
    var $is_copay { value = ($input.copay_basis == "pcp" || $input.copay_basis == "specialist") }

    // --- Coverage inactive: self-pay the full allowed amount. ---
    conditional {
      if ($input.coverage_active == false) {
        var.update $patient { value = $input.allowed_amount }
        var.update $flags { value = $flags|push:"coverage_inactive" }
        var.update $clearance { value = "needs_action" }
      }
    }

    // --- Active + copay service: flat copay, capped at the allowed amount. ---
    conditional {
      if ($input.coverage_active != false && $is_copay) {
        var $copay { value = $input.pcp_copay }
        conditional {
          if ($input.copay_basis == "specialist") {
            var.update $copay { value = $input.specialist_copay }
          }
        }
        conditional {
          if ($copay > $input.allowed_amount) {
            var.update $copay { value = $input.allowed_amount }
          }
        }
        var.update $copay_applied { value = $copay }
        var.update $patient { value = $copay }
      }
    }

    // --- Active + deductible/coinsurance service. ---
    conditional {
      if ($input.coverage_active != false && $is_copay == false) {
        var $remaining_ded { value = $input.deductible_total - $input.deductible_met }
        conditional {
          if ($remaining_ded < 0) {
            var.update $remaining_ded { value = 0 }
          }
        }
        var $da { value = $input.allowed_amount }
        conditional {
          if ($remaining_ded < $input.allowed_amount) {
            var.update $da { value = $remaining_ded }
          }
        }
        var.update $deductible_applied { value = $da }
        conditional {
          if ($da > 0) {
            var.update $flags { value = $flags|push:"deductible_applied" }
          }
        }
        var $after_ded { value = $input.allowed_amount - $da }
        var $coins { value = $after_ded * $input.coinsurance_rate }
        var.update $coinsurance_applied { value = $coins }
        var.update $patient { value = $da + $coins }
      }
    }

    // --- Out-of-pocket maximum cap (active coverage only). ---
    conditional {
      if ($input.coverage_active != false) {
        var $remaining_oop { value = $input.oop_max - $input.oop_met }
        conditional {
          if ($remaining_oop < 0) {
            var.update $remaining_oop { value = 0 }
          }
        }
        conditional {
          if ($patient > $remaining_oop) {
            var.update $patient { value = $remaining_oop }
            var.update $flags { value = $flags|push:"oop_max_reached" }
          }
        }
        conditional {
          if ($patient > $input.high_cost_threshold) {
            var.update $clearance { value = "high_cost" }
            var.update $flags { value = $flags|push:"high_patient_cost" }
          }
        }
      }
    }

    var $payer { value = $input.allowed_amount - $patient }
  }
  response = {
    patient_responsibility: $patient,
    payer_responsibility: $payer,
    deductible_applied: $deductible_applied,
    coinsurance_applied: $coinsurance_applied,
    copay_applied: $copay_applied,
    flags: $flags,
    clearance_status: $clearance
  }

  test "copay visit: flat copay, remainder to payer" {
    input = {
      allowed_amount: 150, coverage_active: true, copay_basis: "pcp",
      pcp_copay: 25, specialist_copay: 50, coinsurance_rate: 0.2,
      deductible_total: 1500, deductible_met: 1500, oop_max: 6000, oop_met: 1500
    }
    expect.to_equal ($response.patient_responsibility) { value = 25 }
    expect.to_equal ($response.payer_responsibility) { value = 125 }
    expect.to_equal ($response.clearance_status) { value = "cleared" }
  }

  test "deductible not met: full allowed to deductible, flagged high cost" {
    input = {
      allowed_amount: 1400, coverage_active: true, copay_basis: "none",
      pcp_copay: 0, specialist_copay: 0, coinsurance_rate: 0.1,
      deductible_total: 3000, deductible_met: 200, oop_max: 7000, oop_met: 200
    }
    expect.to_equal ($response.patient_responsibility) { value = 1400 }
    expect.to_equal ($response.deductible_applied) { value = 1400 }
    expect.to_equal ($response.coinsurance_applied) { value = 0 }
    expect.to_equal ($response.clearance_status) { value = "high_cost" }
  }

  test "deductible partially met: split deductible + coinsurance" {
    input = {
      allowed_amount: 1000, coverage_active: true, copay_basis: "none",
      pcp_copay: 0, specialist_copay: 0, coinsurance_rate: 0.2,
      deductible_total: 1500, deductible_met: 1200, oop_max: 6000, oop_met: 1200
    }
    expect.to_equal ($response.deductible_applied) { value = 300 }
    expect.to_equal ($response.coinsurance_applied) { value = 140 }
    expect.to_equal ($response.patient_responsibility) { value = 440 }
  }

  test "out-of-pocket maximum caps patient responsibility" {
    input = {
      allowed_amount: 1000, coverage_active: true, copay_basis: "none",
      pcp_copay: 0, specialist_copay: 0, coinsurance_rate: 0.2,
      deductible_total: 0, deductible_met: 0, oop_max: 2000, oop_met: 1900
    }
    expect.to_equal ($response.patient_responsibility) { value = 100 }
    expect.to_equal ($response.payer_responsibility) { value = 900 }
  }

  test "inactive coverage: full self-pay, needs action" {
    input = {
      allowed_amount: 300, coverage_active: false, copay_basis: "specialist",
      pcp_copay: 25, specialist_copay: 50, coinsurance_rate: 0.2,
      deductible_total: 1500, deductible_met: 0, oop_max: 6000, oop_met: 0
    }
    expect.to_equal ($response.patient_responsibility) { value = 300 }
    expect.to_equal ($response.payer_responsibility) { value = 0 }
    expect.to_equal ($response.clearance_status) { value = "needs_action" }
  }
  guid = "2zyYJc5fqV4UzdRhvnL3wi_VvZM"
}
---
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
---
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
---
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
---
// Parse a Stedi Real-Time Eligibility (270/271) response's `benefitsInformation`
// array into a structured coverage summary. Pure (no DB / no network) so it is
// unit-testable against the exact example from Stedi's docs.
//
// Field semantics (Stedi Real-Time Eligibility Check 270/271):
//   - code "1"  name "Active coverage"          -> coverage is active
//   - code "6"  name "Inactive"                 -> coverage is inactive
//   - code "C"  name "Deductible"               -> benefitAmount is a deductible amount
//   - code "G"  name "Out of Pocket (Stop Loss)"-> benefitAmount is an OOP amount
//   timeQualifierCode "29" = Remaining; "23"/"9"/absent = annual (calendar year).
//   benefitAmount is a decimal STRING (e.g. "1500.00").
// Doc source: https://www.stedi.com/docs/healthcare/api-reference/post-healthcare-eligibility
function "engine/normalize_271" {
  description = "Normalize a Stedi 271 benefitsInformation array into coverage_active + deductible/OOP amounts (pure, unit-tested)"
  input {
    json benefits { description = "The benefitsInformation array from a Stedi 271 response" }
  }
  stack {
    var $active { value = false }
    var $deductible_annual { value = null }
    var $deductible_remaining { value = null }
    var $oop_annual { value = null }
    var $oop_remaining { value = null }

    foreach ($input.benefits) {
      each as $b {
        var $code { value = $b|get:"code" }
        var $tq { value = $b|get:"timeQualifierCode" }
        var $amt_raw { value = $b|get:"benefitAmount" }

        conditional {
          if ($code == "1") {
            var.update $active { value = true }
          }
        }

        // Deductible (code C)
        conditional {
          if ($code == "C" && $amt_raw != null) {
            conditional {
              if ($tq == "29") {
                var.update $deductible_remaining { value = $amt_raw|multiply:1 }
              }
            }
            conditional {
              if ($tq != "29") {
                var.update $deductible_annual { value = $amt_raw|multiply:1 }
              }
            }
          }
        }

        // Out of pocket (code G)
        conditional {
          if ($code == "G" && $amt_raw != null) {
            conditional {
              if ($tq == "29") {
                var.update $oop_remaining { value = $amt_raw|multiply:1 }
              }
            }
            conditional {
              if ($tq != "29") {
                var.update $oop_annual { value = $amt_raw|multiply:1 }
              }
            }
          }
        }
      }
    }
  }
  response = {
    coverage_active: $active,
    deductible_annual: $deductible_annual,
    deductible_remaining: $deductible_remaining,
    oop_annual: $oop_annual,
    oop_remaining: $oop_remaining
  }

  test "active coverage + deductible + OOP from Stedi docs example" {
    input = {
      benefits: [
        { code: "1", name: "Active coverage", coverageLevelCode: "IND", serviceTypeCodes: ["30"], timeQualifierCode: "9", timeQualifier: "Calendar year", benefitAmount: "0.00", benefitPercent: "0", inPlanNetworkIndicatorCode: "Y" },
        { code: "C", name: "Deductible", serviceTypeCodes: ["30"], coverageLevelCode: "IND", benefitAmount: "1500.00" },
        { code: "G", name: "Out of Pocket (Stop Loss)", serviceTypeCodes: ["30"], coverageLevelCode: "IND", benefitAmount: "5000.00" }
      ]
    }
    expect.to_equal ($response.coverage_active) { value = true }
    expect.to_equal ($response.deductible_annual) { value = 1500 }
    expect.to_equal ($response.oop_annual) { value = 5000 }
  }

  test "remaining amounts parse under timeQualifierCode 29" {
    input = {
      benefits: [
        { code: "1", name: "Active coverage" },
        { code: "C", name: "Deductible", timeQualifierCode: "29", benefitAmount: "300.00" },
        { code: "G", name: "Out of Pocket (Stop Loss)", timeQualifierCode: "29", benefitAmount: "750.00" }
      ]
    }
    expect.to_equal ($response.coverage_active) { value = true }
    expect.to_equal ($response.deductible_remaining) { value = 300 }
    expect.to_equal ($response.oop_remaining) { value = 750 }
  }

  test "inactive coverage: no active-coverage entry" {
    input = {
      benefits: [
        { code: "6", name: "Inactive", serviceTypeCodes: ["30"] }
      ]
    }
    expect.to_equal ($response.coverage_active) { value = false }
  }
  guid = "G4Ga5C5pTiOh1i1tPxrTJbpgizA"
}
---
// Parse a CMS NPPES NPI Registry response into a compact provider record.
// Pure (no network) so it is unit-testable against NPPES's documented shape.
// Doc source: https://npiregistry.cms.hhs.gov/api/  (version 2.1)
//   Top level: { result_count, results: [ { number, enumeration_type,
//               basic: { first_name, last_name, credential, status, ... },
//               taxonomies: [ { code, desc, primary, ... } ] } ] }
function "engine/normalize_nppes" {
  description = "Normalize an NPPES NPI Registry response into { valid, name, specialty, status } (pure, unit-tested)"
  input {
    json body { description = "The raw NPPES /api response object" }
  }
  stack {
    var $count { value = $input.body|get:"result_count" }
    var $valid { value = false }
    var $name { value = "" }
    var $specialty { value = "" }
    var $status { value = "" }

    conditional {
      if ($count != null && $count > 0) {
        var $results { value = $input.body|get:"results" }
        var $first { value = $results|first }
        var $basic { value = $first|get:"basic" }
        var.update $valid { value = true }
        var.update $name { value = ($basic|get:"first_name") ~ " " ~ ($basic|get:"last_name") }
        var.update $status { value = $basic|get:"status" }

        var $taxonomies { value = $first|get:"taxonomies" }
        conditional {
          if ($taxonomies != null && ($taxonomies|count) > 0) {
            var $primary { value = $taxonomies|first }
            var.update $specialty { value = $primary|get:"desc" }
          }
        }
      }
    }
  }
  response = {
    valid: $valid,
    name: $name,
    specialty: $specialty,
    status: $status
  }

  test "valid NPI returns provider name + specialty (NPPES docs example)" {
    input = {
      body: {
        result_count: 1,
        results: [
          {
            number: "1245319599",
            enumeration_type: "NPI-1",
            basic: { first_name: "LAURA", last_name: "SAMPLE", credential: "MD", status: "A" },
            taxonomies: [ { code: "207Q00000X", desc: "Family Medicine", primary: true, state: "VA" } ]
          }
        ]
      }
    }
    expect.to_equal ($response.valid) { value = true }
    expect.to_equal ($response.name) { value = "LAURA SAMPLE" }
    expect.to_equal ($response.specialty) { value = "Family Medicine" }
  }

  test "unknown NPI returns not valid" {
    input = { body: { result_count: 0, results: [] } }
    expect.to_equal ($response.valid) { value = false }
    expect.to_equal ($response.name) { value = "" }
  }
  guid = "kTPLMBNy0bsHvEb0zZaTPgqHhbg"
}
---
// Clear all estimates and reset appointment statuses to "scheduled". Keeps plans,
// patients, and the fee schedule so the demo can be re-estimated cleanly.
function "engine/reset_all" {
  description = "Clear estimates and reset appointment statuses (keeps reference + patient data)"
  input {
  }
  stack {
    db.truncate pce_estimate { reset = true }
    db.query pce_appointment {
      return = { type: "list" }
    } as $appts
    foreach ($appts) {
      each as $a {
        db.patch pce_appointment {
          field_name = "id"
          field_value = $a.id
          data = { status: "scheduled" }
        } as $patched
      }
    }
  }
  response = { reset: true, appointments: $appts|count }
  guid = "fcXJP3QT6pe53tzTG8nY8niiq8g"
}
---
// Work a queue item: set an appointment's clearance status (e.g. mark a reviewed
// high-cost or needs-action visit as cleared).
function "engine/resolve" {
  description = "Set an appointment's financial-clearance status"
  input {
    int appointment_id
    text status?="cleared" {
      description = "cleared | needs_action | estimated | scheduled"
    }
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
    db.patch pce_appointment {
      field_name = "id"
      field_value = $input.appointment_id
      data = { status: $input.status }
    } as $updated
  }
  response = $updated
  guid = "5R3sQBIM8k-kFAdiIi-BtQ_TQSY"
}
---
// One-call demo loader: two plans, a small fee schedule, four patients with distinct
// coverage situations, and five upcoming appointments. Idempotent — no-ops if plans
// already exist. This is the seed data a forker gets as a working demo, and what the
// user-flow tests run against.
//
// The seeded provider NPI (1245319599, "Laura Sample, MD") is a real CMS NPPES test
// NPI, so provider validation resolves for real against the free registry.
function "engine/seed_demo" {
  description = "Load demo plans, patients, fee schedule, and appointments (idempotent)"
  input {
  }
  stack {
    db.query pce_plan { return = { type: "count" } } as $plan_count
    conditional {
      if ($plan_count == 0) {
        db.add pce_plan {
          data = {
            payer_name: "Acme Health",
            plan_name: "Acme Health PPO",
            payer_id: "60054",
            individual_deductible: 1500,
            individual_oop_max: 6000,
            coinsurance_rate: 0.2,
            pcp_copay: 25,
            specialist_copay: 50,
            in_network: true,
            notes: "Traditional PPO; flat copays for office visits, deductible+coinsurance otherwise."
          }
        } as $ppo
        db.add pce_plan {
          data = {
            payer_name: "Summit Insurance",
            plan_name: "Summit HDHP",
            payer_id: "00192",
            individual_deductible: 3000,
            individual_oop_max: 7000,
            coinsurance_rate: 0.1,
            pcp_copay: 0,
            specialist_copay: 0,
            in_network: true,
            notes: "High-deductible health plan; deductible+coinsurance apply to all services."
          }
        } as $hdhp

        db.add pce_fee_schedule { data = { cpt_code: "99213", description: "Office/outpatient visit, established patient (level 3)", category: "office_visit", allowed_amount: 150, copay_basis: "pcp" } }
        db.add pce_fee_schedule { data = { cpt_code: "99204", description: "Office/outpatient visit, new patient (level 4)", category: "specialist_visit", allowed_amount: 300, copay_basis: "specialist" } }
        db.add pce_fee_schedule { data = { cpt_code: "45378", description: "Diagnostic colonoscopy", category: "procedure", allowed_amount: 1200, copay_basis: "none" } }
        db.add pce_fee_schedule { data = { cpt_code: "70553", description: "MRI brain without & with contrast", category: "imaging", allowed_amount: 1400, copay_basis: "none" } }
        db.add pce_fee_schedule { data = { cpt_code: "80053", description: "Comprehensive metabolic panel", category: "lab", allowed_amount: 60, copay_basis: "none" } }
        db.add pce_fee_schedule { data = { cpt_code: "99385", description: "Preventive visit, new patient (18-39)", category: "preventive", allowed_amount: 250, copay_basis: "none" } }

        db.add pce_patient {
          data = { first_name: "Ava", last_name: "Rivera", member_id: "APO1001", plan_id: $ppo.id, date_of_birth: "1986-04-12", coverage_active: true, deductible_met: 1500, oop_met: 1500, coverage_source: "seed" }
        } as $ava
        db.add pce_patient {
          data = { first_name: "Marcus", last_name: "Chen", member_id: "HDP2001", plan_id: $hdhp.id, date_of_birth: "1979-11-30", coverage_active: true, deductible_met: 200, oop_met: 200, coverage_source: "seed" }
        } as $marcus
        db.add pce_patient {
          data = { first_name: "Jordan", last_name: "Diaz", member_id: "APO1002", plan_id: $ppo.id, date_of_birth: "1991-07-08", coverage_active: false, deductible_met: 0, oop_met: 0, coverage_source: "seed" }
        } as $jordan
        db.add pce_patient {
          data = { first_name: "Priya", last_name: "Patel", member_id: "APO1003", plan_id: $ppo.id, date_of_birth: "1972-01-25", coverage_active: true, deductible_met: 1400, oop_met: 5900, coverage_source: "seed" }
        } as $priya

        db.add pce_appointment { data = { patient_id: $ava.id, provider_npi: "1245319599", provider_name: "Laura Sample, MD", cpt_code: "99213", service_date: "2026-07-20", place_of_service: "office", status: "scheduled" } }
        db.add pce_appointment { data = { patient_id: $marcus.id, provider_npi: "1245319599", provider_name: "Laura Sample, MD", cpt_code: "70553", service_date: "2026-07-21", place_of_service: "outpatient", status: "scheduled" } }
        db.add pce_appointment { data = { patient_id: $jordan.id, provider_npi: "1245319599", provider_name: "Laura Sample, MD", cpt_code: "99204", service_date: "2026-07-22", place_of_service: "office", status: "scheduled" } }
        db.add pce_appointment { data = { patient_id: $priya.id, provider_npi: "1245319599", provider_name: "Laura Sample, MD", cpt_code: "45378", service_date: "2026-07-23", place_of_service: "outpatient", status: "scheduled" } }
        db.add pce_appointment { data = { patient_id: $ava.id, provider_npi: "1245319599", provider_name: "Laura Sample, MD", cpt_code: "99385", service_date: "2026-07-24", place_of_service: "office", status: "scheduled" } }
      }
    }
    db.query pce_plan { return = { type: "count" } } as $plans
    db.query pce_patient { return = { type: "count" } } as $patients
    db.query pce_fee_schedule { return = { type: "count" } } as $fees
    db.query pce_appointment { return = { type: "count" } } as $appts
  }
  response = { plans: $plans, patients: $patients, fee_schedule: $fees, appointments: $appts }
  guid = "FSIw4cZBs7BYLjDIafsuEeLf9Pw"
}
---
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
---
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
---
// Validate a rendering provider's NPI against the free CMS NPPES NPI Registry.
// No credentials required — this integration runs for real out of the box.
// API: GET https://npiregistry.cms.hhs.gov/api/?number=<npi>&version=2.1
function "engine/validate_provider" {
  description = "Look up + validate a provider NPI via the free CMS NPPES registry"
  input {
    text npi { description = "10-digit National Provider Identifier" }
  }
  stack {
    api.request {
      url = "https://npiregistry.cms.hhs.gov/api/"
      method = "GET"
      params = { number: $input.npi, version: "2.1" }
      timeout = 20
    } as $res

    precondition ($res.response.status >= 200 && $res.response.status < 300) {
      error_type = "standard"
      error = "NPPES request failed: " ~ ($res.response.status|to_text)
    }

    function.run "engine/normalize_nppes" {
      input = { body: $res.response.result }
    } as $norm
  }
  response = {
    npi: $input.npi,
    valid: $norm.valid,
    name: $norm.name,
    specialty: $norm.specialty,
    status: $norm.status
  }
  guid = "osjyhwKWU33fuEmyyLB_RJKknIw"
}
---
api_group PatientCostEstimator {
  description = "Patient cost estimates & financial clearance — the estimate engine, eligibility sync (Stedi), NPPES provider validation, seed/reset, and the work queue."
  tags = ["healthcare", "revenue-cycle", "patient-billing"]
  guid = "WX4gF4zGhIJiVEupgCmxPG96Ol8"
}
---
// POST /clearance/resolve - Set an appointment's financial-clearance status.
query "clearance/resolve" verb=POST {
  api_group = "PatientCostEstimator"
  description = "Work a queue item: set an appointment's clearance status (e.g. mark reviewed as cleared)."
  input {
    int appointment_id
    text status?="cleared"
  }
  stack {
    function.run "engine/resolve" {
      input = {
        appointment_id: $input.appointment_id,
        status: $input.status
      }
    } as $result
  }
  response = $result
  guid = "CTFcHBCvNBwyFAPk6snx1D9J7nY"
}
---
// POST /estimate/all - Re-estimate every appointment in the queue.
query "estimate/all" verb=POST {
  api_group = "PatientCostEstimator"
  description = "Run the cost engine across all appointments."
  input {
    decimal high_cost_threshold?=400
  }
  stack {
    function.run "engine/estimate_all" {
      input = {
        high_cost_threshold: $input.high_cost_threshold
      }
    } as $result
  }
  response = $result
  guid = "1e82s0_TQi3nhxaVEwht4UGXTac"
}
---
// POST /estimate - Estimate one appointment and persist the estimate row.
query "estimate" verb=POST {
  api_group = "PatientCostEstimator"
  description = "Run the cost engine for a single appointment."
  input {
    int appointment_id
    decimal high_cost_threshold?=400
  }
  stack {
    function.run "engine/estimate_visit" {
      input = {
        appointment_id: $input.appointment_id,
        high_cost_threshold: $input.high_cost_threshold
      }
    } as $result
  }
  response = $result
  guid = "rdviXXxLqAABKBKNFS8AdtF4Djc"
}
---
// POST /provider/validate - Validate a provider NPI against the free CMS NPPES registry.
// Runs for real with no credentials.
query "provider/validate" verb=POST {
  api_group = "PatientCostEstimator"
  description = "Look up + validate a provider NPI via the free CMS NPPES registry."
  input {
    text npi
  }
  stack {
    function.run "engine/validate_provider" {
      input = {
        npi: $input.npi
      }
    } as $result
  }
  response = $result
  guid = "OT1yD5fQXSOzA4gYWjd75Nhstwo"
}
---
// GET /queue - The financial-clearance work queue (appointments + patient + plan + estimate).
query "queue" verb=GET {
  api_group = "PatientCostEstimator"
  description = "List every appointment with its patient, plan, coverage, and current estimate."
  input {
  }
  stack {
    function.run "engine/list_queue" {
      input = {}
    } as $result
  }
  response = $result
  guid = "mh_57_c2tPUESbQhVv9iJ0Pqr-c"
}
---
// POST /reset - Clear estimates and reset appointment statuses (keeps reference + patient data).
query "reset" verb=POST {
  api_group = "PatientCostEstimator"
  description = "Clear all estimates and reset appointment statuses to scheduled."
  input {
  }
  stack {
    function.run "engine/reset_all" {
      input = {}
    } as $result
  }
  response = $result
  guid = "7nSeLEB4wPFtz39NIm5_10MMZks"
}
---
// POST /seed - Load the demo plans, patients, fee schedule, and appointments.
// Idempotent one-call loader that gives a forker a working demo out of the box.
query "seed" verb=POST {
  api_group = "PatientCostEstimator"
  description = "Load demo reference + patient data so the app runs against seed data. Safe to call repeatedly."
  input {
  }
  stack {
    function.run "engine/seed_demo" {
      input = {}
    } as $result
  }
  response = $result
  guid = "6tLRcLNyetynwZmsIoxNB59dWyI"
}
---
// GET /summary - Dashboard counts + dollar totals.
query "summary" verb=GET {
  api_group = "PatientCostEstimator"
  description = "Appointment count, clearance breakdown, and estimated patient/payer dollar totals."
  input {
  }
  stack {
    function.run "engine/summary" {
      input = {}
    } as $result
  }
  response = $result
  guid = "2oD-TGrx2Nbpje81s3xdUmEA4bY"
}
---
// POST /sync/eligibility - Refresh a patient's coverage from a live Stedi 270/271 check.
// Externally-connected: requires STEDI_API_KEY (+ provider identity env vars).
query "sync/eligibility" verb=POST {
  api_group = "PatientCostEstimator"
  description = "Refresh a patient's coverage snapshot from the Stedi Real-Time Eligibility API. Requires STEDI_API_KEY."
  input {
    int patient_id
  }
  stack {
    function.run "engine/sync_eligibility" {
      input = {
        patient_id: $input.patient_id
      }
    } as $result
  }
  response = $result
  guid = "gjvrAJLkKExCtLz4bh8PHyirRK4"
}
---
// Outcome test: seed the demo, estimate every appointment, and assert the dashboard
// summary matches the hand-computed expected split across the four coverage situations.
// Runs credential-free against the shipped seed data (self-contained core).
workflow_test "estimates_end_to_end" {
  tags = ["engine", "e2e", "critical"]
  stack {
    api.call "seed" verb=POST {
      api_group = "PatientCostEstimator"
    } as $seed
    expect.to_equal ($seed.patients) { value = 4 }
    expect.to_equal ($seed.appointments) { value = 5 }

    api.call "estimate/all" verb=POST {
      api_group = "PatientCostEstimator"
    } as $run
    expect.to_equal ($run.estimated) { value = 5 }

    api.call "summary" verb=GET {
      api_group = "PatientCostEstimator"
    } as $sum
    expect.to_equal ($sum.appointments) { value = 5 }
    expect.to_equal ($sum.cleared) { value = 3 }
    expect.to_equal ($sum.high_cost) { value = 1 }
    expect.to_equal ($sum.needs_action) { value = 1 }
    expect.to_equal ($sum.total_patient_responsibility) { value = 1875 }
  }
  guid = "PwlYWGvWf78Z70oaSTwpMc_YVqw"
}
---
// Live integration test: validate a real provider NPI against the free CMS NPPES
// registry. Credential-free, so this runs unattended and proves the integration
// end-to-end (NPI 1245319599 is a CMS test provider, "Laura Sample, MD").
workflow_test "provider_validation_nppes" {
  tags = ["integration", "nppes", "live"]
  stack {
    function.call "engine/validate_provider" {
      input = { npi: "1245319599" }
    } as $prov
    expect.to_be_true ($prov.valid)
    expect.to_equal ($prov.npi) { value = "1245319599" }
    expect.to_not_be_null ($prov.name)
  }
  guid = "NYtp5ninHszEqaDI5xyH304Hv18"
}
---
// User-flow test: after estimates run, a front-desk user works a queue item to
// "cleared". Seeds + estimates via the real API/engine, then drives resolve.
workflow_test "resolve_clearance_flow" {
  tags = ["queue", "user-flow"]
  stack {
    api.call "seed" verb=POST {
      api_group = "PatientCostEstimator"
    } as $seed

    function.call "engine/estimate_all" {
      input = { high_cost_threshold: 400 }
    } as $run

    function.call "engine/list_queue" {
      input = {}
    } as $queue
    var $first { value = $queue|first }
    expect.to_not_be_null ($first)

    function.call "engine/resolve" {
      input = { appointment_id: $first.appointment_id, status: "cleared" }
    } as $resolved
    expect.to_equal ($resolved.status) { value = "cleared" }
  }
  guid = "afp9TuS451cClJNGMb1mE4y35cs"
}
