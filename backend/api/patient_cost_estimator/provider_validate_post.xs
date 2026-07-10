// POST /provider/validate - Validate a provider NPI against the free CMS NPPES registry.
// Runs for real with no credentials.
query "provider/validate" verb=POST {
  api_group = "PatientCostEstimator"
  description = "Look up + validate a provider NPI via the free CMS NPPES registry."
  input {
    text npi
  }
  stack {
    function.run "engine/validate_provider" {
      input = {
        npi: $input.npi
      }
    } as $result
  }
  response = $result
  guid = "OT1yD5fQXSOzA4gYWjd75Nhstwo"
}
