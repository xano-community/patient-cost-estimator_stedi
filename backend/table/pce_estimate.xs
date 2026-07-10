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
