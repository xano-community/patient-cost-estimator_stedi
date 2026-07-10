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
