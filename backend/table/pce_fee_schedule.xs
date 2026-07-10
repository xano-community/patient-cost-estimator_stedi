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
