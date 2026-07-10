// Validate a rendering provider's NPI against the free CMS NPPES NPI Registry.
// No credentials required — this integration runs for real out of the box.
// API: GET https://npiregistry.cms.hhs.gov/api/?number=<npi>&version=2.1
function "engine/validate_provider" {
  description = "Look up + validate a provider NPI via the free CMS NPPES registry"
  input {
    text npi { description = "10-digit National Provider Identifier" }
  }
  stack {
    api.request {
      url = "https://npiregistry.cms.hhs.gov/api/"
      method = "GET"
      params = { number: $input.npi, version: "2.1" }
      timeout = 20
    } as $res

    precondition ($res.response.status >= 200 && $res.response.status < 300) {
      error_type = "standard"
      error = "NPPES request failed: " ~ ($res.response.status|to_text)
    }

    function.run "engine/normalize_nppes" {
      input = { body: $res.response.result }
    } as $norm
  }
  response = {
    npi: $input.npi,
    valid: $norm.valid,
    name: $norm.name,
    specialty: $norm.specialty,
    status: $norm.status
  }
  guid = "osjyhwKWU33fuEmyyLB_RJKknIw"
}
