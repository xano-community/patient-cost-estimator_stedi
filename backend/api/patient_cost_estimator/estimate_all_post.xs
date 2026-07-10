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
