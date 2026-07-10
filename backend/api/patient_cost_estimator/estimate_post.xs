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
