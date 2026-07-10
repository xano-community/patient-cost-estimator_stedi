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
