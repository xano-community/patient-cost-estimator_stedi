// POST /sync/eligibility - Refresh a patient's coverage from a live Stedi 270/271 check.
// Externally-connected: requires STEDI_API_KEY (+ provider identity env vars).
query "sync/eligibility" verb=POST {
  api_group = "PatientCostEstimator"
  description = "Refresh a patient's coverage snapshot from the Stedi Real-Time Eligibility API. Requires STEDI_API_KEY."
  input {
    int patient_id
  }
  stack {
    function.run "engine/sync_eligibility" {
      input = {
        patient_id: $input.patient_id
      }
    } as $result
  }
  response = $result
  guid = "gjvrAJLkKExCtLz4bh8PHyirRK4"
}
