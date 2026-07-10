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
