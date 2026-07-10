// POST /clearance/resolve - Set an appointment's financial-clearance status.
query "clearance/resolve" verb=POST {
  api_group = "PatientCostEstimator"
  description = "Work a queue item: set an appointment's clearance status (e.g. mark reviewed as cleared)."
  input {
    int appointment_id
    text status?="cleared"
  }
  stack {
    function.run "engine/resolve" {
      input = {
        appointment_id: $input.appointment_id,
        status: $input.status
      }
    } as $result
  }
  response = $result
  guid = "CTFcHBCvNBwyFAPk6snx1D9J7nY"
}
