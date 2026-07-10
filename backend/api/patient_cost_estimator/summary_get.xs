// GET /summary - Dashboard counts + dollar totals.
query "summary" verb=GET {
  api_group = "PatientCostEstimator"
  description = "Appointment count, clearance breakdown, and estimated patient/payer dollar totals."
  input {
  }
  stack {
    function.run "engine/summary" {
      input = {}
    } as $result
  }
  response = $result
  guid = "2oD-TGrx2Nbpje81s3xdUmEA4bY"
}
