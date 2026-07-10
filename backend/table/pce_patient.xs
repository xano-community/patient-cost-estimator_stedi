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
