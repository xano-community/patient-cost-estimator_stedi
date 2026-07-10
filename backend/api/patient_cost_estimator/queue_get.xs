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
