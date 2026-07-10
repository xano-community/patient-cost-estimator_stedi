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
